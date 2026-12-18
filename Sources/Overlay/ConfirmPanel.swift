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

  public init(summary: String, button: String, frame: CGRect?) {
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

/// The row that waits for Return or Esc. It can take the keyboard without making Sosia the active app, so the
/// target app keeps its focus and selection, and it gives the keyboard back when answered.
final class ConfirmPanel: NSPanel {
  /// Return (true) or Esc, another key, or a click elsewhere (false). Called once.
  var onAnswer: ((Bool) -> Void)?
  private var answered = false
  private let shownAt = ContinuousClock.now
  /// Keys and clicks this soon after the row appears are ignored: a Return meant for the app, already on its way,
  /// mustn't approve a question the user hasn't read.
  static let armDelay: Duration = .milliseconds(400)

  /// Whether a key or click may answer: the row has been up long enough, and a key isn't a held key repeating.
  static func takes(isRepeat: Bool, shownFor: Duration) -> Bool {
    !isRepeat && shownFor >= armDelay
  }

  private func takes(_ event: NSEvent?, isRepeat: Bool = false) -> Bool {
    RealInput.isReal(event) && Self.takes(isRepeat: isRepeat, shownFor: .now - shownAt)
  }

  init(card: ConfirmCard) {
    super.init(
      contentRect: CGRect(origin: .zero, size: ConfirmPanel.size), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = false
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    sharingType = OverlayPanel.capturable ? .readOnly : .none
    let view = ConfirmView(card: card) { [weak self] yes in
      // A click counts only if it is the user's own, and the row has been up long enough to read.
      guard let self, self.takes(NSApp.currentEvent) else { return }
      self.answer(yes)
    }
    contentView = FirstMouseHostingView(rootView: view)
  }

  static let size = CGSize(width: 360, height: 76)

  override var canBecomeKey: Bool { true }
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

  private func answer(_ yes: Bool) {
    guard !answered else { return }
    answered = true
    onAnswer?(yes)
  }

  /// Puts the row beside the target if there is room, else under the island.
  static func frame(near target: CGRect?, screen: CGRect, visible: CGRect, fallback: CGPoint) -> CGRect {
    let gap: CGFloat = 10
    var origin = CGPoint(x: fallback.x - size.width / 2, y: fallback.y - gap - size.height)
    if let target, target.intersects(screen) {
      origin.x = target.midX - size.width / 2
      origin.y = target.minY - gap - size.height
      if origin.y < visible.minY { origin.y = target.maxY + gap }
    }
    origin.x = min(max(origin.x, visible.minX + gap), visible.maxX - size.width - gap)
    origin.y = min(max(origin.y, visible.minY + gap), visible.maxY - size.height - gap)
    return CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
  }
}

private struct ConfirmView: View {
  let card: ConfirmCard
  let answer: (Bool) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(card.summary)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .lineLimit(1)
        .truncationMode(.tail)
      HStack(spacing: 8) {
        Spacer()
        key("esc", "Cancel", fill: .white.opacity(0.16)) { answer(false) }
        key("↩", card.button, fill: Color(red: 1.0, green: 0.5, blue: 0.45)) { answer(true) }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.88)))
  }

  private func key(_ glyph: String, _ title: String, fill: Color, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Text(glyph).font(.system(size: 11, weight: .semibold)).opacity(0.7)
        Text(title).font(.system(size: 12, weight: .semibold))
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(Capsule().fill(fill))
      .foregroundStyle(.white)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(title) (\(glyph == "↩" ? "Return" : "Escape"))")
  }
}
