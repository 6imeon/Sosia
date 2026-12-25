import Brain
import Foundation
import Hands
import Synchronization
import os

/// Something the owner asked to be told, at a time or when a file appears (plan 75). It only tells.
nonisolated struct StandingOrder: Codable, Equatable, Sendable, Identifiable {
  enum Repeats: String, Codable, CaseIterable, Sendable { case daily, weekdays, weekly }

  var id = UUID().uuidString
  /// What Sosia says then.
  var say: String
  /// When, for one that goes by the clock: the next time.
  var at: Date?
  var repeats: Repeats?
  /// Where a file is to appear.
  var folder: String?
  /// Words in its name; nil for any file.
  var file: String?
  /// Who is to write (plan 81), and in which app; nil for any that shows a notification.
  var from: String?
  var app: String?
  /// What a thing in the owner's home is to become (plan 82).
  var home: HomeWait?
  /// It has been seen not to be so since the order was made or last told: only then is it news.
  var isArmed: Bool?
  /// For each file, not only the first.
  var isEach = false
  /// For each file: those told already, and when each had changed.
  var told: [String: Date]?
  /// The time zone `at` was worked out in: nine o'clock is nine where the owner is.
  var zone: String?
  /// Files from before this don't count.
  var since = Date.now
  var isPaused = false

  static let sayLimit = 200

  /// "every weekday at 09:00", "when a new file with “export” in its name is in ~/Movies".
  var when: String {
    if let home { return "\(isEach ? "each time" : "when") \(home.words)" }
    if let from { return "each time \(from) messages you" + (app.map { " on \($0)" } ?? "") }
    if let at {
      let time = at.formatted(
        Date.FormatStyle(locale: Locale(identifier: "en_GB")).hour(.twoDigits(amPM: .omitted)).minute())
      switch repeats {
      case .daily: return "every day at \(time)"
      case .weekdays: return "every weekday at \(time)"
      case .weekly:
        let day = at.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide))
        return "every \(day) at \(time)"
      case nil: return "on \(DayWords.said((at, false)))"
      }
    }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let place = (folder ?? "").replacing(home, with: "~", maxReplacements: 1)
    return "\(isEach ? "each time" : "when") a new file\(file.map { " with “\($0)” in its name" } ?? "") is in \(place)"
  }

  /// The next time after `now`, for one that repeats.
  func next(after now: Date, calendar: Calendar = .current) -> Date? {
    guard let at, let repeats else { return nil }
    var made = calendar
    if let zone, let zone = TimeZone(identifier: zone) { made.timeZone = zone }
    // By the clock on the wall, so a clock change or another time zone doesn't move it.
    var wall = made.dateComponents([.hour, .minute], from: at)
    if repeats == .weekly { wall.weekday = made.component(.weekday, from: at) }
    var time = now
    repeat {
      guard let later = calendar.nextDate(after: time, matching: wall, matchingPolicy: .nextTime) else { return nil }
      time = later
    } while repeats == .weekdays && calendar.isDateInWeekend(time)
    return time
  }

  /// Its next time, where the owner is now.
  mutating func move(after now: Date, calendar: Calendar = .current) {
    guard let next = next(after: now, calendar: calendar) else { return }
    // The clock's own time is kept as it was asked for: a time the spring change skips is back the next day.
    (at, zone) = (next, calendar.timeZone.identifier)
  }
}

/// What came of an order: it is time, or a file is there.
nonisolated struct OrderNews: Equatable, Sendable {
  var say: String
  /// The file's name, from outside: data.
  var file: String?
  /// When it was for, if Sosia couldn't tell it then.
  var wasDue: Date?
  /// The message that came, from outside: data (plan 81).
  var message: MessageNews?
}

/// A file in a folder an order watches.
nonisolated struct SeenFile: Equatable, Sendable {
  var name: String
  var size: Int
  /// When it was put there or last changed.
  var changed: Date

  static func all(in folder: String) throws -> [SeenFile] {
    let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
    return try FileManager.default.contentsOfDirectory(
      at: URL(filePath: folder), includingPropertiesForKeys: keys, options: .skipsHiddenFiles
    ).compactMap { file in
      guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
      let changed = [values.addedToDirectoryDate, values.contentModificationDate].compactMap { $0 }.max()
      return changed.map { SeenFile(name: file.lastPathComponent, size: values.fileSize ?? 0, changed: $0) }
    }
  }

  /// Still being fetched, by its name.
  var isPart: Bool {
    ["download", "crdownload", "part", "partial", "tmp"].contains((name as NSString).pathExtension.lowercased())
  }
}

