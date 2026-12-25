// Written for Sosia, by the usual method for CSS curves (Newton's method, then bisection, as browsers solve them).

/// CSS `cubic-bezier()`, for the mockup's curves (docs/research/edge-look.md §3.5). Pure.
nonisolated struct UnitBezier: Sendable {
  private let cx, bx, ax, cy, by, ay: Double

  init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
    cx = 3 * x1
    bx = 3 * (x2 - x1) - cx
    ax = 1 - cx - bx
    cy = 3 * y1
    by = 3 * (y2 - y1) - cy
    ay = 1 - cy - by
  }

  /// The curve's y at x, for x in 0...1 (clamped).
  func callAsFunction(_ x: Double) -> Double {
    let x = min(max(x, 0), 1)
    var t = x
    // Newton's method on x(t) = x.
    for _ in 0..<8 {
      let error = ((ax * t + bx) * t + cx) * t - x
      let slope = (3 * ax * t + 2 * bx) * t + cx
      if abs(error) < 1e-5 || abs(slope) < 1e-6 { break }
      t -= error / slope
    }
    t = min(max(t, 0), 1)
    return ((ay * t + by) * t + cy) * t
  }
}
