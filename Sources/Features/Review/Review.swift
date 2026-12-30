import Foundation

/// One thing the owner said was wrong (plan 106).
nonisolated struct ReviewItem: Codable, Sendable, Equatable, Identifiable {
  enum Priority: String, Codable, Sendable, CaseIterable { case low, medium, high }

  static let titleLimit = 60
  static let seenLimit = 240

  let id: Int
  /// Their exact words. More than one when it was joined, or they said more of it.
  var said: [String]
  /// The model's few words for it. Until then, what they said.
  var title: String?
  var called: String?
  var couldBe: String?
  /// What the model sees in the picture.
  var seen: String?
  var place: ReviewPlace
  var target: ReviewTarget?
  /// Only as they gave it.
  var priority: Priority?
  /// The names of its pictures, in `pictures`: the window, and closer round what was pointed at.
  var pictures: [String] = []
  /// The movement round it, as a strip of moments, among its pictures' files (plan 108).
  var film: String?
  /// It is about a movement, so the strip stays. Nil until somebody knows.
  var moves: Bool?
  /// The strip, once it is known to be what they meant.
  var movement: String? { moves == true ? film : nil }
  var at: Date
  /// What the agent wrote of it: its own words, so data (plan 107). Or what Sosia changed itself (plan 110).
  var outcome: Outcome?
  /// What was done for it before, when it still wasn't right.
  var tried: [String]?
  /// The place as it was when they looked again, the newest.
  var now: String?
  /// The owner's own word on it: right, or not yet.
  var isGood: Bool?
  /// Dropped from the finished list, where it can be put back until the list is closed.
  var isDropped: Bool?

  struct Outcome: Codable, Sendable, Equatable {
    /// "fixed", "not fixed" or "question".
    var state: String
    var words: String
    /// When Sosia did it itself; nil for an agent's.
    var own: Date?
    var line: String { "\(state): \(DataWords.plain(words, 200))" }
  }

  /// Still to be put right.
  var isOpen: Bool { isDropped != true && isGood != true }
  /// Sosia changed it, and nobody has looked at it since.
  var isChanged: Bool { isOpen && outcome?.own != nil }
  /// The model has had it.
  var isNoted: Bool { title != nil }
  var name: String { title ?? DataWords.plain(said.first ?? "", Self.titleLimit) }
}

