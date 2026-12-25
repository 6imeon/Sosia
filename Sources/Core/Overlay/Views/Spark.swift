import AppKit
import QuartzCore

/// The spark that leaves the orb and opens into a reply's note, and flies home when the reply goes (plan 56;
/// docs/design/reply-notes.html, 18). A glowing head and its tail on one path. The compositor moves them, so
/// nothing here runs per frame and nothing waits for it.
enum Spark {
  /// From the head to the end of the tail, in seconds.
  static let trail = 0.07

  /// The curve from `from` to `to` (y up): it drops from the orb, then sweeps across. It is made of short lines of
  /// one length, because a stroke and a moving layer measure a true curve differently, and the tail fell behind.
  nonisolated static func path(from: CGPoint, to: CGPoint) -> CGPath {
    let side: CGFloat = to.x < from.x ? 60 : -60
    let control = CGPoint(x: from.x + (to.x - from.x) * 0.1 + side, y: from.y + (to.y - from.y) * 0.75)
    let fine = (0...512).map { index in
      let t = CGFloat(index) / 512
      let (a, b, c) = ((1 - t) * (1 - t), 2 * t * (1 - t), t * t)
      return CGPoint(x: a * from.x + b * control.x + c * to.x, y: a * from.y + b * control.y + c * to.y)
    }
    let lengths = zip(fine, fine.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
    let piece = lengths.reduce(0, +) / CGFloat(pieces)
    let path = CGMutablePath()
    path.move(to: from)
    var (gone, next) = (CGFloat(0), 1)
    for (index, length) in lengths.enumerated() where next < pieces {
      gone += length
      guard gone >= piece * CGFloat(next) else { continue }
      path.addLine(to: fine[index + 1])
      next += 1
    }
    path.addLine(to: to)
    return path
  }

  /// The lines in the path: enough that it looks like a curve.
  private nonisolated static let pieces = 48

  static func fly(_ path: CGPath, over seconds: Double, in layer: CALayer, theme: Theme) {
    let flight = CALayer()
    flight.frame = layer.bounds
    let start = CACurrentMediaTime()
    let timing = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.3, 1)

    // The tail is one line, so it can't break into dots however far the spark flies. The strokes all reach the head,
    // each from a little further back and thinner, so together they fade away from it.
    let strokes = Tokens.Reply.tail
    for index in 1...strokes {
      let along = Double(index) / Double(strokes)
      let stroke = CAShapeLayer()
      stroke.frame = flight.bounds
      stroke.path = path
      stroke.fillColor = nil
      stroke.strokeColor = theme.glow.opacity(Tokens.Reply.tailOpacity).cgColor
      stroke.lineWidth = 1 + 6 * (1 - along)
      stroke.lineCap = .round
      stroke.strokeStart = 0
      stroke.strokeEnd = 0
      for (key, delay) in [("strokeEnd", 0), ("strokeStart", along * trail)] {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = 0
        move.toValue = 1
        move.duration = seconds
        move.beginTime = start + delay
        move.timingFunction = timing
        // Kept until the tail has caught up, when the flight's layer goes.
        move.fillMode = .both
        move.isRemovedOnCompletion = false
        stroke.add(move, forKey: key)
      }
      flight.addSublayer(stroke)
    }

    let head = head(theme)
    head.opacity = 0
    let move = CAKeyframeAnimation(keyPath: "position")
    move.path = path
    move.calculationMode = .paced
    move.timingFunction = timing
    let show = CAKeyframeAnimation(keyPath: "opacity")
    show.values = [0, 1, 1, 0]
    show.keyTimes = [0, 0.1, 0.85, 1]
    let both = CAAnimationGroup()
    both.animations = [move, show]
    both.duration = seconds
    both.beginTime = start
    head.add(both, forKey: "fly")
    flight.addSublayer(head)

    without { layer.addSublayer(flight) }
    Task {
      // Gone once the tail has caught up: a round cap would leave a dot.
      try? await Task.sleep(for: .seconds(seconds + trail))
      flight.removeFromSuperlayer()
    }
  }

  private static func head(_ theme: Theme) -> CALayer {
    let glow = CAGradientLayer()
    glow.type = .radial
    glow.frame.size = CGSize(width: 34, height: 34)
    glow.startPoint = CGPoint(x: 0.5, y: 0.5)
    glow.endPoint = CGPoint(x: 1, y: 1)
    glow.colors = [
      RGBA(0xFFFFFF).cgColor, theme.light.cgColor, theme.glow.opacity(0.55).cgColor, theme.glow.opacity(0).cgColor,
    ]
    glow.locations = [0, 0.16, 0.3, 1]
    return glow
  }
}
