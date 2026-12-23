import AppKit
import QuartzCore

/// The light round the pill while Sosia works (plan 56): a note's light, in a view the island can hold.
final class PillLight: NSView {
  /// Room round the pill for the glow.
  static let spread = NoteLight.spread
  private let light = NoteLight(radius: Tokens.Pill.radius)
  private var theme: Theme?
  var isOn: Bool { light.isOn }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = false
    layer?.addSublayer(light.layer)
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window != nil { light.resume() }
  }

  override func layout() {
    super.layout()
    let pill = bounds.insetBy(dx: Self.spread, dy: Self.spread)
    guard pill.width > 0, pill.height > 0 else { return }
    without { light.frame(round: pill) }
  }

  func show(_ on: Bool, theme: Theme) {
    if theme != self.theme {
      self.theme = theme
      without { light.paint(theme, onLight: false) }
    }
    if on { light.start() } else { light.stop() }
  }
}