/// The owner's standing orders: one JSON file on this Mac, theirs to read and change, and whether they are on.
nonisolated final class OrderBook: Sendable {
  enum Failure: Error { case unreadable, full }
  static let limit = 20
  static let standard = URL.applicationSupportDirectory.appending(path: "Sosia/Standing orders.json")

  let file: URL
  private struct State {
    var isOn: Bool
    /// Who to look out for (plan 81), as the file last said: the watch asks each second.
    var wanted: [MessageWatch.Wanted] = []
    /// What to look out for at home (plan 82), the same way.
    var waits: [StandingOrder] = []
    /// Each watched file's size when last looked at, by order.
    var sizes: [String: [String: Int]] = [:]
    var sleeper: Task<Void, Never>?
    /// Something changed since the last look began.
    var isWoken = false
  }
  private let state: Mutex<State>
  /// Held for a read and the write that follows it.
  private let filing = Mutex(())
  private let saved: @Sendable (Bool) -> Void
  private let look: @Sendable (String) throws -> [SeenFile]

  init(
    isOn: Bool = false, file: URL = OrderBook.standard,
    look: @escaping @Sendable (String) throws -> [SeenFile] = { try SeenFile.all(in: $0) },
    saved: @escaping @Sendable (Bool) -> Void = { _ in }
  ) {
    (self.file, self.look, self.saved) = (file, look, saved)
    state = Mutex(State(isOn: isOn))
  }

  var isOn: Bool { state.withLock { $0.isOn } }

  func set(_ on: Bool) {
    state.withLock { $0.isOn = on }
    wake()
  }

  private func read() throws(Failure) -> [StandingOrder] {
    guard let data = FileManager.default.contents(atPath: file.path) else {
      if FileManager.default.fileExists(atPath: file.path) { throw .unreadable }
      keepWanted([])
      return []
    }
    guard let all = try? JSONDecoder.orders.decode([StandingOrder].self, from: data) else { throw .unreadable }
    keepWanted(all)
    return all
  }

  private func keepWanted(_ all: [StandingOrder]) {
    let wanted = all.filter { !$0.isPaused }.compactMap { order in
      order.from.map { MessageWatch.Wanted(order: order.id, from: $0, app: order.app) }
    }
    let waits = all.filter { !$0.isPaused && $0.home != nil }
    state.withLock { ($0.wanted, $0.waits) = (wanted, waits) }
  }

  /// The orders that wait for something at home, now.
  var waits: [StandingOrder] { state.withLock { $0.isOn ? $0.waits : [] } }

  /// One that waits for something at home was told, or is now seen not to be so.
  @discardableResult func homeChanged(_ id: String, isTold: Bool) throws -> Bool {
    var isNew = false
    try change { all in
      guard let index = all.firstIndex(where: { $0.id == id }), all[index].isArmed != !isTold else { return }
      isNew = true
      if isTold, !all[index].isEach { all.remove(at: index) } else { all[index].isArmed = !isTold }
    }
    return isNew
  }

  /// Whose messages to look out for now.
  var wanted: [MessageWatch.Wanted] { state.withLock { $0.isOn ? $0.wanted : [] } }

  /// All of them, on or off.
  var written: [StandingOrder] { (try? read()) ?? [] }

  private func change(_ work: (inout [StandingOrder]) throws -> Void) throws {
    try filing.withLock { _ in
      let before = try read()
      var all = before
      try work(&all)
      guard all != before else { return }
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try JSONEncoder.orders.encode(all).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
      keepWanted(all)
    }
  }

  /// The owner pressed Return for it, so they are on from now.
  func add(_ order: StandingOrder) throws {
    try change { all in
      guard all.count < Self.limit else { throw Failure.full }
      all.append(order)
    }
    let turnedOn = state.withLock { state in
      defer { state.isOn = true }
      return !state.isOn
    }
    if turnedOn { saved(true) }
    wake()
  }

  func remove(_ id: String) throws { try change { all in all.removeAll { $0.id == id } } }

  func pause(_ id: String, _ isPaused: Bool, now: Date = .now) throws {
    try change { all in
      guard let index = all.firstIndex(where: { $0.id == id }) else { return }
      all[index].isPaused = isPaused
      // What came while it was paused isn't told.
      all[index].since = now
      if all[index].home != nil { all[index].isArmed = nil }
      if !isPaused, let at = all[index].at, at <= now, all[index].repeats != nil { all[index].move(after: now) }
    }
    wake()
  }

  /// How long a repeated one may be late, as after the Mac slept, and still be worth telling.
  static let lateLimit: TimeInterval = 3_600
  static let toldLimit = 200

  /// What is due now. One that is done with goes from the file; one that repeats waits for its next time.
  func due(_ now: Date = .now) -> [OrderNews] {
    guard isOn else { return [] }
    var news: [OrderNews] = []
    do {
      try change { all in
        all = all.compactMap { order in
          // A message is told as it comes, by the watch, and a thing at home too.
          guard !order.isPaused, order.from == nil, order.home == nil else { return order }
          var order = order
          if order.repeats != nil, let zone = order.zone, zone != TimeZone.current.identifier {
            // The owner has travelled.
            order.move(after: now)
          }
          if let at = order.at {
            guard at <= now else { return order }
            let late = now.timeIntervalSince(at)
            if order.repeats == nil || late < Self.lateLimit {
              news.append(OrderNews(say: order.say, wasDue: late > 90 ? at : nil))
            }
            guard order.repeats != nil else { return nil }
            order.move(after: now)
            return order
          }
          let found = landed(order, now)
          guard let first = found.first else { return order }
          guard order.isEach else {
            news.append(OrderNews(say: order.say, file: first.name))
            return nil
          }
          for file in found {
            news.append(OrderNews(say: order.say, file: file.name))
            order.told = (order.told ?? [:]).merging([file.name: file.changed]) { $1 }
          }
          // Only the latest are remembered one by one; what is older than those is past.
          if let told = order.told, told.count > Self.toldLimit {
            let latest = told.sorted { $0.value > $1.value }.prefix(Self.toldLimit / 2)
            order.told = Dictionary(uniqueKeysWithValues: latest.map { ($0.key, $0.value) })
            order.since = latest.last?.value ?? order.since
          }
          return order
        }
      }
    } catch {
      Logger(subsystem: "app.sosia", category: "orders").error("the standing orders couldn't be read or kept")
      return []
    }
    return news
  }

  /// New files that fit, and have stopped growing: the same size at two looks.
  private func landed(_ order: StandingOrder, _ now: Date) -> [SeenFile] {
    guard let folder = order.folder, let all = try? look(folder) else { return [] }
    let new = all.filter { file in
      file.changed > order.since && !file.isPart
        // The file keeps whole seconds.
        && (order.told?[file.name]).map { file.changed.timeIntervalSince($0) >= 1 } ?? true
        && (order.file.map { file.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
          ?? true)
    }
    return state.withLock { state in
      let before = state.sizes[order.id] ?? [:]
      state.sizes[order.id] = Dictionary(new.map { ($0.name, $0.size) }, uniquingKeysWith: { $1 })
      return new.filter { before[$0.name] == $0.size && now.timeIntervalSince($0.changed) >= 2 }
    }
  }

  // MARK: Waiting

  static let fileGap: TimeInterval = 5

  /// How long until the next look. Nil: there is nothing to wait for.
  func pause(_ now: Date = .now) -> TimeInterval? {
    guard isOn else { return nil }
    // It can't be read, or has gone for a moment, as when the owner saves it: looked at again soon.
    guard let all = try? read(), FileManager.default.fileExists(atPath: file.path) else { return 30 }
    return all.filter { !$0.isPaused }.map { order in
      // The clock may be changed, or the Mac sleep: never far off.
      order.from != nil || order.home != nil
        ? 30 : order.at.map { min(max($0.timeIntervalSince(now), 0.2), 30) } ?? Self.fileGap
    }.min()
  }

  /// Runs for as long as the app: waits, looks, and gives the news.
  func run(_ tell: @escaping @Sendable ([OrderNews]) async -> Void) async {
    while !Task.isCancelled {
      state.withLock { $0.isWoken = false }
      let news = due()
      if !news.isEmpty { await tell(news) }
      let gap = pause() ?? 3_600
      let sleeper = Task { _ = try? await Task.sleep(for: .seconds(gap), tolerance: .seconds(min(gap / 5, 2))) }
      let isWoken = state.withLock { state in
        state.sleeper = sleeper
        return state.isWoken
      }
      if isWoken { sleeper.cancel() }
      await withTaskCancellationHandler {
        await sleeper.value
      } onCancel: {
        sleeper.cancel()
      }
    }
  }

  private func wake() {
    state.withLock { state in
      state.isWoken = true
      state.sleeper?.cancel()
    }
  }
}

nonisolated extension JSONDecoder {
  fileprivate static var orders: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}

nonisolated extension JSONEncoder {
  fileprivate static var orders: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }
}
