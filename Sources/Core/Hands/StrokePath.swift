import CoreGraphics
import Foundation

/// The way the pointer goes for a stroke that bends (plan 97; measured in docs/research/drawing-curves.md §2). Pure.
public enum StrokePath {
  /// The time between two places of a stroke. Drawing apps keep one place for each frame of the screen: at 60 frames
  /// a second, any quicker loses some.
  public static let pace: Duration = .milliseconds(17)
  /// How far a straight step may be from the bend it stands for.
  public static let tolerance: CGFloat = 0.3
  /// The most places looked over for one step, so a long straight line costs no more than a bent one.
  private static let span = 64
  /// The furthest apart two places are, however straight the stroke.
  public static let reach: CGFloat = 24
  /// The closest: on a tight bend, any closer only takes time.
  public static let closest: CGFloat = 2

  /// A smooth line through `points`, in order (centripetal Catmull–Rom, which makes no loops where points are close
  /// together). A point given twice running is a sharp corner. When the last point is the first, the ends meet
  /// smoothly.
  public static func smooth(through points: [CGPoint]) -> [CGPoint] {
    var runs: [[CGPoint]] = [[]]
    for point in points {
      if let last = runs[runs.count - 1].last, last == point {
        runs.append([point])
      } else {
        runs[runs.count - 1].append(point)
      }
    }
    // Without a corner in it, a line that ends where it began goes round as one.
    let isRound = runs.count == 1 && points.count > 3 && points.first == points.last
    var out: [CGPoint] = []
    for run in runs where run.count > 1 {
      out += out.isEmpty ? curve(run, isRound: isRound) : Array(curve(run, isRound: false).dropFirst())
    }
    return out.isEmpty ? Array(points.prefix(1)) : out
  }

  private static func curve(_ run: [CGPoint], isRound: Bool) -> [CGPoint] {
    guard run.count > 2 else { return run }
    let last = run.count - 1
    var out = [run[0]]
    for index in 0..<last {
      let (p1, p2) = (run[index], run[index + 1])
      // Past an end there is no point to bend towards: one straight on stands for it.
      let p0 = index > 0 ? run[index - 1] : isRound ? run[last - 1] : CGPoint(x: 2 * p1.x - p2.x, y: 2 * p1.y - p2.y)
      let p3 =
        index + 2 <= last ? run[index + 2] : isRound ? run[1] : CGPoint(x: 2 * p2.x - p1.x, y: 2 * p2.y - p1.y)
      let steps = max(4, min(48, Int(distance(p1, p2) / 3)))
      for step in 1..<steps { out.append(between(p0, p1, p2, p3, CGFloat(step) / CGFloat(steps))) }
      out.append(p2)
    }
    return out
  }

  /// The place `t` of the way from `p1` to `p2` (Barry and Goldman's form, knots at the root of each distance).
  private static func between(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: CGFloat) -> CGPoint {
    let t1 = max(0.01, distance(p0, p1).squareRoot())
    let t2 = t1 + max(0.01, distance(p1, p2).squareRoot())
    let t3 = t2 + max(0.01, distance(p2, p3).squareRoot())
    let at = t1 + (t2 - t1) * t
    func mix(_ a: CGPoint, _ b: CGPoint, _ from: CGFloat, _ to: CGFloat) -> CGPoint {
      let share = (at - from) / (to - from)
      return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
    }
    let (a1, a2, a3) = (mix(p0, p1, 0, t1), mix(p1, p2, t1, t2), mix(p2, p3, t2, t3))
    return mix(mix(a1, a2, 0, t2), mix(a2, a3, t1, t3), t1, t2)
  }

  /// The fewest places that keep to `line`: close together where it bends, far apart where it is straight. The first
  /// and the last always stay. Below `closest` apart, a bend is let go.
  public static func thinned(
    _ line: [CGPoint], tolerance: CGFloat = tolerance, reach: CGFloat = reach, closest: CGFloat = closest
  ) -> [CGPoint] {
    guard line.count > 2 else { return line }
    var out = [line[0]]
    var from = 0
    while from < line.count - 1 {
      var best = from + 1
      var gone = distance(line[from], line[best])
      var next = from + 2
      while next < line.count, next - from <= span {
        gone += distance(line[next - 1], line[next])
        guard gone <= reach else { break }
        let strays = line[(from + 1)..<next].contains { off($0, line[from], line[next]) > tolerance }
        if strays, gone > closest { break }
        best = next
        next += 1
      }
      out.append(line[best])
      from = best
    }
    return out
  }

  /// `line` with no two places further than `reach` apart: a long straight side is walked, not jumped.
  public static func walked(_ line: [CGPoint], reach: CGFloat = reach) -> [CGPoint] {
    guard let first = line.first else { return [] }
    var out = [first]
    for (from, to) in zip(line, line.dropFirst()) {
      let steps = max(1, Int((distance(from, to) / reach).rounded(.up)))
      for step in 1...steps {
        let t = CGFloat(step) / CGFloat(steps)
        out.append(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
      }
    }
    return out
  }

  static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

  /// How far `point` is from the straight step between `a` and `b`.
  static func off(_ point: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    let square = dx * dx + dy * dy
    guard square > 0 else { return distance(point, a) }
    let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / square))
    return distance(point, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
  }
}
