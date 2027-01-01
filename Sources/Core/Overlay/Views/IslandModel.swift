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

  /// The words of a button under the text, for a question a click answers (plan 83).
  public var button: String?

  public init(_ source: Source, _ text: String, provisionalWords: Int = 0, button: String? = nil) {
    self.source = source
    self.text = text
    self.provisionalWords = provisionalWords
    self.button = button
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
  /// `step` is one for the owner to do (plan 26), and says so. Told, never read from its words: they may be the model's.
  var isOwnersStep = false
  /// The task's checklist: while working, the state line names its current item instead of the step (plan 17).
  var plan: TaskList?
  /// "Screen 2 only" while the owner has limited Sosia to one screen (plan 28).
  var fenceTag: String?
  /// "Reviewing · 3 noted" while a review is on (plan 106), in place of what Sosia does: it only listens then.
  var reviewLine: String?
  /// "Your list · 2 to go" while Sosia puts a review right itself (plan 110). Only in place of "Listening": what Sosia does
  /// comes first.
  var asideLine: String?
  var caption: Caption?
  /// With replies on screen (plan 56): the reply's note is being written, or it asks something and waits.
  var replying = false
  var asking = false
  /// The question waiting for Return, shown in the ask row.
  var ask: ConfirmCard?
  var muted = false
  /// Shown (awake) or tucked up under the notch.
  var shown = false
  var theme = Theme.day
  var display = DisplayOptions()
  /// Replies are shown, not spoken (plan 22): each goes in a note of its own (plan 56).
  var quiet = false
  /// Asleep while background tasks run on (plan 37): the pill says "Asleep" and has no Mute, and a click on the orb
  /// wakes Sosia.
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
  /// A click on the card's button.
  var onCardButton: () -> Void = {}

  /// What the island says: the plan's current item or the step while working, else the state's word, after the screen
  /// limit when it is set. While waiting, the question is in the ask row, so it says "Waiting for you".
  var label: String {
    if dozing { return Self.asleepLabel }
    if let reviewLine, ask == nil, !muted, !(asking && phase == .listening) { return reviewLine }
    guard !doing.isEmpty, let fenceTag else { return doing }
    return "\(fenceTag) · \(doing)"
  }

  /// What the reply's note is doing, and whether Sosia can hear, come before the state's word.
  private var doing: String {
    switch phase {
    // "Thinking" until the first tool names what Sosia is doing (plan 24).
    case .working: replying ? "Replying" : plan?.label ?? step ?? "Thinking"
    case .listening, .hearing:
      muted
        ? Self.mutedLabel
        : asking && phase == .listening
          ? OverlayPhase.yourAnswer : (phase == .listening ? asideLine : nil) ?? phase.word
    case .waiting: saysOwnersStep ? step ?? phase.word : phase.word
    case .idle, .speaking: phase.word
    }
  }

  /// The owner's step in a lesson (plan 26), not a question for Return: "Your turn", with what it is for (plan 118).
  private var saysOwnersStep: Bool { phase == .waiting && isOwnersStep && ask == nil }

  /// There is something for Stop to stop, so its button stands out.
  var isBusy: Bool { dozing || phase == .working || phase == .speaking || phase == .waiting || replying }

  /// The light runs round the pill: Sosia is at work, and isn't writing its reply, which then has the light.
  var pillIsLit: Bool { showsPill && phase == .working && !replying && !display.reduceMotion && reviewLine == nil }
  /// What the pill's sound wave does.
  var wave: SoundWave.Mode {
    let sounds =
      switch phase {
      case .listening, .hearing: !muted
      // Sosia's own voice, muted or not.
      case .speaking: true
      case .idle, .working, .waiting: false
      }
    return !sounds ? .flat : display.reduceMotion ? .still : .live
  }

  static let asleepLabel = "Asleep"
  static let mutedLabel = "Muted"

  /// While nothing waits for Return, the island is the orb alone, and under it a pill with the wave, the status, Mute
  /// and Stop (plans 24 and 56). Dozing, it has no wave and no Mute (plan 37).
  var showsPill: Bool { ask == nil }
  /// The pill's words: the label, cut to 24 characters. The owner's own step is cut already, and has more room.
  var status: String { saysOwnersStep ? label : IslandMetrics.cut(label, to: Tokens.Pill.statusLimit) }

  /// The island's own width and height, without the card.
  var width: CGFloat {
    showsPill
      ? max(IslandMetrics.pillWidth(status, awake: !dozing), Tokens.Island.orbColumn)
      : Tokens.Island.askWidth
  }
  var height: CGFloat {
    showsPill ? IslandMetrics.pillIslandHeight : IslandMetrics.askIslandHeight
  }

  /// The size of the card under the island, which holds a notice.
  var cardSize: CGSize? {
    caption.map { caption in
      var size = IslandMetrics.card(caption.text, question: caption.isQuestion)
      if let button = caption.button {
        size.height += Tokens.Card.buttonGap + Tokens.Card.buttonHeight
        size.width = max(size.width, IslandMetrics.cardButton(button) + 2 * Tokens.Card.padding.width)
      }
      return size
    }
  }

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

  /// Where the task icons and the open card go (plan 29): beside the pill, or the wider island.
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
    if let card = layout.card {
      // An agent's card has its × half over the corner (plan 87).
      let over = jobs.contains { $0.id == openJob && $0.work != nil } ? Tokens.Agents.closeOver : 0
      rects.append(onScreen(card).insetBy(dx: -over, dy: -over))
    }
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

  static func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
  }

  /// Room the card gives its "?" badge.
  static func badgeRoom(question: Bool) -> CGFloat { question ? Tokens.Card.badge + Tokens.Card.badgeGap : 0 }

  /// The island with a question waiting for Return: its row, and the question under it.
  static var askIslandHeight: CGFloat {
    let padding = Tokens.Island.padding.top + Tokens.Island.padding.bottom
    return (padding + Tokens.Island.rowHeight + Tokens.Island.askHeight).rounded(.up)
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

  /// The same, but whole words are kept. One word that is longer than `limit` is cut.
  nonisolated static func cutAtWord(_ text: String, to limit: Int) -> String {
    guard text.count > limit else { return text }
    let room = text.prefix(limit - 1)
    // The letter after may begin a new word, and then the last one is whole.
    let isWhole = text[room.endIndex].isWhitespace
    var kept = isWhole ? room : room.lastIndex(where: \.isWhitespace).map { room[..<$0] } ?? room
    while let last = kept.last, last.isWhitespace || ",;:.".contains(last) { kept.removeLast() }
    return kept + "…"
  }

  static let cardFont = NSFont.systemFont(ofSize: Tokens.Card.fontSize, weight: .medium)

  /// The card's text width: the words' own width up to the card's widest, less the padding and a question's badge.
  static func cardTextWidth(_ text: String, question: Bool) -> CGFloat {
    let room = Tokens.Card.maxWidth - 2 * Tokens.Card.padding.width - badgeRoom(question: question)
    let longest = text.split(separator: "\n").map { textWidth(String($0), cardFont) }.max() ?? 0
    return min(longest + 1, room).rounded(.up)
  }

  static let cardButtonFont = NSFont.systemFont(ofSize: 13, weight: .semibold)

  static func cardButton(_ words: String) -> CGFloat { textWidth(words, cardButtonFont) + 28 }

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
