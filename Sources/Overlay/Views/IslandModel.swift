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
}

/// The island's state, owned by `Overlay` and read by the SwiftUI view. It changes on events, and the timer once a
/// second; never per frame.
@Observable
final class IslandModel {
  var phase: OverlayPhase = .idle
  var step: String?
  /// The task's checklist: while working, the state line names its current item instead of the step (plan 17).
  var plan: TaskList?
  /// The pace's name when it isn't the usual one, such as "Quick" (plan 18).
  var paceTag: String?
  var caption: Caption?
  /// The question waiting for Return, shown in the ask row.
  var ask: ConfirmCard?
  var muted = false
  /// Whole seconds since wake.
  var elapsed = 0
  /// Shown (awake) or tucked up under the notch.
  var shown = false
  var theme = Theme.day
  var display = DisplayOptions()

  var onStop: () -> Void = {}
  var onMute: () -> Void = {}
  /// A click on the ask row's keys: true for the action, false for Cancel. The overlay checks it is the user's own.
  var onAnswer: (Bool) -> Void = { _ in }

  /// What the state line says: the plan's current item or the step while working, after the pace if it isn't the
  /// usual one; else the state's word. While waiting, the question is in the ask row, so the line says "Waiting for
  /// you".
  /// What Sosia is doing, after the pace when it isn't Steady.
  var label: String {
    let doing = phase == .working ? plan?.label ?? step ?? phase.word : phase.word
    guard !doing.isEmpty, let paceTag else { return doing }
    return "\(paceTag) · \(doing)"
  }

  var width: CGFloat { IslandMetrics.width(label: label, wide: caption != nil || ask != nil) }
  var height: CGFloat { IslandMetrics.height(caption: caption != nil, asking: ask != nil) }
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
  static var rowChrome: CGFloat {
    let padding = Tokens.Island.padding.left + Tokens.Island.padding.right
    let buttons = Tokens.Island.buttonSize + Tokens.Island.buttonGap + stopWidth
    return padding + 40 + 2 * Tokens.Island.gap + 8 + textWidth("0:00", timerFont) + buttons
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
