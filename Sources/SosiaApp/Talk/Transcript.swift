/// The conversation so far, kept short, so a restarted brain can be told what it missed (`TurnInput.recap`). It
/// holds what the user and Sosia said: kept in memory only, never logged or written to disk.
nonisolated struct Transcript {
  /// The most it keeps, in characters; older lines go first.
  static let limit = 4_000

  private var lines: [String] = []
  private var length = 0

  mutating func user(_ text: String) { append("User: \(text)") }

  /// What the user heard of Sosia's reply.
  mutating func sosia(_ text: String) {
    guard !text.isEmpty else { return }
    append("You: \(text)")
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
