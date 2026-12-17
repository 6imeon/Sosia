import AppKit

/// A borderless panel that never takes focus, floats above full-screen apps on every Space, and is kept out of
/// screen capture. Settings from docs/research/app-shell.md §5.1.
final class OverlayPanel: NSPanel {
  /// Debug builds only: `SOSIA_OVERLAY_CAPTURABLE=1` lets screen capture see the overlay, for visual checks.
  /// Release builds ignore it, so no launch environment can break SPEC §11's "never visible to capture".
  static var capturable: Bool {
    #if DEBUG
      ProcessInfo.processInfo.environment["SOSIA_OVERLAY_CAPTURABLE"] == "1"
    #else
      false
    #endif
  }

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
    // Also excluded by app in every Eyes capture filter (plan 06); this alone is not trusted.
    sharingType = Self.capturable ? .readOnly : .none
    ignoresMouseEvents = !interactive
    alphaValue = 0
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