/// What the owner and Sosia went through together. It only keeps things: what it changes on disk is `ReviewFolder`'s.
nonisolated struct Review: Codable, Sendable, Equatable {
  enum Failure: Error, Equatable {
    case unknown(Int)
    case same
    var words: String {
      switch self {
      case .unknown(let id): "not_found: there is no item \(id)"
      case .same: "bad_args: two different items are needed to join"
      }
    }
  }

  /// What is watched, as the owner knows it.
  var subject: String
  var began: Date
  private(set) var items: [ReviewItem] = []
  /// Where it is made, as Sosia found it when it began: a proposal (plan 107).
  var folder: String?
  /// A game, or something else that moves: the last seconds are kept while it is on (plan 108).
  var moves: Bool?
  /// Sosia has offered to have the game say where in it one is.
  var offeredPlace: Bool?
  /// Each time some of it was sent to an agent, the newest last.
  var sent: [Sent]?

  struct Sent: Codable, Sendable, Equatable {
    var project: String
    /// Its copy's name there.
    var name: String
    var agent: String
    var ids: [Int]
    var at: Date
    /// When what the agent wrote was written, once it has been read: the same isn't read twice.
    var read: Date?
  }

  /// Never used again, so "drop 3" can't mean another one later, and no picture is written over.
  private(set) var nextID = 1

  init(of subject: String, began: Date = .now) { (self.subject, self.began) = (subject, began) }

  subscript(id: Int) -> ReviewItem? { items.first { $0.id == id } }

  /// Those the model hasn't named yet: they wait their turn.
  var waiting: [ReviewItem] { items.filter { !$0.isNoted } }
  /// Without the dropped ones.
  var kept: [ReviewItem] { items.filter { $0.isDropped != true } }

  /// Still to be done by somebody: open, and not changed by Sosia already.
  var undone: [ReviewItem] { items.filter { $0.isOpen && !$0.isChanged } }

  /// Kept before anybody has understood it.
  mutating func add(
    said: String, place: ReviewPlace, target: ReviewTarget? = nil, pictures: [String] = [], at: Date = .now
  ) -> ReviewItem {
    let item = ReviewItem(id: nextID, said: [said], place: place, target: target, pictures: pictures, at: at)
    nextID += 1
    items.append(item)
    return item
  }

  mutating func change(_ id: Int, _ body: (inout ReviewItem) -> Void) throws(Failure) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { throw .unknown(id) }
    body(&items[index])
  }

  /// One remark can hold two things: the second gets its words, place and pictures too.
  mutating func split(_ id: Int) throws(Failure) -> ReviewItem {
    guard let item = self[id] else { throw .unknown(id) }
    var new = add(
      said: item.said.joined(separator: " "), place: item.place, target: item.target, pictures: item.pictures)
    new.film = item.film
    items[items.count - 1] = new
    return new
  }

  /// Returns the pictures nothing else uses now, so they can go too.
  @discardableResult
  mutating func drop(_ id: Int) throws(Failure) -> [String] {
    guard let index = items.firstIndex(where: { $0.id == id }) else { throw .unknown(id) }
    let gone = items.remove(at: index)
    return unused(gone.pictures + [gone.now, gone.film].compactMap { $0 })
  }

  /// Those of these pictures that nothing on the list has.
  func unused(_ pictures: [String]) -> [String] {
    let used = Set(items.flatMap { $0.pictures + [$0.film, $0.now].compactMap { $0 } })
    return pictures.filter { !used.contains($0) }
  }

  /// `other` becomes part of `id`: its words and pictures stay, and its strip when it is about a movement. Returns the
  /// pictures nothing uses now.
  @discardableResult
  mutating func join(_ other: Int, into id: Int) throws(Failure) -> [String] {
    guard id != other else { throw .same }
    guard let more = self[other] else { throw .unknown(other) }
    // One that was dropped would take the other with it.
    guard self[id]?.isDropped != true, more.isDropped != true else {
      throw .unknown(more.isDropped == true ? other : id)
    }
    try change(id) { item in
      item.said += more.said
      item.pictures += more.pictures.filter { !item.pictures.contains($0) }
      if let film = more.movement, film != item.film {
        if item.movement == nil { (item.film, item.moves) = (film, true) } else { item.pictures.append(film) }
      }
      item.priority = [item.priority, more.priority].compactMap { $0 }.max { $0.weight < $1.weight }
      item.called = item.called ?? more.called
      item.couldBe = item.couldBe ?? more.couldBe
    }
    return try drop(other)
  }

  /// `review.md`: for the owner to read, and for an agent.
  var markdown: String {
    var lines = ["# Review of \(DataWords.plain(subject, 120))", "", began.formatted(Self.day), ""]
    for item in kept {
      lines += ["## \(item.id). \(DataWords.plain(item.name, ReviewItem.titleLimit))", ""]
      for said in item.said { lines.append("- Said: “\(DataWords.plain(said, 1_000))”") }
      let more: [(String, String?)] = [
        ("It’s called", item.called), ("It could be", item.couldBe.map { "\($0) (a guess)" }), ("Seen", item.seen),
        ("Priority", item.priority?.rawValue),
        (item.outcome?.own == nil ? "The agent says" : "Sosia says", item.outcome?.line),
        ("Looked at again", item.isGood.map { $0 ? "right" : "not yet" }),
      ]
      for (label, text) in more { if let text { lines.append("- \(label): \(DataWords.plain(text, 400))") } }
      lines.append("- Place: \(item.place.words)")
      if let target = item.target { lines.append("- Pointed at: \(target.words)") }
      for picture in item.pictures { lines.append("- Picture: ![](pictures/\(picture))") }
      if let film = item.movement { lines.append("- Movement: ![](pictures/\(film))") }
      lines.append("")
    }
    return lines.joined(separator: "\n")
  }

  private static let day = Date.FormatStyle(date: .long, time: .shortened, locale: Locale(identifier: "en_GB"))
}

nonisolated extension ReviewItem.Priority {
  fileprivate var weight: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
