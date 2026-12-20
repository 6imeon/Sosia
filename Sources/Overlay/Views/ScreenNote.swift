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

  /// The most characters in a note: longer text is cut.
  static let limit = 600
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

  public init(
    _ text: String, anchor: CGRect? = nil, display: CGRect? = nil, busy: BusyMap? = nil, sticky: Bool = true,
    tag: MarkTag, size: Writing.Size = .medium, line: Bool = false
  ) {
    self.text = String(text.prefix(ScreenNote.limit))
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

  public init(frame: CGRect, besideAnchor: Bool) {
    self.frame = frame
    self.besideAnchor = besideAnchor
  }
}

/// A note on screen, as the model is told about it each turn.
nonisolated public struct ShownNote: Sendable, Equatable {
  public let id: Int
  public let name: String?
  public let text: String
  /// Where it is, Quartz points (y down): Sosia can't see its own notes in a screenshot, so it is told.
  public let frame: CGRect

  public init(id: Int, name: String?, text: String, frame: CGRect) {
    self.id = id
    self.name = name
    self.text = text
    self.frame = frame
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

  static func font(_ size: Writing.Size) -> NSFont { .systemFont(ofSize: fontSize(size), weight: .medium) }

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
  static func widest(_ size: Writing.Size) -> CGFloat {
    (Look.maxTextWidth * fontSize(size) / Look.fontSize).rounded(.up)
  }

  /// The text's width: its longest line, up to the widest a note's text goes.
  static func textWidth(_ text: String, _ size: Writing.Size = .medium) -> CGFloat {
    let font = font(size)
    let longest =
      shown(text).split(separator: "\n").map {
        (String($0) as NSString).size(withAttributes: [.font: font]).width
      }.max() ?? 0
    return min((longest + 1).rounded(.up), widest(size))
  }

  static var paragraph: NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = Look.lineSpacing
    return style
  }

  /// A note's box.
  static func size(of note: ScreenNote) -> CGSize { size(of: note.text, note.size) }

  /// The box's size: the wrapped text and its padding.
  static func size(of text: String, _ size: Writing.Size = .medium) -> CGSize {
    let width = textWidth(text, size)
    let bounds = (shown(text) as NSString).boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: font(size), .paragraphStyle: paragraph])
    return CGSize(
      width: width + 2 * Look.padding.width, height: bounds.height.rounded(.up) + 2 * Look.padding.height)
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
