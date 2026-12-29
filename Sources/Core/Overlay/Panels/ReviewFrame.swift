import AppKit

/// The corners round the window being reviewed, and the pins that show for a moment what was pointed at (plan 106,
/// docs/design/review.html). Clicks go through it.
final class ReviewFrame {
  /// Room for a pin on the window's edge.
  private static let margin: CGFloat = 24
  private static let arm: CGFloat = 32
  static let ink = RGBA(0xFFB86B)
  static let onInk = RGBA(0x2B1A05)
  static let pinLife: Duration = .milliseconds(2_600)

  private let panel: OverlayPanel
  private let corners = CAShapeLayer()
  private var window = CGRect.null
  private var pins: [CALayer] = []

  init() {
    panel = OverlayPanel(frame: .zero, interactive: false)
    panel.level = Overlay.transcriptLevel
    let view = NSView()
    view.wantsLayer = true
    corners.fillColor = nil
    corners.strokeColor = Self.ink.cgColor
    corners.lineWidth = 3
    corners.lineCap = .round
    // Seen on a white page as well as a dark one.
    corners.shadowColor = RGBA(0x000000).cgColor
    (corners.shadowOpacity, corners.shadowRadius, corners.shadowOffset) = (0.35, 2, .zero)
    view.layer?.addSublayer(corners)
    panel.contentView = view
  }

  /// `frame` is the window's, `screen` the one it is on; both AppKit.
  func show(round frame: CGRect, on screen: CGRect) {
    panel.alphaValue = 1
    if frame != window {
      window = frame
      let area = frame.insetBy(dx: -Self.margin, dy: -Self.margin).intersection(screen)
      panel.setFrame(area, display: false)
      // Round it, or inside the screen's edge when the window fills the screen.
      let line = frame.insetBy(dx: -7, dy: -7).intersection(screen.insetBy(dx: 5, dy: 5))
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      corners.path = Self.path(round: line.offsetBy(dx: -area.minX, dy: -area.minY))
      CATransaction.commit()
    }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }

  func hide() { panel.orderOut(nil) }

  /// Two arms at each corner, joined by a curve.
  static func path(round rect: CGRect, radius: CGFloat = 13) -> CGPath {
    let path = CGMutablePath()
    let arm = min(arm, rect.width / 3, rect.height / 3)
    for (corner, across, up) in [
      (CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
      (CGPoint(x: rect.minX, y: rect.maxY), 1, -1), (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
    ] {
      path.move(to: CGPoint(x: corner.x + across * arm, y: corner.y))
      path.addArc(tangent1End: corner, tangent2End: CGPoint(x: corner.x, y: corner.y + up * arm), radius: radius)
      path.addLine(to: CGPoint(x: corner.x, y: corner.y + up * arm))
    }
    return path
  }

  /// A numbered pin at an AppKit point, gone again soon.
  func pin(_ number: Int, at point: CGPoint, motion: Bool) {
    guard panel.isVisible, panel.frame.contains(point), let layer = panel.contentView?.layer else { return }
    let size: CGFloat = 26
    let scale = panel.backingScaleFactor
    let pin = CATextLayer()
    let words = NSAttributedString(
      string: "\(number)",
      attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: Self.onInk.nsColor])
    let dot = CALayer()
    dot.frame = CGRect(
      x: min(point.x - panel.frame.minX, panel.frame.width - size),
      y: min(point.y - panel.frame.minY, panel.frame.height - size), width: size, height: size)
    dot.backgroundColor = Self.ink.cgColor
    dot.cornerRadius = size / 2
    // Its lower left is the corner that points.
    dot.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
    (dot.shadowOpacity, dot.shadowRadius, dot.shadowOffset) = (0.35, 5, CGSize(width: 0, height: -2))
    pin.string = words
    pin.alignmentMode = .center
    pin.contentsScale = scale
    let height = words.size().height
    pin.frame = CGRect(x: 0, y: (size - height) / 2, width: size, height: height)
    dot.addSublayer(pin)
    layer.addSublayer(dot)
    pins.append(dot)
    if motion {
      let drop = CASpringAnimation(keyPath: "transform.translation.y")
      (drop.fromValue, drop.toValue, drop.duration, drop.damping) = (14, 0, 0.3, 18)
      dot.add(drop, forKey: "land")
    }
    Task { [weak self] in
      try? await Task.sleep(for: Self.pinLife)
      dot.opacity = 0
      try? await Task.sleep(for: .milliseconds(400))
      dot.removeFromSuperlayer()
      self?.pins.removeAll { $0 === dot }
    }
  }

  /// Sosia's own windows, for tests.
  var frame: CGRect { panel.frame }
}
