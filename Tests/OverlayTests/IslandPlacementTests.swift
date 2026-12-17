import CoreGraphics
import Testing

@testable import Overlay

struct IslandPlacementTests {
  let size = CGSize(width: 280, height: 40)

  @Test func sitsUnderTheNotch() {
    // 14" MacBook Pro: 1512×982, notch safe area 32 pt, menu bar 37 pt.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 945)
    let frame = IslandPlacement.frame(
      screenFrame: screen, visibleFrame: visible, safeAreaTop: 32, menuBarThickness: 24, size: size)
    #expect(frame.origin.x == 616)
    #expect(frame.maxY == 982 - 32 - IslandPlacement.gap)
    #expect(frame.size == size)
  }

  @Test func sitsUnderTheMenuBarWithoutANotch() {
    let screen = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
    let visible = CGRect(x: 1512, y: 0, width: 2560, height: 1415)
    let frame = IslandPlacement.frame(
      screenFrame: screen, visibleFrame: visible, safeAreaTop: 0, menuBarThickness: 24, size: size)
    #expect(frame.midX == screen.midX)
    #expect(frame.maxY == 1415 - IslandPlacement.gap)
  }

  @Test func leavesRoomForAHiddenMenuBar() {
    // Auto-hiding menu bar, or a full-screen app: the visible frame reaches the top edge.
    let screen = CGRect(x: 0, y: 0, width: 2294, height: 1432)
    let frame = IslandPlacement.frame(
      screenFrame: screen, visibleFrame: screen, safeAreaTop: 0, menuBarThickness: 24, size: size)
    #expect(frame.maxY == 1432 - 24 - IslandPlacement.gap)
  }

  @Test func roundsToWholePoints() {
    let screen = CGRect(x: 0, y: 0, width: 1001, height: 700)
    let frame = IslandPlacement.frame(
      screenFrame: screen, visibleFrame: screen, safeAreaTop: 0, menuBarThickness: 24, size: size)
    #expect(frame.origin.x == frame.origin.x.rounded())
    #expect(frame.origin.y == frame.origin.y.rounded())
  }

  @Test func picksTheScreenUnderTheMouse() {
    let frames = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 100, y: 0, width: 100, height: 100)]
    #expect(IslandPlacement.screenIndex(containing: CGPoint(x: 150, y: 50), frames: frames) == 1)
    #expect(IslandPlacement.screenIndex(containing: CGPoint(x: 500, y: 50), frames: frames) == 0)
    #expect(IslandPlacement.screenIndex(containing: .zero, frames: []) == nil)
  }
}

@Test func everyPhaseButIdleHasAWord() {
  #expect(OverlayPhase.idle.word.isEmpty)
  for phase in OverlayPhase.allCases where phase != .idle {
    #expect(!phase.word.isEmpty)
  }
}
