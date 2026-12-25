import AppKit
import QuartzCore

/// The full-screen, click-through view on each screen (docs/research/edge-look.md §8.2): the edge light's four strips
/// (active screen only), the marks, the light round a waiting target, and the ghost pointer, in that order up.
/// Local points, y up.
final class StageView: NSView {
  let marks: MarksView
  let ring = TargetRing()
  let pointer = GhostPointer()
  /// The edge light: top, bottom, left, right. Empty on screens other than the active one.
  private(set) var strips: [CAMetalLayer] = []
  /// Each strip's rect in the screen's points, y down from the top left, as the shader wants it.
  private(set) var stripRects: [CGRect] = []

  override init(frame: NSRect) {
    marks = MarksView(frame: CGRect(origin: .zero, size: frame.size))
    super.init(frame: frame)
    wantsLayer = true
    marks.autoresizingMask = [.width, .height]
    addSubview(marks)
    layer?.addSublayer(ring.layer)
    pointer.layer.frame = bounds
    layer?.addSublayer(pointer.layer)
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// Adds the edge strips (once), sized for this screen at `scale` pixels per point.
  func addStrips(_ renderer: OverlayRenderer, scale: CGFloat) {
    guard strips.isEmpty, let layer else { return }
    stripRects = EdgeAnimator.strips(for: bounds.size)
    strips = stripRects.map { rect in
      let strip = CAMetalLayer()
      renderer.configure(strip)
      strip.frame = ScreenSpace.local(fromTopDown: rect, screenHeight: bounds.height)
      strip.contentsScale = scale
      strip.drawableSize = CGSize(width: rect.width * scale, height: rect.height * scale)
      // Below the marks and the pointer.
      layer.insertSublayer(strip, at: 0)
      return strip
    }
  }

  func removeStrips() {
    strips.forEach { $0.removeFromSuperlayer() }
    strips = []
    stripRects = []
  }

  func apply(_ theme: Theme, contrast: Bool) {
    marks.apply(theme)
    ring.apply(theme)
    pointer.apply(theme, contrast: contrast)
  }
}
