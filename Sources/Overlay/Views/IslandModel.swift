import AppKit
import SwiftUI

/// Words on the island under the state: the user's (prefixed "You") or Sosia's. Holds what was said: never log it.
nonisolated public struct Caption: Sendable, Equatable {
  public enum Source: Sendable, Equatable {
    case you
    case sosia
  }

  public var source: Source
  public var text: String
  /// The last few words may still change (the user is mid-sentence): shown fainter.
  public var provisionalWords: Int

  public init(_ source: Source, _ text: String, provisionalWords: Int = 0) {
    self.source = source
    self.text = text
    self.provisionalWords = provisionalWords
  }

  /// Sosia's words that ask something (plan 22).
  public var isQuestion: Bool { source == .sosia && Self.looksLikeQuestion(text) }

  /// Whether the text ends with a question mark, past closing quotes and brackets: `Ready?"` asks, `"?" is` doesn't.
  public static func looksLikeQuestion(_ text: String) -> Bool {
    let closers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "»"]
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.reversed().first { !closers.contains($0) } == "?"
  }
}

/// The island's state, owned by `Overlay` and read by the SwiftUI view. It changes on events, and the timer once a
/// second; never per frame.
@Observable
final class IslandModel {
  var phase: OverlayPhase = .idle
  var step: String?
  /// The task's checklist: while working, the state line names its current item instead of the step (plan 17).
  var plan: TaskList?
  /// "Screen 2 only" while the owner has limited Sosia to one screen (plan 28).
  var fenceTag: String?
  var caption: Caption?
  /// With replies on screen (plan 56): the reply's note is being written, or it asks something and waits.
  var replying = false
  var asking = false
  /// The question waiting for Return, shown in the ask row.
  var ask: ConfirmCard?
  var muted = false
  /// Whole seconds since wake.
  var elapsed = 0
  /// Shown (awake) or tucked up under the notch.
  var shown = false
  var theme = Theme.day
  var display = DisplayOptions()
  /// Replies are shown, not spoken: the island is the orb over a small pill (plan 22), notices go in a card
  /// under it, and the reply in a note of its own (plan 56).
  var quiet = false
  /// Asleep while background tasks run on (plan 37): the island is small, says "Asleep" and has no Mute, and a click
  /// on the orb wakes Sosia.
  var dozing = false
  /// The width of the screen the island is on, so a task card stays on it.
  var screenWidth: CGFloat = .infinity

  /// The tasks beside the island (plan 29), the one whose card is open, and their apps' icons by bundle ID.
  var jobs: [JobCard] = []
  var openJob: Int?
  var jobIcons: [String: NSImage] = [:]

  var onStop: () -> Void = {}
  /// A click on a task's icon (toggles its card), on its card's close, or on one of its buttons.
  var onJobIcon: (Int) -> Void = { _ in }
  var onJobClose: () -> Void = {}
  var onJobAction: (Int, JobAction) -> Void = { _, _ in }
  var onMute: () -> Void = {}
  /// A click on the orb; it means something only while dozing.
  var onOrb: () -> Void = {}
  /// A click on the ask row's keys: true for the action, false for Cancel. The overlay checks it is the user's own.
  var onAnswer: (Bool) -> Void = { _ in }

  /// What the state line says: the plan's current item or the step while working, else the state's word, after the
  /// screen limit when it is set. While waiting, the question is in the ask row, so the line says
  /// "Waiting for you".
  var label: String {
    if dozing { return Self.asleepLabel }
    let doing = quiet ? quietLabel : phase == .working ? plan?.label ?? step ?? phase.word : phase.word
    guard !doing.isEmpty, let fenceTag else { return doing }
    return "\(fenceTag) · \(doing)"
  }

