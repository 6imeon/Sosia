import Brain
import Foundation

/// What a standing order waits for at home (plan 82): a state, or a number past a limit, for a while if wanted.
nonisolated struct HomeWait: Codable, Equatable, Sendable {
  var id: String
  var name: String
  /// Home Assistant's own word for the state, and the owner's.
  var becomes: String?
  var said: String?
  var above: Double?
  var below: Double?
  var minutes: Double?
  var unit: String?

  init(
    _ thing: HomeThing, becomes: String? = nil, above: Double? = nil, below: Double? = nil, minutes: Double? = nil
  ) throws(HomeRefusal) {
    (id, name) = (thing.id, thing.name)
    guard (becomes == nil) != (above == nil && below == nil), above == nil || below == nil else {
      throw HomeRefusal("bad_args: with device, give one of becomes, above or below")
    }
    if let becomes {
      guard let raw = thing.raw(for: becomes) else {
        let can = thing.states.map(thing.word(for:)).joined(separator: ", ")
        throw HomeRefusal(
          "bad_args: \(thing.name) is now \(thing.words)"
            + (can.isEmpty ? "; use above or below" : ". It can be: \(can)"))
      }
      (self.becomes, said) = (raw, thing.word(for: raw))
    } else {
      guard Self.value(thing) != nil else {
        throw HomeRefusal("bad_args: \(thing.name) is \(thing.words), not a number; use becomes")
      }
      (self.above, self.below) = (above, below)
      unit = thing.kind == .heating ? thing.degrees : thing.facts["unit_of_measurement"]?.string.map(HomeThing.plain)
    }
    if let minutes {
      guard (0...120).contains(minutes) else { throw HomeRefusal("bad_args: minutes is 0 to 120") }
      if minutes > 0 { self.minutes = minutes }
    }
  }

  /// A sensor's number, or the temperature a thermostat feels.
  private static func value(_ thing: HomeThing) -> Double? {
    thing.kind == .heating
      ? thing.number("current_temperature") : Double(thing.state).flatMap { $0.isFinite ? $0 : nil }
  }

  /// Whether it is so now. Nil: out of reach, which says nothing.
  func isSo(_ thing: HomeThing) -> Bool? {
    guard thing.isKnown else { return nil }
    if let becomes { return thing.state == becomes }
    guard let value = Self.value(thing) else { return nil }
    return above.map { value > $0 } ?? below.map { value < $0 }
  }

  /// "Kitchen Door is locked", "Washer power is below 5 W for 3 minutes".
  var words: String {
    let level = above.map { "above \(HomeThing.tidy($0))" } ?? below.map { "below \(HomeThing.tidy($0))" }
    let what = said ?? [level, unit].compactMap { $0 }.joined(separator: " ")
    let time = minutes.map { " for \(HomeThing.tidy($0)) minute\($0 == 1 ? "" : "s")" } ?? ""
    return "\(name) is \(what)\(time)"
  }
}

/// Tells what at home is news. Pure, so it is tested.
nonisolated struct HomeSorter {
  struct News: Equatable, Sendable {
    var order: StandingOrder
    /// When it became so, if that was a while ago.
    var wasDue: Date?
  }

  /// What came of one look.
  struct Look: Equatable, Sendable {
    var told: [News] = []
    /// Orders whose thing is now seen not to be so: from here on it can become news.
    var armed: [String] = []
    /// How long until one that must stay so for a while has done.
    var again: TimeInterval?
  }

  /// Since when each has been so.
  private var since: [String: Date] = [:]

  /// The line broke: what a thing did meanwhile isn't known, so a while begins again.
  mutating func lost() { since = [:] }

  mutating func look(_ orders: [StandingOrder], _ things: [String: HomeThing], _ now: Date) -> Look {
    var look = Look()
    since = since.filter { id, _ in orders.contains { $0.id == id } }
    for order in orders {
      guard let wait = order.home, let thing = things[wait.id], let isSo = wait.isSo(thing) else { continue }
      guard isSo else {
        since[order.id] = nil
        if order.isArmed != true { look.armed.append(order.id) }
        continue
      }
      guard order.isArmed == true else { continue }
      // A state knows since when it is so, also while Sosia was away; a number only since it was seen.
      let start = since[order.id] ?? (wait.becomes != nil ? min(max(thing.changed, order.since), now) : now)
      since[order.id] = start
      let due = start.addingTimeInterval((wait.minutes ?? 0) * 60)
      if due <= now {
        since[order.id] = nil
        look.told.append(News(order: order, wasDue: now.timeIntervalSince(due) > 90 ? due : nil))
      } else {
        look.again = min(look.again ?? .infinity, due.timeIntervalSince(now))
      }
    }
    return look
  }
}

/// Looks each time something at home changes while a standing order waits for it. It asks nothing of anybody.
@MainActor
final class HomeWatch {
  private let desk: HomeDesk
  private let book: OrderBook
  private let leftOut: () -> Set<String>
  private var sorter = HomeSorter()
  private var loop: Task<Void, Never>?
  private var later: Task<Void, Never>?

  /// `leftOut`: what the owner has since told Sosia never to look at.
  init(_ desk: HomeDesk, _ book: OrderBook, leftOut: @escaping () -> Set<String> = { [] }) {
    (self.desk, self.book, self.leftOut) = (desk, book, leftOut)
  }

  func start(_ found: @escaping @MainActor (HomeSorter.News) async -> Void) {
    guard loop == nil else { return }
    let ticks = desk.ticks()
    loop = Task { [weak self] in
      for await _ in ticks { await self?.look(found) }
    }
  }

  func stop() {
    loop?.cancel()
    later?.cancel()
    (loop, later) = (nil, nil)
  }

  private func look(_ found: @escaping @MainActor (HomeSorter.News) async -> Void) async {
    let orders = book.waits
    guard case .on = desk.status() else { return sorter.lost() }
    guard !orders.isEmpty else { return }
    let (all, leftOut) = (desk.now().things, leftOut())
    // Only those waited for: a home may have thousands.
    let ids = Set(orders.compactMap(\.home?.id)).subtracting(leftOut)
    let things = Dictionary(ids.compactMap { id in all[id].map { (id, $0) } }) { $1 }
    let look = sorter.look(orders, things, .now)
    for id in look.armed { _ = try? book.homeChanged(id, isTold: false) }
    for news in look.told {
      // Written first: told twice is worse than a note that it couldn't be kept.
      // Another look may have told it while this one was speaking.
      guard (try? book.homeChanged(news.order.id, isTold: true)) == true else { continue }
      await found(news)
    }
    later?.cancel()
    later = look.again.map { wait in
      Task { [weak self] in
        try? await Task.sleep(for: .seconds(wait + 0.05))
        guard !Task.isCancelled else { return }
        await self?.look(found)
      }
    }
  }
}
