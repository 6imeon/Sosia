import AppKit

/// A borderless panel that never takes focus, floats above full-screen apps on every Space, and is kept out of
/// screen capture unless the owner shows Sosia in recordings (plan 101). Settings from docs/research/app-shell.md §5.1.
final class OverlayPanel: StagePanel {
  /// Debug builds only: `SOSIA_OVERLAY_CAPTURABLE=1` lets screen capture see the overlay, for visual checks.
  /// Release builds ignore it, so no launch environment can show what the owner hasn't.
  static var capturable: Bool {
    #if DEBUG
      ProcessInfo.processInfo.environment["SOSIA_OVERLAY_CAPTURABLE"] == "1"
    #else
      false
    #endif
  }

  /// The owner's switch: other apps' recordings, screenshots and screen sharing show Sosia (plan 101). Sosia's own
  /// eyes never do, whichever it is: `CaptureFilter` leaves its whole app out.
  private static var isRecorded = false

  /// What every window of the overlay is made with.
  static var sharing: NSWindow.SharingType { isRecorded || capturable ? .readOnly : .none }

  /// Counts at once, for the windows there are and the ones made later.
  static func setRecorded(_ on: Bool) {
    isRecorded = on
    for window in NSApplication.shared.windows
    where window is OverlayPanel || window is TypePanel || window is ConfirmPanel || window is ReviewPanel {
      window.sharingType = sharing
    }
  }

  /// How much what it holds is enlarged (plan 115). It is drawn that much finer first: enlarged afterwards, words blur.
  var zoom: CGFloat = 1 {
    didSet {
      guard zoom != oldValue else { return }
      func tell(_ view: NSView) {
        view.viewDidChangeBackingProperties()
        view.subviews.forEach(tell)
      }
      contentView.map(tell)
    }
  }

  override var backingScaleFactor: CGFloat { super.backingScaleFactor * zoom }

  init(frame: NSRect, interactive: Bool) {
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = true
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    // Eyes leaves Sosia out by app in every capture filter (plan 06), so its own pictures don't rest on this.
    sharingType = Self.sharing
    ignoresMouseEvents = !interactive
    alphaValue = 0
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
