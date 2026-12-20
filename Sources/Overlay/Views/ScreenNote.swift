import AppKit

/// Whether a note is light (for dark areas of the screen) or dark (for bright ones) (plan 24).
nonisolated public enum NoteTone: Sendable, Equatable {
  case light, dark
}

/// A note on the screen: the model's words in a solid box the owner can close (docs/research/screen-notes.md).
nonisolated struct ScreenNote: Equatable {
  var text: String
  /// From the screen under it; nil when Sosia couldn't see the screen, so the note follows the theme.
  var tone: NoteTone?
  /// What the note is about, Quartz points, if anything: a rewrite places it again beside this.
  var anchor: CGRect? = nil
  /// Its text's size (plan 25).
  var size: Writing.Size = .medium
  /// A callout: it stands a little away from its anchor, with a line to it (plan 25).
  var line = false
  /// The card's colour and the words' colour the owner asked for; nil picks from the screen (plan 27).
  var fill: Ink? = nil
  var ink: Ink? = nil
  /// The words' font and size the owner asked for (plan 27).
  var style = MarkTextStyle()

  /// The most characters in a note: longer text is cut.
  static let limit = 600

  /// The size its words are drawn at when the owner's would not fit on the screen (plan 27).
  var shrunk: CGFloat? = nil

  /// Its words' size asked for: the owner's points, or the size word's.
  var asked: CGFloat { style.points ?? NoteMetrics.fontSize(size) }
  /// The size drawn.
  var points: CGFloat { shrunk ?? asked }
}

/// What the tools ask for: a note, where it is about, and what the screen looks like. Quartz points (y down).
nonisolated public struct NoteRequest: Sendable {
  /// The most characters in a note.
  public static let limit = ScreenNote.limit

  public var text: String
  /// What the note is about, if anything: it goes beside this and never covers it.
  public var anchor: CGRect?
  /// The display to put it on when there is no anchor; the active screen when nil.
  public var display: CGRect?
  /// Where the screen is busy, from the latest screenshot; nil when Sosia can't see the screen.
  public var busy: BusyMap?
  public var sticky: Bool
  public var tag: MarkTag
  /// Its text's size (plan 25).
  public var size: Writing.Size
  /// With an anchor: a callout, a little away from it, with a line to it (plan 25).
  public var line: Bool
  /// The card's and the words' colours, nil for the screen's choice, and the words' style (plan 27).
  public var fill: Ink?
  public var ink: Ink?
  public var style: MarkTextStyle

  public init(
    _ text: String, anchor: CGRect? = nil, display: CGRect? = nil, busy: BusyMap? = nil, sticky: Bool = true,
    tag: MarkTag, size: Writing.Size = .medium, line: Bool = false, fill: Ink? = nil, ink: Ink? = nil,
    style: MarkTextStyle = MarkTextStyle()
  ) {
    self.text = String(text.prefix(ScreenNote.limit))
    self.fill = fill
    self.ink = ink
    self.style = style
    self.size = size
    self.line = line && anchor != nil
    self.anchor = anchor
    self.display = display
    self.busy = busy
    self.sticky = sticky
    self.tag = tag
  }
}

/// Where a note went: its frame (Quartz) and whether it is beside its anchor.
nonisolated public struct NotePlaced: Sendable, Equatable {
  public var frame: CGRect
  public var besideAnchor: Bool
  /// The size its words were made, in points, when the size asked for didn't fit on the screen (plan 27).
  public var shrunkTo: CGFloat?
  /// Its words' contrast on its card, WCAG 2: 1 to 21.
  public var contrast: Double

  /// The contrast, as "2.1:1", when its words are hard to read on its card; nil when they read well.
  public var hardToRead: String? { contrast < NoteLook.lowContrast ? NoteLook.ratio(contrast) : nil }

  /// What the model should hear about how it came out: made smaller, hard to read.
  public var notes: [String] {
    [shrunkTo.map(Self.shrunkWords), hardToRead.map(Self.hardToReadWords)].compactMap { $0 }
  }

  /// The words for a note or writing made smaller to fit its screen. The one place they are written.
  public static func shrunkWords(_ points: CGFloat) -> String {
    "made smaller to fit the screen (\(Int(points.rounded())) pt)"
  }

  /// The words for a note whose words are hard to read on its card, with the contrast as "2.1:1".
  public static func hardToReadWords(_ ratio: String) -> String {
    "its words are hard to read on its card (contrast \(ratio))"
  }

  public init(frame: CGRect, besideAnchor: Bool, shrunkTo: CGFloat? = nil, contrast: Double = 21) {
    self.frame = frame
    self.besideAnchor = besideAnchor
    self.shrunkTo = shrunkTo
    self.contrast = contrast
  }
}

