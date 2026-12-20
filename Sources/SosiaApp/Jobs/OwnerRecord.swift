import Foundation
import Synchronization

/// A background task's owner words (plan 30): what the owner said when it started, what they told it since, and the
/// answers they clicked on its card. A task types into another app only text these words back, and names the words
/// it used; `covers` checks the quote is really here. Kept in memory only, never logged.
nonisolated final class OwnerRecord: Sendable {
  private let entries = Mutex<[String]>([])

  init(_ first: String = "") {
    add(first)
  }

  func add(_ words: String) {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return }
    entries.withLock { $0.append(words) }
  }

  /// Everything the owner said to this task, oldest first, a line each.
  var all: String { entries.withLock { $0.joined(separator: "\n") } }

  /// The last two things the owner said to this task, for Ask when risky: as the conductor reads this turn and the
  /// one before, not everything since the task started.
  var recent: String { entries.withLock { $0.suffix(2).joined(separator: "\n") } }

  /// Whether `quote` is the owner's own words: found in one thing they said, with case, spacing and punctuation
  /// ignored, on word boundaries. It is at least two words, or the whole of what they said that time (a one-word
  /// answer, such as "yes").
  func covers(_ quote: String) -> Bool {
    let words = Self.words(quote)
    guard !words.isEmpty else { return false }
    return entries.withLock { entries in
      entries.contains { entry in
        let said = Self.words(entry)
        return said == words || (words.count >= 2 && Self.run(words, in: said))
      }
    }
  }

  /// Whether the quote's words are in `text`, in order and together, so the text is built on them.
  static func contains(_ text: String, _ quote: String) -> Bool {
    let words = words(quote)
    return !words.isEmpty && run(words, in: Self.words(text))
  }

  private static func run(_ words: [String], in said: [String]) -> Bool {
    guard said.count >= words.count else { return false }
    return (0...(said.count - words.count)).contains { start in Array(said[start..<start + words.count]) == words }
  }

  /// Lowercased words: letters and digits only, so "Use the dark theme." matches "use the dark theme".
  static func words(_ text: String) -> [String] {
    text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
  }
}
