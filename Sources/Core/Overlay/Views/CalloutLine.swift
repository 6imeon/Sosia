import CoreGraphics

/// The line from a callout to the control it is about (plan 25; docs/research/guided-steps.md §4). Pure, in any one
/// coordinate space.
nonisolated enum CalloutLine {
  struct Path: Equatable {
    /// On the note's edge, where the dot sits.
    var start: CGPoint
    /// Just short of the target's edge.
    var end: CGPoint
    /// The quadratic curve's control point.
    var control: CGPoint
  }

  /// A line as drawn: in the note's own colour, so it reads on whatever the note was chosen to stand out from.
  struct Drawn: Equatable {
    var path: Path
    /// The note's colours: the line takes its card's, edged in its words' (plan 27).
    var look: NoteLook
  }

  /// The line stops this short of the target, so the control stays clear.
  static let short: CGFloat = 4
  /// How far the curve bends, as a share of its length, and at most.
  static let bend: CGFloat = 0.15
  static let maxBend: CGFloat = 40
  /// Shorter than this, no line: the note is next to its target.
  static let shortest: CGFloat = 12

  /// From the point of the note nearest the target's centre to the point of the target nearest that, 4 pt short.
  /// Nil when the two touch or nearly do.
  static func path(from note: CGRect, to target: CGRect) -> Path? {
    guard !note.intersects(target) else { return nil }
    let start = nearest(in: note, to: CGPoint(x: target.midX, y: target.midY))
    let edge = nearest(in: target, to: start)
    let dx = start.x - edge.x
    let dy = start.y - edge.y
    let length = hypot(dx, dy)
    guard length > shortest else { return nil }
    let end = CGPoint(x: edge.x + dx / length * short, y: edge.y + dy / length * short)
    // Bend to the left of the way from the note to the target, so every line curves the same way.
    let offset = min(maxBend, (length - short) * bend)
    let middle = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
    let control = CGPoint(x: middle.x - dy / length * offset, y: middle.y + dx / length * offset)
    return Path(start: start, end: end, control: control)
  }

  /// The point of `rect` nearest `point`: on its edge when the point is outside.
  static func nearest(in rect: CGRect, to point: CGPoint) -> CGPoint {
    CGPoint(x: min(max(point.x, rect.minX), rect.maxX), y: min(max(point.y, rect.minY), rect.maxY))
  }

  static func cgPath(_ path: Path) -> CGPath {
    let curve = CGMutablePath()
    curve.move(to: path.start)
    curve.addQuadCurve(to: path.end, control: path.control)
    return curve
  }
}