  /// The pill's words: what the reply's note is doing, and whether Sosia can hear, come before the state's word.
  private var quietLabel: String {
    switch phase {
    // "Thinking" until the first tool names what Sosia is doing (plan 24).
    case .working: replying ? "Replying" : plan?.label ?? step ?? "Thinking"
    case .listening, .hearing:
      muted ? Self.mutedLabel : asking && phase == .listening ? OverlayPhase.yourTurn : phase.word
    // The owner's step in a lesson (plan 26), not a question for Return.
    case .waiting: ask == nil && step == OverlayPhase.yourTurn ? OverlayPhase.yourTurn : phase.word
    case .idle, .speaking: phase.word
    }
  }

  /// There is something for Stop to stop, so its button stands out.
  var isBusy: Bool { dozing || phase == .working || phase == .waiting || replying }

  /// The light runs round the pill: Sosia is at work, and isn't writing its reply, which then has the light.
  var pillIsLit: Bool { showsPill && phase == .working && !replying && !display.reduceMotion }
  /// What the pill's sound wave does.
  var wave: SoundWave.Mode {
    guard phase == .listening || phase == .hearing, !muted else { return .flat }
    return display.reduceMotion ? .still : .live
  }

  static let asleepLabel = "Asleep"
  static let mutedLabel = "Muted"

  /// Quiet or dozing, the island takes its small form.
  var compact: Bool { quiet || dozing }

  /// The quiet island while nothing waits for Return: the orb alone, and under it a pill with the status, Mute and
  /// Stop (plan 24, mockup F2). Dozing, it has the same form without Mute (plan 37).
  var showsPill: Bool { compact && ask == nil }
  /// The pill's words: the label, cut to 24 characters.
  var status: String { IslandMetrics.cut(label, to: Tokens.Pill.statusLimit) }

  /// The words in the card under the island: only in the small form.
  var card: Caption? { compact ? caption : nil }
  /// The island is wide for its words or a question waiting for Return.
  var wide: Bool { captionRow || ask != nil }
  /// The caption shows in the island's row; quiet, it moves to the card.
  private var captionRow: Bool { caption != nil && !compact }

  /// The island's own width and height, without the card.
  var width: CGFloat {
    showsPill
      ? max(IslandMetrics.pillWidth(status, awake: !dozing), Tokens.Island.orbColumn)
      : IslandMetrics.width(label: label, wide: wide)
  }
  var height: CGFloat {
    showsPill ? IslandMetrics.pillIslandHeight : IslandMetrics.height(caption: captionRow, asking: ask != nil)
  }

  /// The card's size, when it shows.
  var cardSize: CGSize? { card.map { IslandMetrics.card($0.text, question: $0.isQuestion) } }

  /// The island and its card together: the card hangs under the island, both centred.
  private var baseSize: CGSize {
    guard let cardSize else { return CGSize(width: width, height: height) }
    return CGSize(
      width: max(width, cardSize.width), height: height + Tokens.Island.cardGap + cardSize.height)
  }

  /// The middle of the island's row, from its top: where the task icons line up.
  var rowMiddle: CGFloat {
    showsPill
      ? Tokens.Island.padding.top + Tokens.Island.orbCell + Tokens.Pill.gap + Tokens.Pill.height / 2
      : Tokens.Island.padding.top + Tokens.Island.rowHeight / 2
  }

  /// Where the task icons and the open card go (plan 29): beside the island, or beside the pill when speech is off.
  var jobLayout: JobLayout {
    JobLayout.make(
      jobs: jobs, open: openJob, small: showsPill, island: width, row: rowMiddle, clear: baseSize,
      screenHalf: screenWidth / 2)
  }

  /// The island, its card and the tasks beside it, as placed on the screen: the island stays in the middle, so
  /// the group grows the same on both sides.
  var groupSize: CGSize {
    let base = baseSize
    guard !jobs.isEmpty else { return base }
    let reach = jobLayout.reach
    return CGSize(width: max(base.width, 2 * reach.width), height: max(base.height, reach.height))
  }