/// A note on screen, as the model is told about it each turn.
nonisolated public struct ShownNote: Sendable, Equatable {
  public let id: Int
  public let name: String?
  public let text: String
  /// Where it is, Quartz points (y down): Sosia can't see its own notes in a screenshot, so it is told.
  public let frame: CGRect
  /// Its own colours and font, when the owner chose them (plan 27).
  public let style: String?

  public init(id: Int, name: String?, text: String, frame: CGRect, style: String? = nil) {
    self.id = id
    self.name = name
    self.text = text
    self.frame = frame
    self.style = style
  }
}

/// What a note is drawn in: its card, its words and whether it counts as light or dark (plan 27).
nonisolated struct NoteLook: Equatable {
  var fill: RGBA
  var ink: RGBA
  var tone: NoteTone
}

nonisolated extension ScreenNote {
  /// Blue on a note: the system's, as a note has no theme of its own.
  static let blue = RGBA(0x0A84FF)

  /// Light or dark from the screen (`auto`) unless the owner chose a card colour; then the words in theirs, or in
  /// whichever of Sosia's near-black and near-white reads better on the card (docs/research/note-styles.md §3.2).
  func look(auto: NoteTone) -> NoteLook {
    typealias Look = Tokens.ScreenNote
    let base = auto == .light ? Look.lightFill : Look.darkFill
    let chosen = fill.map { $0.fixed ?? Self.blue }
    // A see-through card is drawn over the note's own shade, so the words stay on a known colour.
    let card = chosen.map { $0.over(base) } ?? base
    let tone: NoteTone = chosen == nil ? auto : (card.luminance > 0.5 ? .light : .dark)
    let words =
      ink.map { $0.fixed ?? Self.blue }
      ?? (chosen == nil
        ? (auto == .light ? Look.lightInk : Look.darkInk)
        : NoteLook.readable(on: card))
    // See-through words are drawn as they look on the card, so their contrast is the one the owner sees.
    return NoteLook(fill: card, ink: words.alpha < 1 ? words.over(card) : words, tone: tone)
  }
}

nonisolated extension NoteLook {
  /// Sosia's near-black or near-white, whichever has the higher contrast on `card`.
  static func readable(on card: RGBA) -> RGBA {
    let (darkWords, lightWords) = (Tokens.ScreenNote.lightInk, Tokens.ScreenNote.darkInk)
    return card.contrast(with: darkWords) >= card.contrast(with: lightWords) ? darkWords : lightWords
  }

  /// The words' contrast on the card, WCAG 2.
  var contrast: Double { ink.contrast(with: fill) }

  /// Under this, words are hard to read: WCAG's least for large text.
  static let lowContrast = 3.0

  /// "2.1:1".
  static func ratio(_ contrast: Double) -> String {
    String(format: "%.1f:1", contrast)
  }
}

