import Foundation
import WidgetFacts

/// What a video said and how it held up, in memory for as long as its note is there (plan 119). Never written down, never logged.
nonisolated struct WatchBook: Sendable {
  /// A finished piece of speech, and how many seconds of sound came before its end.
  private struct Piece {
    let at: Double
    let words: String
    /// A check has had it.
    var isGiven = false

    var endsSentence: Bool { words.last { !"\"”’')".contains($0) }.map { ".?!…".contains($0) } ?? false }
  }

  /// What a check is given, and which pieces those are.
  struct Check: Sendable, Equatable {
    let said: String
    /// The end of what came before it, only to follow the rest.
    let before: String
    fileprivate let pieces: [Int]
  }

  private var pieces: [Piece] = []
  private(set) var topic = ""
  private(set) var claims: [WidgetCard.Claim] = []
  /// Seconds of sound heard so far. Silence doesn't count.
  private(set) var heard = 0.0
  private(set) var used = 0
  private var lastCheck = 0.0
  private var hasFailed = false
  private var lastClaim = 0

  /// With nothing telling in it, at least this many words go.
  static let long = 300
  /// The most claims of one check.
  static let most = 3

  mutating func said(_ words: String, at: Double) {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    heard = max(heard, at)
    if !words.isEmpty { pieces.append(Piece(at: at, words: words)) }
  }

  func words() -> String { pieces.map(\.words).joined(separator: " ") }

  mutating func forgetWords() { pieces = [] }

  // MARK: Checks

  /// The next check, if one is due. `isLast`: the video is over, so what is left goes without a wait.
  mutating func nextCheck(isLast: Bool = false) -> Check? {
    let since = heard - lastCheck
    guard isLast || since >= (used == 0 ? WatchPace.first : hasFailed ? WatchPace.again : WatchPace.apart) else {
      return nil
    }
    var new = pieces.indices.filter { !pieces[$0].isGiven }
    // A claim isn't cut in two, unless its end is long in coming.
    if !isLast, since < WatchPace.slight {
      new = Array(new.prefix { place in new.contains { $0 >= place && pieces[$0].endsSentence } })
    }
    guard let start = new.first else { return nil }
    let said = new.map { pieces[$0].words }.joined(separator: " ")
    let isDue =
      switch WatchSieve.best(in: said) {
      case 0: !isLast && since >= WatchPace.blind && said.split(whereSeparator: \.isWhitespace).count >= Self.long
      case 1: isLast || since >= WatchPace.slight
      default: true
      }
    guard isDue else { return nil }
    for place in new { pieces[place].isGiven = true }
    used += 1
    lastCheck = heard
    hasFailed = false
    return Check(said: WatchSieve.picked(from: said), before: Self.end(of: pieces[..<start].map(\.words)), pieces: new)
  }

  /// The last of it, from the start of a word.
  private static func end(of words: [String], limit: Int = 300) -> String {
    let all = words.suffix(12).joined(separator: " ")
    guard all.count > limit else { return all }
    return String(all.suffix(limit).drop { !$0.isWhitespace }.dropFirst())
  }

  /// It broke before it had shown anything: its words go with the next one.
  mutating func checkFailed(_ check: Check) {
    hasFailed = true
    for place in check.pieces where pieces.indices.contains(place) { pieces[place].isGiven = false }
  }

  // MARK: Claims

  mutating func isAbout(_ topic: String) { self.topic = topic }

  /// A new claim, being looked up.
  mutating func claim(_ words: String) -> Int {
    lastClaim += 1
    claims.append(.init(id: lastClaim, words: words))
    return lastClaim
  }

  /// An answer goes to its own claim, wherever that is by now, and only once. Without a source it is "Can't tell".
  mutating func answer(_ id: Int, _ verdict: WidgetCard.Verdict, _ reason: String, _ source: WidgetCard.ClaimSource?) {
    guard let place = claims.firstIndex(where: { $0.id == id }), claims[place].verdict == nil else { return }
    claims[place].source = source
    if source == nil, verdict != .open {
      (claims[place].verdict, claims[place].reason) = (.open, "I found no source for this one.")
    } else {
      (claims[place].verdict, claims[place].reason) = (verdict, reason)
    }
  }

  /// Those still being looked up won't be: all of them, or one check's.
  mutating func leaveOpen(_ reason: String, only ids: Set<Int>? = nil) {
    for place in claims.indices where claims[place].verdict == nil && ids?.contains(claims[place].id) != false {
      (claims[place].verdict, claims[place].reason) = (.open, reason)
    }
  }

  // MARK: What did they say about…

  /// The parts of the video about something, or none.
  func passages(about: String, limit: Int = 24_000) -> [String] {
    let wanted = WatchSieve.words(about).filter { $0.count > 2 && !Self.small.contains($0) }.map(Self.stem)
    guard !wanted.isEmpty else { return [] }
    let all = WatchSieve.sentences(words())
    let found = all.indices.filter { place in
      let words = WatchSieve.words(all[place]).map(Self.stem)
      return wanted.contains(where: words.contains)
    }
    var out: [ClosedRange<Int>] = []
    for place in found {
      let part = max(0, place - 1)...min(all.count - 1, place + 2)
      if let last = out.last, last.upperBound >= part.lowerBound - 1 {
        out[out.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound)
      } else {
        out.append(part)
      }
    }
    // The newest, when there is more than can be told.
    var (left, kept) = (limit, [String]())
    for part in out.reversed() {
      let words = all[part].joined(separator: " ")
      guard words.count <= left else { break }
      left -= words.count
      kept.insert(words, at: 0)
    }
    return kept
  }

  private static let small: Set<String> = [
    "the", "and", "about", "what", "that", "they", "them", "this", "was", "were", "said", "say", "with", "for", "from",
    "how", "why", "who", "when", "video",
  ]

  /// "batteries" and "battery" are the same word here.
  private static func stem(_ word: String) -> String {
    var word = word.replacing("'s", with: "")
    if word.hasSuffix("ies"), word.count > 4 { word = word.dropLast(3) + "y" }
    if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 { word.removeLast() }
    return word
  }
}
