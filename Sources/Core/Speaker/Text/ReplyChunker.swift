// Ported from Spark: backend/src/Spark.App/Voice/ReplyChunker.cs. Same limits and marks; text is held as UTF-16
// code units, as .NET's StringBuilder holds it. Sosia's own (plan 53): initials ("U.K.") and more abbreviations ("St.",
// "Ltd.", "max.") don't end a sentence, by the lists marked as Sosia's below; and `sentence` (plan 100).

/// Cuts a turn's reply, as it streams, into the pieces a voice speaks one by one. One chunker per turn.
///
/// - The turn's first chunk is its first clause once that has `firstClauseWords` words (a , ; : — or – followed by a
///   space, so "1,000" stays whole), or its first sentence if that comes sooner: a voice reply often opens with a
///   clause, and speaking it on its own starts the audio sooner. Only the turn's first: after that the voice is
///   already talking, and later chunks are synthesised while earlier ones play.
/// - Then sentence by sentence: after . ! ? or … and a space, or at a line break. A sentence longer than `maxChunk`
///   characters is cut at the last space before it, never inside a word.
/// - A fenced code block or a table is one chunk, kept as written, so `Speakable` can say it's on screen.
/// - Once `maxSpoken` characters are spoken, the next chunk is "The rest is on screen." instead, and the turn says
///   nothing more.
///
/// `flush()` ends an assistant message: what's held is spoken at once, which is how the words before a tool call are
/// heard as the tool starts. The turn carries on after it, without the first-clause rule.
public struct ReplyChunker: Sendable {
  public static let firstClauseWords = 4
  public static let maxChunk = 300
  public static let maxSpoken = 1_500
  public static let restOnScreen = "The rest is on screen."

  private enum Kind { case text, code, table }

  // A cut: where the chunk ends (0 to wait for more text, -1 for none here) and what it is.
  private struct Cut: Equatable {
    let end: Int
    let kind: Kind
    static let wait = Cut(end: 0, kind: .text)
    static let none = Cut(end: -1, kind: .text)
  }

  private var held: [Unit] = []
  private var first = true
  private var lineStart = true
  private var stopped = false
  private var spoken = 0

  public init() {}

  /// More of the reply's text; returns the chunks it completes, in order.
  public mutating func push(_ text: String) -> [String] {
    if stopped || text.isEmpty { return [] }
    held.append(contentsOf: text.utf16)
    return take(final: false)
  }

  /// The assistant message has ended (a tool call follows, or the turn is over): everything held, as chunks.
  public mutating func flush() -> [String] {
    if stopped { return [] }
    let chunks = take(final: true)
    // The next message starts on a line of its own.
    lineStart = true
    return chunks
  }

  /// A sentence that goes with a drawing, whole. Not in Spark (plan 100): it is never "on screen" instead, so it neither counts
  /// towards `maxSpoken` nor stops at it. Counted, a long story lost its end.
  public mutating func sentence(_ text: String) -> [String] {
    let before = (spoken, stopped)
    defer { (spoken, stopped) = before }
    (spoken, stopped) = (0, false)
    return push(text) + flush()
  }

  private mutating func take(final: Bool) -> [String] {
    var chunks: [String] = []
    while !stopped {
      skipWhitespace()
      if held.isEmpty { break }
      let text = held
      let cut = nextCut(text, final)
      if cut.end <= 0 { break }
      held.removeFirst(cut.end)
      lineStart = false
      let piece = text[..<cut.end]
      say(cut.kind == .text ? Self.normalised(piece) : piece.trimmedEnd().string, cut.kind, &chunks)
    }
    return chunks
  }

  private mutating func skipWhitespace() {
    var i = 0
    while i < held.count && Chars.isWhiteSpace(held[i]) {
      if held[i] == Chars.newline { lineStart = true }
      i += 1
    }
    held.removeFirst(i)
  }

  private mutating func say(_ chunk: String, _ kind: Kind, _ chunks: inout [String]) {
    // A rule ("---") or a stray mark has nothing to say.
    if kind == .text && !chunk.utf16.contains(where: Chars.isLetterOrDigit) { return }
    // What it costs in speech: a block is only its one sentence.
    let length =
      switch kind {
      case .code: Speakable.codeBlockOnScreen.utf16.count
      case .table: Speakable.tableOnScreen.utf16.count
      case .text: chunk.utf16.count
      }
    if spoken + length > Self.maxSpoken {
      chunks.append(Self.restOnScreen)
      stopped = true
      held.removeAll()
      return
    }
    spoken += length
    first = false
    chunks.append(chunk)
  }

  private func nextCut(_ text: [Unit], _ final: Bool) -> Cut {
    if lineStart {
      let block = Self.block(text, final)
      if block != .none { return block }
    }
    return Cut(end: textEnd(text, final), kind: .text)
  }

