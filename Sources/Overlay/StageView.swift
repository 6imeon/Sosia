import AppKit

/// The full-screen, click-through layer on each screen. Plan 01 draws a thin border while awake so the stage
/// can be seen; plan 07 draws the edge light here.
final class StageView: NSView {
  /// The pointer dot and highlight boxes (plan 06).
  let marks: MarksView

  override init(frame: NSRect) {
    marks = MarksView(frame: CGRect(origin: .zero, size: frame.size))
    super.init(frame: frame)
    wantsLayer = true
    layer?.borderWidth = 2
    layer?.borderColor = NSColor(calibratedRed: 0.55, green: 0.75, blue: 1.0, alpha: 0.6).cgColor
    marks.autoresizingMask = [.width, .height]
    addSubview(marks)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
