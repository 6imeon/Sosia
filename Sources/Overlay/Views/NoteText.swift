import AppKit
import CoreText

/// A note's words laid out on its card, each in its place (plan 54). The one thing that measures a note, so the card,
/// the place found for it and the hit test agree. Words added at the end never move the ones before them.
/// In points from the card's top-left corner, y down.
nonisolated struct NoteText {
  private typealias Look = Tokens.ScreenNote

  /// A line of the note as written: "# " starts a title, "- " an item.
  struct Paragraph: Equatable {
    enum Kind: Equatable {
      case plain, title, item
    }
    var kind: Kind
    var text: String
    /// An empty line came before it.
    var spaced = false
  }

  /// A word, or an item's dot, ready to draw.
  struct Word {
    let text: String
    let line: CTLine
    /// Where its baseline starts.
    let at: CGPoint
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    /// The letters before it, for the pace.
    let start: Double
    let isDot: Bool
    let kind: Paragraph.Kind
    /// The card's size with everything up to this word on it.
    let box: CGSize

    /// The same word in the same place, so its layer can stay. The space after a word comes only with the next one.
    func isSame(as other: Word) -> Bool { at == other.at && reads(as: other) }

    func reads(as other: Word) -> Bool { kind == other.kind && bare == other.bare }

    /// `other` is this one with more at its end: a line written right to left, or characters without spaces.
    func grows(into other: Word) -> Bool { at == other.at && kind == other.kind && other.bare.hasPrefix(bare) }

    private var bare: String { text.trimmingCharacters(in: .whitespaces) }
  }

  private(set) var words: [Word] = []
  private(set) var letters = 0.0
  /// The card's size, padding and all.
  private(set) var size = CGSize.zero

  init(_ note: ScreenNote, within room: CGFloat = .infinity) {
    let widest = NoteMetrics.widest(points: note.points, within: room)
    let plain = NoteMetrics.font(of: note)
    let title = NoteMetrics.titleFont(of: note)
    let indent = (note.points * Look.itemIndent).rounded()
    let top = Look.padding.top
    var right: CGFloat = 0
    var y = top
    var bottom = top
    func box() -> CGSize {
      CGSize(width: right.rounded(.up) + Look.padding.left + Look.padding.right, height: bottom + Look.padding.bottom)
    }
    for (index, paragraph) in Self.paragraphs(note.text).enumerated() {
      if index > 0 { y += paragraph.spaced ? Look.paragraphGap : Look.lineGap }
      let font = paragraph.kind == .title ? title : plain
      let height = NoteMetrics.lineHeight(font)
      // The words sit in the middle of their line.
      let rise = (height - (font.ascender - font.descender)) / 2 + font.ascender
      let left = paragraph.kind == .item ? indent : 0
      let attributes: [NSAttributedString.Key: Any] = [
        .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
      ]
      func add(_ text: String, _ line: CTLine, x: CGFloat, isDot: Bool = false) {
        var (ascent, descent) = (CGFloat.zero, CGFloat.zero)
        let full = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let width = CGFloat(full - CTLineGetTrailingWhitespaceWidth(line))
        right = max(right, x + width)
        bottom = y + height
        words.append(
          Word(
            text: text, line: line, at: CGPoint(x: Look.padding.left + x, y: (y + rise).rounded()), width: width,
            ascent: ascent, descent: descent, start: letters, isDot: isDot, kind: paragraph.kind, box: box()))
        if !isDot { letters += Double(text.count) }
      }
      if paragraph.kind == .item {
        add(
          "•", CTLineCreateWithAttributedString(NSAttributedString(string: "•", attributes: attributes)), x: 1,
          isDot: true)
      }
      let string = paragraph.text as NSString
      let setter = CTTypesetterCreateWithAttributedString(
        NSAttributedString(string: paragraph.text, attributes: attributes))
      var start = 0
      while start < string.length {
        let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(max(widest - left, note.points))))
        let whole = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
        for piece in Self.pieces(of: string, in: NSRange(location: start, length: count), line: whole) {
          let line = CTTypesetterCreateLine(setter, CFRange(location: piece.location, length: piece.length))
          let x = piece.length == count ? 0 : CTLineGetOffsetForStringIndex(whole, piece.location, nil)
          add(string.substring(with: piece), line, x: left + CGFloat(x))
        }
        start += count
        y += height
      }
    }
    size = words.last?.box ?? CGSize(width: Look.padding.left + Look.padding.right, height: top + Look.padding.bottom)
  }

  /// The note's lines, trimmed, without the empty ones.
  static func paragraphs(_ text: String) -> [Paragraph] {
    var found: [Paragraph] = []
    var spaced = false
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let line = line.trimmingCharacters(in: .whitespaces)
      let mark = line.prefix { !$0.isWhitespace }
      let rest = String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
      var paragraph = Paragraph(kind: .plain, text: line, spaced: spaced && !found.isEmpty)
      if ["-", "*", "•"].contains(mark) {
        paragraph.kind = .item
        paragraph.text = rest
      } else if ["#", "##", "###"].contains(mark) {
        paragraph.kind = .title
        paragraph.text = rest
      }
      guard !paragraph.text.isEmpty else {
        spaced = spaced || line.isEmpty
        continue
      }
      spaced = false
      found.append(paragraph)
    }
    return found
  }

  /// The note as VoiceOver says it: without its marks.
  static func spoken(_ text: String) -> String { paragraphs(text).map(\.text).joined(separator: "\n") }

  /// The part of a note still being written that can show: its whole words. The last word may be half a word.
  static func whole(_ text: String) -> String {
    guard let last = text.lastIndex(where: { $0.isWhitespace || isUnspaced($0) }) else { return "" }
    return String(text[...last])
  }

  /// Written without spaces between words: Chinese, Japanese, Thai, Lao, Khmer, Burmese.
  private static func isUnspaced(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first?.value, scalar >= 0x0E00 else { return false }
    return (0x0E00...0x0EFF).contains(scalar) || (0x1000...0x109F).contains(scalar)
      || (0x1780...0x17FF).contains(scalar) || (0x2E80...0x9FFF).contains(scalar)
      || (0xF900...0xFAFF).contains(scalar) || (0xFF00...0xFFEF).contains(scalar)
      || (0x20000...0x3FFFF).contains(scalar)
  }

  /// A drawn line cut into what shows at a time: words with the space after them, or a few characters where a script
  /// has no spaces. A line with words written right to left stays whole, as its order on screen isn't its order in
  /// the text.
  private static func pieces(of string: NSString, in range: NSRange, line: CTLine) -> [NSRange] {
    let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    if runs.contains(where: { CTRunGetStatus($0).contains(.rightToLeft) }) { return [range] }
    var pieces: [NSRange] = []
    var start = range.location
    var end = start
    var held = 0
    var afterSpace = false
    func cut() {
      if end > start { pieces.append(NSRange(location: start, length: end - start)) }
      start = end
      held = 0
    }
    // Swift's characters, not NSString's: in some scripts one of them is two of the other.
    for character in string.substring(with: range) {
      if afterSpace && !character.isWhitespace || held == 3 { cut() }
      afterSpace = character.isWhitespace
      if isUnspaced(character) { held += 1 }
      end += character.utf16.count
    }
    cut()
    return pieces
  }

  /// `word` drawn in `ink`, and where its picture goes on the card. Drawn once; the card then only moves it.
  static func picture(of word: Word, ink: RGBA, scale: CGFloat) -> (image: CGImage, frame: CGRect)? {
    // Room for letters that lean or hang out of their box.
    let spare: CGFloat = 4
    let x = (word.at.x - spare).rounded(.down)
    let y = (word.at.y - word.ascent - spare).rounded(.down)
    let width = (word.at.x + word.width + spare).rounded(.up) - x
    let height = (word.at.y + word.descent + spare).rounded(.up) - y
    guard
      let context = CGContext(
        data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(ink.cgColor)
    context.textPosition = CGPoint(x: word.at.x - x, y: height - (word.at.y - y))
    CTLineDraw(word.line, context)
    return context.makeImage().map { ($0, CGRect(x: x, y: y, width: width, height: height)) }
  }
}
