import AppKit
import Safety
import SwiftUI

/// What the confirm row shows (docs/research/eyes-hands-safety.md §7.3).
public struct ConfirmCard: Equatable, Sendable {
  public var summary: String
  /// The key's action, such as "Send".
  public var button: String
  /// The target's frame (Quartz), to place the row beside it and draw a box round it.
  public var frame: CGRect?
  /// Only a click answers: the owner is typing in another app, and keeps the keyboard (plan 81).
  public var isByClick: Bool

  public init(summary: String, button: String, frame: CGRect?, isByClick: Bool = false) {
    self.isByClick = isByClick
    self.summary = summary
    self.button = button
    self.frame = frame
  }
}

/// Which events may answer a confirm: real hardware only, so Sosia can never approve itself (SPEC §11). Pure.
public enum RealInput {
  public static func isReal(stateID: Int64, userData: Int64) -> Bool {
    stateID == Int64(CGEventSourceStateID.hidSystemState.rawValue) && userData != SyntheticMarker.value
  }

  @MainActor
  static func isReal(_ event: NSEvent?) -> Bool {
    guard let cgEvent = event?.cgEvent else { return false }
    return isReal(
      stateID: cgEvent.getIntegerValueField(.eventSourceStateID),
      userData: cgEvent.getIntegerValueField(.eventSourceUserData))
  }
}

/// The tag beside the target that waits for Return or Esc (docs/research/edge-look.md §6.5). It can take the
/// keyboard without making Sosia the active app, so the target app keeps its focus and selection, and it gives the
/// keyboard back when answered.
final class ConfirmPanel: NSPanel {
  /// Return (true) or Esc, another key, or a click elsewhere (false). Called once.
  var onAnswer: ((Bool) -> Void)?
  private var answered = false
  private var shownAt = ContinuousClock.now
  /// Whether it takes the keyboard. One that comes up while the owner types to Sosia doesn't yet (plan 69), and the debug
  /// story's never does.
  private var takesKeys: Bool
  private let isByClick: Bool
  /// Keys and clicks this soon after the row appears are ignored: a Return meant for the app, already on its way,
  /// mustn't approve a question the user hasn't read.
  static let armDelay: Duration = .milliseconds(400)

  /// Whether a key or click may answer: the row has been up long enough, and a key isn't a held key repeating.
  static func takes(isRepeat: Bool, shownFor: Duration) -> Bool {
    !isRepeat && shownFor >= armDelay
  }

  /// Takes the keyboard now. Its wait begins again, so a key already on its way answers nothing.
  func takeKeys() {
    guard !takesKeys, !isByClick else { return }
    takesKeys = true
    shownAt = .now
    makeKey()
  }

  private func takes(_ event: NSEvent?, isRepeat: Bool = false) -> Bool {
    RealInput.isReal(event) && Self.takes(isRepeat: isRepeat, shownFor: .now - shownAt)
  }

  init(card: ConfirmCard, theme: Theme, takesKeys: Bool = true) {
    self.takesKeys = takesKeys && !card.isByClick
    isByClick = card.isByClick
    let size = Self.size(for: card)
    super.init(
      contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = false
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = OverlayPanel.capturable ? .readOnly : .none
    let view = ConfirmTag(card: card, theme: theme) { [weak self] yes in self?.clicked(yes) }
    contentView = FirstMouseHostingView(rootView: view)
  }

  /// A click on one of the keys, here or in the island's ask row. It counts only if it is the user's own, and the
  /// row has been up long enough to read.
  func clicked(_ yes: Bool) {
    // The event must be this click: a fresh mouse press or release in the tag or the island. Without one (an
    // accessibility press, say) the app's last event could be any old real input, so Return is the way to answer.
    guard let event = NSApp.currentEvent, event.window === self || event.window is OverlayPanel,
      Self.isClick(event.type, age: ProcessInfo.processInfo.systemUptime - event.timestamp),
      takes(event)
    else { return }
    answer(yes)
  }

  /// Whether an event of `type`, `age` seconds old, can be the click that answers.
  static func isClick(_ type: NSEvent.EventType, age: TimeInterval) -> Bool {
    (type == .leftMouseUp || type == .leftMouseDown) && age >= 0 && age < 0.5
  }

  override var canBecomeKey: Bool { takesKeys }
  override var canBecomeMain: Bool { false }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown {
      guard takes(event, isRepeat: event.isARepeat) else { return }
      switch event.keyCode {
      case KeyCodes.returnKey, KeyCodes.keypadEnter: answer(true)
      default: answer(false)  // Esc, and any other key: hand back to the user
      }
      return
    }
    super.sendEvent(event)
  }

