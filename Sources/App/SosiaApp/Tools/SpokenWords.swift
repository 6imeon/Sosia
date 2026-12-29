import Synchronization

/// Everything the user has said this session, kept for the provenance rule (docs/research/eyes-hands-safety.md
/// §7.2): text on screen that the user never said makes a step ask first. Each turn is kept apart, so "Ask when
/// risky" can read the last two (plan 23). Holds what was said: never log it.
nonisolated final class SpokenWords: Sendable {
  /// What was said in each turn: its first words, then any steers.
  private let turns = Mutex<[[String]]>([])

  /// A new turn's words, or (`newTurn` false) a steer's, which belong to the turn under way.
  func add(_ text: String, newTurn: Bool = true) {
    turns.withLock { turns in
      if newTurn || turns.isEmpty {
        turns.append([text])
      } else {
        turns[turns.count - 1].append(text)
      }
    }
  }

  func clear() { turns.withLock { $0 = [] } }

  /// Everything said this session.
  var all: String { turns.withLock { Self.joined($0[...]) } }

  /// What was said in this turn, with its steers.
  var latest: String { turns.withLock { Self.joined($0.suffix(1)) } }

  /// The last `count` things said, oldest first. A click on a card was a turn too, with nothing said in it.
  func last(_ count: Int) -> [String] { turns.withLock { $0.flatMap(\.self).filter { !$0.isEmpty }.suffix(count) } }

  /// What was said in this turn and the one before.
  var recent: String { turns.withLock { Self.joined($0.suffix(2)) } }

  private static func joined(_ turns: ArraySlice<[String]>) -> String {
    turns.map { $0.joined(separator: "\n") }.joined(separator: "\n")
  }
}