/// A note's words and sizes. Pure but for font metrics.
nonisolated enum NoteMetrics {
  private typealias Look = Tokens.ScreenNote

  /// 14, 17 or 22 pt.
  static func fontSize(_ size: Writing.Size) -> CGFloat {
    switch size {
    case .small: Look.smallFontSize
    case .medium: Look.fontSize
    case .large: Look.largeFontSize
    }
  }

  /// The note's font: system medium by default, or the owner's choice (plan 27).
  static func font(of note: ScreenNote) -> NSFont { FontChoice.font(note.style, size: note.points, weight: .medium) }

  /// The words as shown: trimmed, with "- " and "* " at the start of a line turned into bullets.
  static func shown(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map { line in
        let trimmed = line.drop { $0 == " " }
        for marker in ["- ", "* "] where trimmed.hasPrefix(marker) {
          return "• " + trimmed.dropFirst(marker.count)
        }
        return String(line)
      }
      .joined(separator: "\n")
  }

  /// The widest a note's text goes at a size: 332 pt at 17 pt, in proportion for the others.
  static func widest(_ size: Writing.Size) -> CGFloat { widest(points: fontSize(size)) }

  /// The widest at any size, but never past `limit` (plan 27): the screen's room for text.
  static func widest(points: CGFloat, within limit: CGFloat = .infinity) -> CGFloat {
    min((Look.maxTextWidth * points / Look.fontSize).rounded(.up), max(limit, points))
  }

  /// The text's width: its longest line, up to the widest a note's text goes.
  static func textWidth(_ note: ScreenNote, within limit: CGFloat = .infinity) -> CGFloat {
    let font = font(of: note)
    let longest =
      shown(note.text).split(separator: "\n").map {
        (String($0) as NSString).size(withAttributes: [.font: font]).width
      }.max() ?? 0
    return min((longest + 1).rounded(.up), widest(points: note.points, within: limit))
  }

  /// Room for a note's text on a screen with `visible` room: a margin clear each side, less the padding.
  static func textRoom(_ visible: CGSize) -> CGFloat {
    visible.width - 2 * Look.screenMargin - 2 * Look.padding.width
  }

  /// The note at the largest size up to the owner's that fits `visible`, stepping down by a tenth, to 6 pt at
  /// least (docs/research/note-styles.md §5). It starts again from the owner's size each time, so a note whose
  /// words get shorter grows back; the owner's size stays in `style`, the size drawn in `shrunk`.
  static func fitted(_ note: ScreenNote, in visible: CGSize) -> ScreenNote {
    var note = note
    note.shrunk = nil
    let room = textRoom(visible)
    let height = visible.height - 2 * Look.screenMargin
    guard room > 0, height > 0 else { return note }
    // No line of words can be taller than the screen: start there, not at a size far past it.
    var points = min(note.asked, height)
    note.shrunk = points < note.asked ? points : nil
    while size(of: note, within: room).height > height, points > FontChoice.smallest {
      points = max(FontChoice.smallest, (points * 0.9).rounded(.down))
      note.shrunk = points
    }
    return note
  }

  static var paragraph: NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = Look.lineSpacing
    return style
  }

  /// A note's box, its text wrapped within `room`.
  static func size(of note: ScreenNote, within room: CGFloat = .infinity) -> CGSize {
    let width = textWidth(note, within: room)
    let bounds = (shown(note.text) as NSString).boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: font(of: note), .paragraphStyle: paragraph])
    return CGSize(
      width: width + 2 * Look.padding.width, height: bounds.height.rounded(.up) + 2 * Look.padding.height)
  }

  /// The box's size: the wrapped text and its padding.
  static func size(of text: String, _ size: Writing.Size = .medium) -> CGSize {
    self.size(of: ScreenNote(text: text, size: size))
  }

  /// The close button round the box's top-right corner (AppKit: y up).
  static func closeRect(of box: CGRect) -> CGRect {
    let centre = CGPoint(x: box.maxX - Look.closeInset, y: box.maxY - Look.closeInset)
    return CGRect(
      x: centre.x - Look.closeSize / 2, y: centre.y - Look.closeSize / 2, width: Look.closeSize, height: Look.closeSize)
  }

  /// What takes a click: the box and its close button.
  static func hitRects(of box: CGRect) -> [CGRect] { [box, closeRect(of: box)] }

  /// How long a note that isn't sticky stays: 15 s and 0.3 s a word, at most 60 s.
  static func life(of text: String) -> Duration {
    let words = text.split(whereSeparator: \.isWhitespace).count
    return .milliseconds(min(60_000, 15_000 + 300 * words))
  }
}