  override func resignKey() {
    super.resignKey()
    // A click somewhere else: the user has moved on.
    answer(false)
  }

  /// The owner moved on: a no.
  func dismiss() {
    // This one never had the keyboard, so typing elsewhere says nothing about it.
    guard !isByClick else { return }
    answer(false)
  }

  private func answer(_ yes: Bool) {
    guard !answered else { return }
    answered = true
    onAnswer?(yes)
  }

  /// The tag's room for its question, and its size, as `ConfirmTag` lays it out: 11 pt leading, the question (up to
  /// 240 pt), an 8 pt gap, a key, an 8 pt gap, a key, 8 pt trailing, and 2 pt so rounding never truncates.
  static let questionWidth: CGFloat = 240
  static let height: CGFloat = 40

  static func size(for card: ConfirmCard) -> CGSize {
    let question = questionSize(card.summary)
    let keys = keyWidth(KeyCap.Key.returnKey.glyph, card.button) + keyWidth(KeyCap.Key.escape.glyph, "Cancel")
    return CGSize(
      width: (11 + question.width + 8 + keys + 8 + 8 + 2).rounded(.up),
      height: max(height, (question.height + 20).rounded(.up)))
  }

  /// A long question is shown whole, on as many lines as it takes: Return approves all of it.
  static func questionSize(_ summary: String) -> CGSize {
    let line = IslandMetrics.textWidth(summary, questionFont)
    guard line > questionWidth || summary.contains("\n") else { return CGSize(width: line, height: 16) }
    let width =
      line > questionWidth
      ? max(questionWidth, min(line / 2 + 30, longQuestionWidth)) : max(line, 120)
    let box = (summary as NSString).boundingRect(
      with: CGSize(width: width - 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
      attributes: [.font: questionFont])
    return CGSize(width: width, height: box.height)
  }
  static let longQuestionWidth: CGFloat = 320

  static let questionFont = NSFont.systemFont(ofSize: 13, weight: .medium)

  private static func keyWidth(_ glyph: String, _ title: String) -> CGFloat {
    18 + IslandMetrics.textWidth(glyph, NSFont.systemFont(ofSize: 12, weight: .medium)) + 6
      + IslandMetrics.textWidth(title, NSFont.systemFont(ofSize: 12, weight: .semibold))
  }

  /// Beside the target: 12 pt right of its ring (15 pt from the target), centred on it; else to its left; else under it; always inside the
  /// visible frame. With no target, under the island. AppKit coordinates.
  static func frame(near target: CGRect?, size: CGSize, screen: CGRect, visible: CGRect, fallback: CGPoint) -> CGRect {
    let gap: CGFloat = 12
    // The ring's outer edge is 3 pt outside the target.
    let ring = MarkGeometry.outset
    var origin = CGPoint(x: fallback.x - size.width / 2, y: fallback.y - gap - size.height)
    if let target, target.intersects(screen) {
      let around = target.insetBy(dx: -ring, dy: -ring)
      origin.y = around.midY - size.height / 2
      if around.maxX + gap + size.width <= visible.maxX {
        origin.x = around.maxX + gap
      } else if around.minX - gap - size.width >= visible.minX {
        origin.x = around.minX - gap - size.width
      } else {
        origin.x = around.midX - size.width / 2
        origin.y = around.minY - gap - size.height
        if origin.y < visible.minY { origin.y = around.maxY + gap }
      }
    }
    let margin: CGFloat = 8
    origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - size.width - margin)
    origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - size.height - margin)
    return CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
  }
}

/// The confirm tag: a small glass pill with the question and the two keys, in the Edge look.
struct ConfirmTag: View {
  let card: ConfirmCard
  let theme: Theme
  let answer: (Bool) -> Void

  var body: some View {
    HStack(spacing: 8) {
      Text(card.summary)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(theme.ink.color)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: ConfirmPanel.questionSize(card.summary).width + 1, alignment: .leading)
      KeyCap(key: .returnKey, title: card.button, theme: theme, isByClick: card.isByClick) { answer(true) }
      KeyCap(key: .escape, title: "Cancel", theme: theme, isByClick: card.isByClick) { answer(false) }
    }
    .padding(.leading, 11)
    .padding(.trailing, 8)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      RoundedRectangle(cornerRadius: 13, style: .continuous)
        .fill(theme.window.opacity(0.94).color)
        .overlay(
          RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.glassLine.color, lineWidth: 0.5))
    )
    .environment(\.colorScheme, theme.isNight ? .dark : .light)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Waiting for you: \(card.summary)")
  }
}
