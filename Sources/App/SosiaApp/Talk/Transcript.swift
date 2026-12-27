import Foundation

/// The conversation so far, kept short, so a restarted brain can be told what it missed (`TurnInput.recap`). It
/// holds what the user and Sosia said: kept in memory only, never logged or written to disk.
nonisolated struct Transcript {
  /// The most it keeps, in characters; older lines go first. About 6,000 tokens: a long talk that is started afresh has
  /// only this (plan 100).
  static let limit = 24_000

  private var lines: [String] = []
  private var length = 0

  mutating func user(_ text: String) { append("User: \(text)") }

  /// What the user heard of Sosia's reply.
  mutating func sosia(_ text: String) {
    guard !text.isEmpty else { return }
    append("You: \(text)")
  }

  /// What Sosia did in a turn, by the names the owner saw. A control's own label is left out: it is the screen's text, and the
  /// recap is told in Sosia's voice.
  mutating func did(_ steps: [String]) {
    var named: [String] = []
    for step in steps {
      let name = step.prefix { $0 != "“" }.trimmingCharacters(in: .whitespaces)
      if !name.isEmpty, name != named.last { named.append(name) }
    }
    if !named.isEmpty { append("(You did: \(named.joined(separator: ", ")))") }
  }

  var recap: String? { lines.isEmpty ? nil : lines.joined(separator: "\n") }

  private mutating func append(_ line: String) {
    lines.append(line)
    length += line.count + 1
    while length > Self.limit, lines.count > 1 {
      length -= lines.removeFirst().count + 1
    }
  }
}
