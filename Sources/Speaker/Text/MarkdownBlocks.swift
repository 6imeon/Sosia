// Ported from Spark: backend/src/Spark.App/Voice/MarkdownBlocks.cs. Same rules.

/// The two Markdown blocks a voice doesn't read, a fenced code block and a table, found line by line. `ReplyChunker`
/// keeps each whole as one chunk and `Speakable` says it's on screen, so both use these same rules.
enum MarkdownBlocks {
  struct Fence: Equatable {
    let mark: Unit
    let length: Int
  }

  /// A fence opener: three or more backticks or tildes at the line's start (CommonMark), else nil.
  static func fence(_ line: [Unit]) -> Fence? {
    let text = line.trimmedStart()
    guard text.count >= 3, let mark = text.first, mark == Chars.backtick || mark == Chars.tilde else { return nil }
    let length = run(text, mark)
    return length >= 3 ? Fence(mark: mark, length: length) : nil
  }

  /// Whether a line still being written could become a fence ("`", "~~").
  static func mayOpenFence(_ line: [Unit]) -> Bool {
    let text = line.trimmedStart()
    guard (1..<3).contains(text.count), let mark = text.first, mark == Chars.backtick || mark == Chars.tilde else {
      return false
    }
    return run(text, mark) == text.count
  }

  /// Whether a line closes the fence: the same mark, at least as many, and nothing after.
  static func closes(_ line: [Unit], _ fence: Fence) -> Bool {
    let text = line.trimmed()
    return text.count >= fence.length && run(text, fence.mark) == text.count
  }

  /// The index of the closing line of the fence opened at `start`, or -1 if it isn't closed yet.
  static func fenceEnd(_ lines: [[Unit]], _ start: Int, _ count: Int, _ fence: Fence) -> Int {
    var i = start + 1
    while i < count {
      if closes(lines[i], fence) { return i }
      i += 1
    }
    return -1
  }

  /// The index of the last line of a table starting at `start`, or -1 if none starts there. A table is a line with a
  /// pipe followed by a delimiter row (GitHub's tables), or two lines that both start with a pipe; it runs on while
  /// its lines do (or, without leading pipes, while they hold one). Only the first `count` lines are looked at.
  static func tableEnd(_ lines: [[Unit]], _ start: Int, _ count: Int) -> Int {
    if start + 1 >= count || !lines[start].contains(Chars.pipe) { return -1 }
    let piped = startsWithPipe(lines[start])
    if !isDelimiterRow(lines[start + 1]) && !(piped && startsWithPipe(lines[start + 1])) { return -1 }
    var end = start + 1
    while end + 1 < count
      && (piped ? startsWithPipe(lines[end + 1]) : lines[end + 1].contains(Chars.pipe))
    {
      end += 1
    }
    return end
  }

  /// "|---|:--:|": pipes, dashes, colons and spaces only, with at least one pipe and one dash.
  static func isDelimiterRow(_ line: [Unit]) -> Bool {
    line.contains(Chars.pipe) && line.contains(Chars.dash)
      && line.allSatisfy { [Chars.pipe, Chars.dash, Chars.colon, Chars.space, Chars.tab].contains($0) }
  }

  private static func startsWithPipe(_ line: [Unit]) -> Bool { line.trimmedStart().first == Chars.pipe }

  private static func run(_ text: ArraySlice<Unit>, _ mark: Unit) -> Int {
    text.prefix { $0 == mark }.count
  }
}
