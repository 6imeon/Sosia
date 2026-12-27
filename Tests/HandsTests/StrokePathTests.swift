import CoreGraphics
import Foundation
import Testing

@testable import Hands

/// The way the pointer goes on a bent stroke (plan 97).
@Suite struct StrokePathTests {
  static func circle(_ radius: CGFloat, points: Int) -> [CGPoint] {
    (0...points).map { index in
      let angle = CGFloat(index % points) / CGFloat(points) * 2 * .pi
      return CGPoint(x: 500 + radius * cos(angle), y: 400 + radius * sin(angle))
    }
  }

  @Test func twelvePointsMakeARoundCircle() {
    let line = StrokePath.smooth(through: Self.circle(200, points: 12))
    #expect(line.first == line.last)
    // Nowhere further than two points from the circle, the join included. Straight sides would be 6.8 off.
    #expect(line.allSatisfy { abs(hypot($0.x - 500, $0.y - 400) - 200) < 2 })
  }

  @Test func theLineGoesThroughEveryPoint() {
    let points = [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 90), CGPoint(x: 45, y: 95), CGPoint(x: 300, y: 10)]
    let line = StrokePath.smooth(through: points)
    #expect(points.allSatisfy(line.contains))
  }

  @Test func aPointGivenTwiceIsACorner() {
    let corner = CGPoint(x: 100, y: 0)
    let line = StrokePath.smooth(through: [.zero, corner, corner, CGPoint(x: 100, y: 100)])
    #expect(line == [.zero, corner, CGPoint(x: 100, y: 100)])
  }

  @Test func onePointIsOnePlace() {
    #expect(StrokePath.smooth(through: [CGPoint(x: 3, y: 4)]) == [CGPoint(x: 3, y: 4)])
    #expect(StrokePath.smooth(through: [CGPoint(x: 3, y: 4), CGPoint(x: 3, y: 4)]).count == 1)
  }

  /// Research §2: the circle that took 174 places at 8 points apart takes about 60, as close to the true line.
  @Test func placesAreCloseOnBendsAndFewOnTheStraight() {
    let line = Self.circle(220, points: 2000)
    let places = StrokePath.thinned(line)
    #expect((50...75).contains(places.count))
    #expect(places.first == line.first && places.last == line.last)
    let worst = line.map { point in
      zip(places, places.dropFirst()).map { StrokePath.off(point, $0, $1) }.min() ?? .infinity
    }.max()
    #expect((worst ?? .infinity) <= 0.35)
    #expect(StrokePath.thinned(Self.circle(28, points: 500)).count < 30)
  }

  @Test func aLongStraightSideIsWalked() {
    let places = StrokePath.walked([.zero, CGPoint(x: 240, y: 0)])
    #expect(places.count == 11)
    #expect(zip(places, places.dropFirst()).allSatisfy { StrokePath.distance($0, $1) <= StrokePath.reach })
    #expect(places.last == CGPoint(x: 240, y: 0))
  }
}
