import Foundation

/// A .NET `Regex` as `Speakable` uses it, on ICU's `NSRegularExpression`: the same UTF-16 indices, `$1` in
/// templates, and a match evaluator that sees the text being replaced.
struct Pattern: Sendable {
  private let regex: NSRegularExpression

  /// Only ever given literal patterns, each run by the tests, so they always compile.
  init(_ pattern: String, ignoreCase: Bool = false) {
    // swift-format-ignore: NeverUseForceTry
    regex = try! NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
  }

  func isMatch(_ text: String) -> Bool {
    regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
  }

  /// `Regex.Replace(text, template)`.
  func replace(_ text: String, _ template: String) -> String {
    regex.stringByReplacingMatches(
      in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
  }

  /// `Regex.Replace(text, evaluator)`: each match, left to right, replaced by what `evaluate` returns.
  func replace(_ text: String, _ evaluate: (Match) -> String) -> String {
    let source = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
    if matches.isEmpty { return text }
    let result = NSMutableString()
    var at = 0
    for match in matches {
      result.append(source.substring(with: NSRange(location: at, length: match.range.location - at)))
      result.append(evaluate(Match(source: source, result: match)))
      at = match.range.location + match.range.length
    }
    result.append(source.substring(from: at))
    return result as String
  }
}

/// One match, with the text it was found in.
struct Match {
  let source: NSString
  let result: NSTextCheckingResult

  var value: String { source.substring(with: result.range) }
  /// Where the match starts, in UTF-16 units.
  var index: Int { result.range.location }
  /// Its length, in UTF-16 units.
  var length: Int { result.range.length }

  /// A group's text: empty when it didn't take part, as .NET's `Group.Value`.
  func group(_ number: Int) -> String {
    let range = result.range(at: number)
    return range.location == NSNotFound ? "" : source.substring(with: range)
  }

  /// `Group.Success`.
  func took(_ number: Int) -> Bool { result.range(at: number).location != NSNotFound }

  /// The UTF-16 unit at `index` in the text being replaced.
  func unit(at index: Int) -> Unit { source.character(at: index) }
}
