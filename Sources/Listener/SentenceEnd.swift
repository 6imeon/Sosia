// Ported from Spark: backend/src/Spark.Speech/Listening/SentenceEnd.cs. Same word list and patterns.
import Foundation

/// Speechy's finished-sentence rule: Smart Turn hears only audio, and calls some whole questions unfinished; Parakeet
/// punctuates, and a speaker cut off mid-sentence gets no closing mark. So words that end a sentence shorten the wait. A
/// question or exclamation mark counts as it is; a full stop only after a word that can end a sentence, since the
/// recogniser may put one after a fragment ("…for the."); an ellipsis never counts.
enum SentenceEnd {
  private static let unfinishedLastWords: Set<String> = [
    "a", "an", "the", "and", "but", "or", "so", "because", "if", "to", "of", "for",
    "with", "about", "from", "in", "on", "at", "by", "as", "than", "like",
    "um", "uh", "er", "erm", "hmm",
    "my", "your", "our", "their", "his", "her", "its", "this", "that", "these", "those",
  ]

  // A sentence's last mark, not part of an ellipsis, with any closing quotes or brackets after it. Literal patterns,
  // checked by the tests: they always compile.
  // swift-format-ignore: NeverUseForceTry
  private static let mark = try! NSRegularExpression(pattern: #"(?<![.…])[.?!]["')\]]*$"#)
  // swift-format-ignore: NeverUseForceTry
  private static let word = try! NSRegularExpression(pattern: "[a-z']+")

  static func readsFinished(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    guard let end = mark.firstMatch(in: trimmed as String, range: NSRange(location: 0, length: trimmed.length)) else {
      return false
    }
    let first = trimmed.substring(with: end.range).first
    if first == "?" || first == "!" { return true }
    let lower = text.lowercased() as NSString
    guard let last = word.matches(in: lower as String, range: NSRange(location: 0, length: lower.length)).last else {
      return false
    }
    return !unfinishedLastWords.contains(lower.substring(with: last.range))
  }
}