  /// What can take a click inside the group's frame on screen (AppKit, origin bottom left): the island, the card
  /// under it, the task icons and the open task card. The space round them lets clicks through (plan 22's review).
  /// `withJobs` false leaves the task icons and card out, for Sosia's own pointer.
  func hitRects(in group: CGRect, withJobs: Bool = true) -> [CGRect] {
    var island = CGRect(x: group.midX - width / 2, y: group.maxY - height, width: width, height: height)
    // With the pill, the orb above it lets clicks through, but dozing it takes them: a click wakes Sosia (plan 37).
    if showsPill { island.size.height = Tokens.Pill.height }
    var rects = [island]
    if showsPill, dozing {
      let cell = Tokens.Island.orbCell
      rects.append(
        CGRect(x: group.midX - cell / 2, y: group.maxY - Tokens.Island.padding.top - cell, width: cell, height: cell))
    }
    if let cardSize {
      rects.append(
        CGRect(
          x: group.midX - cardSize.width / 2, y: island.minY - Tokens.Island.cardGap - cardSize.height,
          width: cardSize.width, height: cardSize.height))
    }
    guard withJobs, !jobs.isEmpty else { return rects }
    let layout = jobLayout
    // From the group's top middle, y down, to AppKit.
    func onScreen(_ rect: CGRect) -> CGRect {
      CGRect(x: group.midX + rect.minX, y: group.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
    for spot in layout.spots {
      let outer = layout.outer
      rects.append(
        onScreen(CGRect(x: spot.centre.x - outer / 2, y: spot.centre.y - outer / 2, width: outer, height: outer)))
    }
    if let card = layout.card { rects.append(onScreen(card)) }
    return rects
  }
}

/// The accessibility display settings the overlay follows (docs/research/edge-look.md §7).
struct DisplayOptions: Equatable {
  var reduceMotion = false
  var increaseContrast = false
  var reduceTransparency = false

  static var current: DisplayOptions {
    let workspace = NSWorkspace.shared
    return DisplayOptions(
      reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
      increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
      reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency)
  }
}

/// The island's sizes, from its contents (edge-look.md §1.3). Pure but for font metrics.
enum IslandMetrics {
  static let stateFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
  static let timerFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

  static func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
  }

  /// Stop: a round icon button, the size of Mute.
  static var stopWidth: CGFloat { Tokens.Island.buttonSize }

  /// Everything on the row but the state label: padding, the orb's column, gaps, the timer and the buttons.
  private static var rowPadding: CGFloat { Tokens.Island.padding.left + Tokens.Island.padding.right }
  /// Mute and Stop with the gap between them.
  private static var buttonsWidth: CGFloat { Tokens.Island.buttonSize + Tokens.Island.buttonGap + stopWidth }
  /// Room the card gives its "?" badge.
  static func badgeRoom(question: Bool) -> CGFloat { question ? Tokens.Card.badge + Tokens.Card.badgeGap : 0 }

  static var rowChrome: CGFloat {
    rowPadding + Tokens.Island.orbColumn + 2 * Tokens.Island.gap + 8 + textWidth("0:00", timerFont) + buttonsWidth
  }

  /// 268 narrow, growing to fit a long step label, up to 500; 500 with words or a question (the mockup clips long
  /// labels at 268; plan 07 lets them grow).
  static func width(label: String, wide: Bool) -> CGFloat {
    if wide { return Tokens.Island.wideWidth }
    let needed = rowChrome + textWidth(label, stateFont)
    return min(max(Tokens.Island.narrowWidth, needed.rounded(.up)), Tokens.Island.wideWidth)
  }

  static func height(caption: Bool, asking: Bool) -> CGFloat {
    let padding = Tokens.Island.padding.top + Tokens.Island.padding.bottom
    // With words, the state line shrinks to 11.5 pt above at most two lines of 13.5 pt.
    let row =
      caption ? max(Tokens.Island.rowHeight, 15 + 1 + 2 * Tokens.Island.captionLineHeight) : Tokens.Island.rowHeight
    return (padding + row + (asking ? Tokens.Island.askHeight : 0)).rounded(.up)
  }

  static let pillFont = NSFont.systemFont(ofSize: Tokens.Pill.fontSize, weight: .semibold)

  /// The pill's width: its padding, the wave, the status, and Mute and Stop. Dozing, the status and Stop alone
  /// (plan 37).
  static func pillWidth(_ status: String, awake: Bool = true) -> CGFloat {
    let pill = Tokens.Pill.self
    let each = pill.spacing + pill.buttonSize
    let wave = awake ? Tokens.Wave.width + Tokens.Wave.after : 0
    return pill.leading + wave + textWidth(status, pillFont) + (awake ? 2 : 1) * each + pill.trailing
  }

  /// The orb's cell, the gap and the pill, under the island's top padding so the orb doesn't jump.
  static var pillIslandHeight: CGFloat {
    Tokens.Island.padding.top + Tokens.Island.orbCell + Tokens.Pill.gap + Tokens.Pill.height
  }

  /// At most `limit` characters: longer text loses its end to "…".
  static func cut(_ text: String, to limit: Int) -> String {
    guard text.count > limit else { return text }
    return text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
  }

  static let cardFont = NSFont.systemFont(ofSize: Tokens.Card.fontSize, weight: .medium)

  /// The card's text width: the words' own width up to the card's widest, less the padding and a question's badge.
  static func cardTextWidth(_ text: String, question: Bool) -> CGFloat {
    let room = Tokens.Card.maxWidth - 2 * Tokens.Card.padding.width - badgeRoom(question: question)
    let longest = text.split(separator: "\n").map { textWidth(String($0), cardFont) }.max() ?? 0
    return min(longest + 1, room).rounded(.up)
  }

  /// The card's size: its text wrapped at `cardTextWidth`, at most `Tokens.Card.maxLines` lines, plus padding.
  static func card(_ text: String, question: Bool) -> CGSize {
    let width = cardTextWidth(text, question: question)
    let style = NSMutableParagraphStyle()
    style.lineSpacing = Tokens.Card.lineSpacing
    let bounds = (text as NSString).boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: cardFont, .paragraphStyle: style])
    let line = (cardFont.ascender - cardFont.descender + cardFont.leading).rounded(.up)
    let most = CGFloat(Tokens.Card.maxLines) * (line + Tokens.Card.lineSpacing)
    let textHeight = max(min(bounds.height.rounded(.up), most), question ? Tokens.Card.badge : 0)
    return CGSize(
      width: width + 2 * Tokens.Card.padding.width + badgeRoom(question: question),
      height: textHeight + 2 * Tokens.Card.padding.height)
  }

  static func corner(wide: Bool) -> CGFloat { wide ? Tokens.Island.wideRadius : Tokens.Island.narrowRadius }

  /// A label too long for the widest island loses whole words from its end, then gains an ellipsis.
  static func fit(_ label: String, in width: CGFloat) -> String {
    let room = width - rowChrome
    guard textWidth(label, stateFont) > room else { return label }
    var words = label.split(separator: " ").map(String.init)
    while words.count > 1 {
      words.removeLast()
      let shorter = words.joined(separator: " ") + "…"
      if textWidth(shorter, stateFont) <= room { return shorter }
    }
    return label
  }

  /// "m:ss".
  static func timer(_ seconds: Int) -> String {
    let seconds = max(0, seconds)
    return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
  }

  /// The caption's runs: "You" (for the user), the settled words, and the provisional tail.
  static func runs(_ caption: Caption) -> (prefix: String?, settled: String, provisional: String) {
    let words = caption.text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    let tail = min(max(caption.provisionalWords, 0), words.count)
    return (
      caption.source == .you ? "You" : nil,
      words.dropLast(tail).joined(separator: " "),
      words.suffix(tail).joined(separator: " ")
    )
  }
}
