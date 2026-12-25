// Ported from Spark: backend/src/Spark.Speech/Listening/Vocabulary.cs. Same patterns.
import Foundation

/// Names restored after recognition, never used to bias it, as speechy's server restores them: case, and any spacing
/// or hyphens between a name's words ("bluefin", "blue-fin"); an acronym also with dots or spaces between its letters
/// ("a.b.c.", "a b c"). Only whole words match. The list is configuration.
///
/// Quarters too, whatever the list: a capital Q with a spoken one to four ("Q-free", "Q three") is Q1 to Q4. "Q for" is
/// ordinary English, so "for" isn't one.
public struct Vocabulary: Sendable {
  // A literal pattern, checked by the tests: it always compiles.
  // swift-format-ignore: NeverUseForceTry
  private static let quarter = try! NSRegularExpression(
    pattern: #"(?<!\w)Q[\s\-]?(?i:(one|two|three|free|four))(?!\w)"#)
  private let terms: [(pattern: NSRegularExpression, term: String)]

  public init(_ terms: [String]) {
    self.terms = terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      .compactMap { term in Self.pattern(term).map { ($0, term) } }
  }

  public func restore(_ text: String) -> String {
    var text = Self.replace(Self.quarter, in: text) { match, source in
      switch source.substring(with: match.range(at: 1)).lowercased() {
      case "one": "Q1"
      case "two": "Q2"
      case "four": "Q4"
      default: "Q3"  // "three", or "free" as it's often heard
      }
    }
    for (pattern, term) in terms { text = Self.replace(pattern, in: text) { _, _ in term } }
    return text
  }

  private static func pattern(_ term: String) -> NSRegularExpression? {
    let words = term.split(separator: " ", omittingEmptySubsequences: true)
    let acronym = words.count == 1 && term.count <= 6 && term.allSatisfy { $0.isASCII && $0.isUppercase }
    let letters = term.map { NSRegularExpression.escapedPattern(for: String($0)) }
    // An acronym's last dot only in the dotted form ("a.b.c."): "…at abc." keeps the full stop that ends the sentence.
    let body =
      acronym
      ? #"(?:\#(letters.joined(separator: #"\.\s?"#))\.?|\#(letters.joined(separator: #"\s?"#)))"#
      : words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s\-]*"#)
    return try? NSRegularExpression(pattern: #"(?<!\w)\#(body)(?!\w)"#, options: [.caseInsensitive])
  }

  private static func replace(
    _ pattern: NSRegularExpression, in text: String, with replacement: (NSTextCheckingResult, NSString) -> String
  ) -> String {
    let source = text as NSString
    let output = NSMutableString()
    var at = 0
    for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
      output.append(source.substring(with: NSRange(location: at, length: match.range.location - at)))
      output.append(replacement(match, source))
      at = match.range.location + match.range.length
    }
    output.append(source.substring(from: at))
    return output as String
  }
}