  // A code block or table starting here, whole; wait while it may still be one; none if it isn't.
  private static func block(_ text: [Unit], _ final: Bool) -> Cut {
    let lines = text.lines()
    // The last line is still being written unless the message has ended.
    let complete = final ? lines.count : lines.count - 1
    if let fence = MarkdownBlocks.fence(lines[0]) {
      let close = MarkdownBlocks.fenceEnd(lines, 0, complete, fence)
      if close >= 0 { return Cut(end: endOfLine(lines, close), kind: .code) }
      return final ? Cut(end: text.count, kind: .code) : .wait
    }
    if complete == 0 {
      return MarkdownBlocks.mayOpenFence(lines[0]) || lines[0].contains(Chars.pipe) ? .wait : .none
    }
    if !lines[0].contains(Chars.pipe) { return .none }
    // A line with a pipe may be a table's header: its next line decides.
    if complete < 2 { return .wait }
    let last = MarkdownBlocks.tableEnd(lines, 0, complete)
    if last < 0 { return .none }
    // The line after the table's last may be another row.
    return last == complete - 1 && !final ? .wait : Cut(end: endOfLine(lines, last), kind: .table)
  }

  private static func endOfLine(_ lines: [[Unit]], _ index: Int) -> Int {
    var end = index  // the line breaks before it
    for i in 0...index { end += lines[i].count }
    return end
  }

  // Where the next text chunk ends: 0 to wait for more text.
  private func textEnd(_ text: [Unit], _ final: Bool) -> Int {
    for i in text.indices {
      if i > Self.maxChunk { return Self.longEnd(text, final) }
      let end: Int =
        switch text[i] {
        case Chars.newline: i
        case Chars.fullStop, Chars.of("!"), Chars.of("?"), Chars.ellipsis: sentenceEnd(text, i, final)
        case Chars.comma, Chars.of(";"), Chars.colon, Chars.emDash, Chars.enDash:
          first ? Self.clauseEnd(text, i, final) : -1
        default: -1
        }
      if end > Self.maxChunk { return Self.longEnd(text, final) }
      if end >= 0 { return end }
    }
    if text.count > Self.maxChunk { return Self.longEnd(text, final) }
    return final ? text.count : 0
  }

  // A sentence with no end in sight: cut at the last whitespace within the limit, else the first after it.
  private static func longEnd(_ text: [Unit], _ final: Bool) -> Int {
    var i = maxChunk
    while i > 0 {
      if Chars.isWhiteSpace(text[i]) { return i }
      i -= 1
    }
    i = maxChunk + 1
    while i < text.count {
      if Chars.isWhiteSpace(text[i]) { return i }
      i += 1
    }
    return final ? text.count : 0
  }

  private static let closers: Set<Unit> = [
    Chars.of(")"), Chars.of("]"), Chars.of("\""), Chars.of("'"), 0x201D, 0x2019, Chars.of("*"), Chars.of("_"),
    Chars.backtick,
  ]

  // After the mark and any closing quote, bracket or emphasis, if whitespace follows; -1 if it isn't an end, 0 to wait.
  private func sentenceEnd(_ text: [Unit], _ mark: Int, _ final: Bool) -> Int {
    var end = mark + 1
    while end < text.count && Self.closers.contains(text[end]) { end += 1 }
    if end == text.count { return final ? end : 0 }
    if !Chars.isWhiteSpace(text[end]) { return -1 }
    if text[mark] != Chars.fullStop { return end }

    // A full stop after an abbreviation or an initial rarely ends a sentence, nor does one after a list's number.
    let word = Self.wordBefore(text, mark)
    let lower = word.string.lowercased()
    if Self.neverEnds.contains(lower) || (word.count == 1 && Chars.isUpper(word[word.startIndex]) && word.string != "I")
    {
      return -1
    }
    if !word.isEmpty && word.allSatisfy(Chars.isAsciiDigit) && firstOnLine(text, mark - word.count) { return -1 }
    if Self.isInitials(word) || Self.endsBeforeOpener.contains(lower) {
      // Only a word that opens sentences ends it, and it has to have come whole to be known.
      if !final && !Self.nextWordIsWhole(text, end) { return 0 }
      let ends = text[end...].allSatisfy(Chars.isWhiteSpace) || SentenceStart.isNext(text[end...])
      return ends ? end : -1
    }
    if !Self.endsBeforeCapital.contains(lower) { return end }
    var next = end
    while next < text.count && Chars.isWhiteSpace(text[next]) { next += 1 }
    if next == text.count { return final ? end : 0 }
    return Chars.isUpper(text[next]) ? end : -1
  }

