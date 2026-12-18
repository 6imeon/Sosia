import CoreGraphics
import Testing

@testable import Overlay

/// A made-up layout: the primary screen 1500 × 1000, and a second 1000 × 800 to its left, its top 100 pt lower.
@Suite struct ScreenSpaceTests {
  let primary = CGRect(x: 0, y: 0, width: 1500, height: 1000)
  let left = CGRect(x: -1000, y: 100, width: 1000, height: 800)

  @Test func axPointsFlipAboutThePrimaryScreen() {
    #expect(ScreenSpace.appKit(fromAX: CGPoint(x: 10, y: 0), primaryHeight: 1000) == CGPoint(x: 10, y: 1000))
    #expect(
      ScreenSpace.appKit(fromAX: CGRect(x: 100, y: 50, width: 40, height: 20), primaryHeight: 1000)
        == CGRect(x: 100, y: 930, width: 40, height: 20))
    let point = CGPoint(x: 321, y: 123)
    #expect(
      ScreenSpace.ax(fromAppKit: ScreenSpace.appKit(fromAX: point, primaryHeight: 1000), primaryHeight: 1000) == point)
  }

  @Test func localPointsAreFromEachScreensBottomLeft() {
    // The left screen's top left is AX (−1000, 100).
    #expect(
      ScreenSpace.local(fromAX: CGPoint(x: -1000, y: 100), screen: left, primaryHeight: 1000)
        == CGPoint(x: 0, y: 800))
    #expect(
      ScreenSpace.local(fromAX: CGPoint(x: 750, y: 500), screen: primary, primaryHeight: 1000)
        == CGPoint(x: 750, y: 500))
    #expect(
      ScreenSpace.local(fromAX: CGRect(x: -900, y: 800, width: 100, height: 50), screen: left, primaryHeight: 1000)
        == CGRect(x: 100, y: 50, width: 100, height: 50))
  }

  @Test func axPointsFindTheirScreen() {
    let frames = [primary, left]
    #expect(ScreenSpace.screenIndex(ofAX: CGPoint(x: 10, y: 10), frames: frames, primaryHeight: 1000) == 0)
    #expect(ScreenSpace.screenIndex(ofAX: CGPoint(x: -10, y: 500), frames: frames, primaryHeight: 1000) == 1)
    // Above the left screen's top: on no screen.
    #expect(ScreenSpace.screenIndex(ofAX: CGPoint(x: -10, y: 50), frames: frames, primaryHeight: 1000) == nil)
  }

  @Test func topDownStripsTurnIntoLayerFrames() {
    #expect(
      ScreenSpace.local(fromTopDown: CGRect(x: 0, y: 0, width: 1500, height: 20), screenHeight: 1000)
        == CGRect(x: 0, y: 980, width: 1500, height: 20))
  }
}
