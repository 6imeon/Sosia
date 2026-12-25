// The arrow's path, curve and timings are the owner's Edge mockup's: docs/skydive-style-assistant-spec/mockups/src/
// 1-edge.html and shared/mock.js (docs/research/edge-look.md §1.6).
import AppKit
import QuartzCore

/// The ghost pointer and its click ripple (docs/research/edge-look.md §1.6, §6.2). Core Animation layers in a stage
/// view, in that view's local points (y up). Moves and ripples run in the render server, so they cost the app
/// nothing per frame.
final class GhostPointer {
  let layer = CALayer()
  private let arrow = CAShapeLayer()
  private let ripple = CAShapeLayer()
  private(set) var isShown = false
  /// Where the arrow's tip is, or is heading.
  private(set) var position: CGPoint?
  /// `place` was the last thing done: the next move starts there, whatever the presentation layer still shows.
  private var justPlaced = false

  init() {
    layer.opacity = 0
    arrow.path = Self.arrowPath
    arrow.lineJoin = .round
    arrow.shadowPath = Self.arrowPath
    arrow.shadowOffset = CGSize(width: 0, height: -2)
    arrow.shadowRadius = 2.5
    arrow.shadowOpacity = 1
    arrow.shadowColor = CGColor(srgbRed: 10 / 255, green: 30 / 255, blue: 80 / 255, alpha: 0.4)
    let size = Tokens.Pointer.rippleSize
    ripple.path = CGPath(ellipseIn: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), transform: nil)
    ripple.lineWidth = 2
    ripple.opacity = 0
    layer.addSublayer(ripple)
    layer.addSublayer(arrow)
  }

  /// The mockup's 20-unit SVG arrow, `M3.5 2.2 16.6 9.4l-5.9 1.5-2.4 5.7z`, drawn at 1.2× with its tip at the
  /// origin, flipped for y up.
  static let arrowPath: CGPath = {
    let path = CGMutablePath()
    let tip = CGPoint(x: 3.5, y: 2.2)
    let corners = [CGPoint(x: 16.6, y: 9.4), CGPoint(x: 10.7, y: 10.9), CGPoint(x: 8.3, y: 16.6)]
    func local(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - tip.x) * 1.2, y: -(p.y - tip.y) * 1.2) }
    path.move(to: .zero)
    for corner in corners { path.addLine(to: local(corner)) }
    path.closeSubpath()
    return path
  }()

  func apply(_ theme: Theme, contrast: Bool) {
    without {
      arrow.fillColor = theme.body.cgColor
      arrow.strokeColor = CGColor(gray: 1, alpha: 1)
      arrow.lineWidth = contrast ? 2.5 : 1.92
      ripple.strokeColor = theme.body.cgColor
      ripple.fillColor = theme.glow.opacity(0.35).cgColor
    }
  }

  func show() {
    guard !isShown else { return }
    isShown = true
    fade(layer, to: 1, duration: Tokens.Time.pointerFade)
  }

  func hide() {
    guard isShown else { return }
    isShown = false
    fade(layer, to: 0, duration: Tokens.Time.pointerFade)
  }

  /// Moves the tip to `to` along a gentle arc, ease-in-out. Returns the move's duration. A move mid-flight starts
  /// from where the arrow is now.
  @discardableResult
  func move(to target: CGPoint, reduceMotion: Bool, scale: Double = 1) -> Double {
    // Mid-travel, the next move starts where the arrow is drawn now.
    let start = justPlaced ? position ?? target : arrow.presentation()?.position ?? position ?? target
    justPlaced = false
    position = target
    let distance = hypot(target.x - start.x, target.y - start.y)
    if reduceMotion {
      // No travel: a 150 ms cross-fade at the new place.
      without { arrow.position = target }
      let fadeIn = CABasicAnimation(keyPath: "opacity")
      fadeIn.fromValue = 0
      fadeIn.toValue = 1
      fadeIn.duration = 0.15
      arrow.add(fadeIn, forKey: "arrive")
      return 0.15
    }
    let duration = Tokens.Pointer.duration(distance: distance) * scale
    without { arrow.position = target }
    // At the fastest pace the pointer jumps, ending any travel still drawn; a step that presses still shows the
    // ripple.
    guard distance > 0.5, duration > 0 else {
      arrow.removeAnimation(forKey: "travel")
      return 0
    }
    let mid = CGPoint(x: (start.x + target.x) / 2, y: (start.y + target.y) / 2)
    // A quadratic curve peaks at half its control point's lift: twice the lift gives the mockup's arc.
    let control = CGPoint(x: mid.x, y: mid.y + 2 * Tokens.Pointer.lift(distance: distance))
    let path = CGMutablePath()
    path.move(to: start)
    path.addQuadCurve(to: target, control: control)
    let travel = CAKeyframeAnimation(keyPath: "position")
    travel.path = path
    travel.duration = duration
    travel.timingFunction = Curves.inOutCubicTiming
    arrow.add(travel, forKey: "travel")
    return duration
  }

  /// Puts the tip at `point` at once, with no animation: the first appearance, and the debug story.
  func place(at point: CGPoint) {
    position = point
    justPlaced = true
    arrow.removeAnimation(forKey: "travel")
    without { arrow.position = point }
  }

  /// The click: a 140 ms press to 0.84 and a 520 ms ripple from the tip.
  func click(reduceMotion: Bool) {
    let point = position ?? arrow.position
    without { ripple.position = point }
    if reduceMotion {
      let fadeOut = CABasicAnimation(keyPath: "opacity")
      fadeOut.fromValue = 1
      fadeOut.toValue = 0
      fadeOut.duration = 0.2
      ripple.add(fadeOut, forKey: "ripple")
      return
    }
    // Held at 0.84 for 140 ms; when it ends the arrow is back at its model scale, 1.
    let press = CABasicAnimation(keyPath: "transform.scale")
    press.fromValue = Tokens.Pointer.pressScale
    press.toValue = Tokens.Pointer.pressScale
    press.duration = Tokens.Time.press
    arrow.add(press, forKey: "press")
    let grow = CABasicAnimation(keyPath: "transform.scale")
    grow.fromValue = Tokens.Pointer.rippleFrom
    grow.toValue = Tokens.Pointer.rippleTo
    let fadeOut = CABasicAnimation(keyPath: "opacity")
    fadeOut.fromValue = 1
    fadeOut.toValue = 0
    let group = CAAnimationGroup()
    group.animations = [grow, fadeOut]
    group.duration = Tokens.Time.ripple
    group.timingFunction = CAMediaTimingFunction(name: .linear)
    ripple.add(group, forKey: "ripple")
  }

  /// The debug story's frame-driven state: pressed or not, and the ripple's progress (nil: none).
  func pose(pressed: Bool, ripple progress: Double?) {
    without {
      arrow.setAffineTransform(
        pressed ? CGAffineTransform(scaleX: Tokens.Pointer.pressScale, y: Tokens.Pointer.pressScale) : .identity)
      if let progress, let point = position {
        let p = CGFloat(min(max(progress, 0), 1))
        let scale = Tokens.Pointer.rippleFrom + (Tokens.Pointer.rippleTo - Tokens.Pointer.rippleFrom) * p
        ripple.position = point
        ripple.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        ripple.opacity = Float(1 - p)
      } else {
        ripple.opacity = 0
      }
    }
  }

  private func fade(_ layer: CALayer, to opacity: Float, duration: Double) {
    let animation = CABasicAnimation(keyPath: "opacity")
    animation.fromValue = layer.presentation()?.opacity ?? layer.opacity
    animation.toValue = opacity
    animation.duration = duration
    animation.timingFunction = Curves.easeOutTiming
    without { layer.opacity = opacity }
    layer.add(animation, forKey: "fade")
  }
}

/// Runs `changes` with Core Animation's implicit animations off.
func without(_ changes: () -> Void) {
  CATransaction.begin()
  CATransaction.setDisableActions(true)
  changes()
  CATransaction.commit()
}