  // After a clause mark followed by whitespace, once the clause has enough words; a dash between numbers ("2 – 3") is
  // a range.
  private static func clauseEnd(_ text: [Unit], _ mark: Int, _ final: Bool) -> Int {
    if mark + 1 == text.count { return final ? -1 : 0 }
    if !Chars.isWhiteSpace(text[mark + 1]) || words(text, mark) < firstClauseWords { return -1 }
    if text[mark] == Chars.emDash || text[mark] == Chars.enDash {
      var before = mark - 1
      while before >= 0 && Chars.isWhiteSpace(text[before]) { before -= 1 }
      var after = mark + 1
      while after < text.count && Chars.isWhiteSpace(text[after]) { after += 1 }
      if after == text.count { return final ? -1 : 0 }
      let money: Set<Unit> = [Chars.pound, Chars.dollar, Chars.euro]
      if before >= 0 && Chars.isDigit(text[before]) && (Chars.isDigit(text[after]) || money.contains(text[after])) {
        return -1
      }
    }
    return mark + 1
  }

  // Words before the mark: tokens with a letter or digit in them, so a lone dash isn't one.
  private static func words(_ text: [Unit], _ end: Int) -> Int {
    var (count, counted) = (0, false)
    for i in 0..<end {
      if Chars.isWhiteSpace(text[i]) {
        counted = false
      } else if !counted && Chars.isLetterOrDigit(text[i]) {
        (count, counted) = (count + 1, true)
      }
    }
    return count
  }

  // The word before a full stop, without opening brackets, quotes or emphasis: "e.g", "Dr", "12".
  private static func wordBefore(_ text: [Unit], _ mark: Int) -> ArraySlice<Unit> {
    var start = mark
    while start > 0 && !Chars.isWhiteSpace(text[start - 1]) { start -= 1 }
    while start < mark && !Chars.isLetterOrDigit(text[start]) { start += 1 }
    return text[start..<mark]
  }

  private func firstOnLine(_ text: [Unit], _ index: Int) -> Bool {
    var index = index
    while index > 0 && (text[index - 1] == Chars.space || text[index - 1] == Chars.tab) { index -= 1 }
    return index == 0 ? lineStart : text[index - 1] == Chars.newline
  }

  // Never the end of a sentence: "e.g.", "Dr.", "vs.".
  private static let neverEnds: Set<String> = [
    "e.g", "i.e", "vs", "approx", "incl", "cf", "dr", "mr", "mrs", "ms", "prof",
  ]

  // The end only if a capital follows: "etc. Then" and "3 p.m. Then", but not "No. 5", "Thu. 23 Oct. at noon".
  private static let endsBeforeCapital: Set<String> = [
    "etc", "a.m", "p.m", "no", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    "mon", "tue", "tues", "wed", "thu", "thur", "thurs", "fri", "sat", "sun",
    // Sosia's own.
    "p", "pp", "fig", "figs", "vol", "est", "max", "min", "mins", "hr", "hrs", "tbsp", "tsp", "lb", "lbs", "oz", "dept",
    "ft",
    "ltd",
  ]

  // Sosia's own, and most are also in `Shorthand`, which says them: these stand before names ("Mt. Everest") and in them ("Apple Inc. Store"), so a capital isn't enough.
  private static let endsBeforeOpener: Set<String> = [
    "st", "mt", "inc", "co", "corp", "jr", "sr", "gen", "capt", "sgt", "lt", "rev", "ave", "rd",
  ]

  // "U.K", "U.S.A" and "Ph.D": letters with stops between.
  private static func isInitials(_ word: ArraySlice<Unit>) -> Bool {
    if word.string == "Ph.D" { return true }
    // Spark's list has these.
    if ["A.M", "P.M"].contains(word.string) { return false }
    guard word.count >= 3, word.count % 2 == 1 else { return false }
    return word.enumerated().allSatisfy { $0 % 2 == 0 ? Chars.isUpper($1) : $1 == Chars.fullStop }
  }

  private static func nextWordIsWhole(_ text: [Unit], _ end: Int) -> Bool {
    let next = text[end...].drop(while: Chars.isWhiteSpace)
    return next.contains(where: Chars.isWhiteSpace) || (next.first.map { !Chars.isUpper($0) } ?? false)
  }

  // Runs of whitespace (line breaks included) as one space, trimmed.
  private static func normalised(_ text: ArraySlice<Unit>) -> String {
    var normalised: [Unit] = []
    normalised.reserveCapacity(text.count)
    var space = false
    for c in text.trimmedStart().trimmedEnd() {
      if Chars.isWhiteSpace(c) {
        space = true
        continue
      }
      if space { normalised.append(Chars.space) }
      normalised.append(c)
      space = false
    }
    return normalised.string
  }
}
