import AXKit
import CoreGraphics
import Foundation
import Testing

@testable import Eyes

/// Which part of the screen changed, and which part a step waits for (plan 65).
struct ScreenTilesTests {
  let start = ContinuousClock.now

  /// A made-up frame of `width` by `height` grey pixels, with `changed` ones made white.
  func frame(_ width: Int, _ height: Int, changed: [(x: Int, y: Int)] = []) -> (
    columns: Int, rows: Int, prints: [UInt64]
  ) {
    var bytes = [UInt8](repeating: 0x80, count: width * height * 4)
    for (x, y) in changed { for part in 0..<4 { bytes[(y * width + x) * 4 + part] = 0xff } }
    return bytes.withUnsafeBytes { ScreenTiles.prints(of: $0, width: width, height: height, rowBytes: width * 4)! }
  }

  @Test func onlyTheTileThatChangedChanged() {
    let first = frame(100, 70)
    #expect(first.columns == 4)
    #expect(first.rows == 3)
    var tiles = ScreenTiles(columns: first.columns, rows: first.rows, prints: first.prints, at: start)
    let later = start + .seconds(1)
    let next = frame(100, 70, changed: [(x: 40, y: 34)])
    tiles.take(columns: next.columns, rows: next.rows, prints: next.prints, at: later)
    #expect(tiles.lastChange(in: [5]) == later)
    #expect(tiles.lastChange(in: Set(0..<12).subtracting([5])) == start)
    #expect(tiles.lastChange == later)
  }

  @Test func theSameFrameAgainChangesNothing() {
    let first = frame(64, 64)
    var tiles = ScreenTiles(columns: first.columns, rows: first.rows, prints: first.prints, at: start)
    tiles.take(columns: first.columns, rows: first.rows, prints: first.prints, at: start + .seconds(1))
    #expect(tiles.lastChange == start)
  }

  @Test func anOddLastPixelStillCounts() {
    #expect(frame(33, 32).prints[1] != frame(33, 32, changed: [(x: 32, y: 0)]).prints[1])
  }

  @Test func aFrameOfAnotherSizeStartsAgain() {
    let (first, next) = (frame(64, 64), frame(96, 64))
    var tiles = ScreenTiles(columns: first.columns, rows: first.rows, prints: first.prints, at: start)
    tiles.take(columns: next.columns, rows: next.rows, prints: next.prints, at: start + .seconds(1))
    #expect(tiles.columns == 3)
    #expect(tiles.lastChange(in: [0]) == start + .seconds(1))
  }

  @Test func whatTurnedBeforeTheStepIsRestlessAndASinglesChangeIsnt() {
    let first = frame(64, 32)
    var tiles = ScreenTiles(columns: first.columns, rows: first.rows, prints: first.prints, at: start)
    // The first tile spins for two seconds; the second changes once near the end, as a step's result would.
    for tick in 1...20 {
      let next = frame(64, 32, changed: (tick % 2 == 0 ? [(x: 3, y: 4)] : []) + (tick == 19 ? [(x: 40, y: 4)] : []))
      tiles.take(
        columns: next.columns, rows: next.rows, prints: next.prints, at: start + .milliseconds(1_000 + 100 * tick))
    }
    #expect(tiles.restless(at: start + .milliseconds(3_050)) == [0])
    // Stopped for a while, it is still again.
    #expect(tiles.restless(at: start + .milliseconds(3_500)).isEmpty)
  }

  // MARK: The area

  func window(_ id: CGWindowID, _ pid: pid_t, _ x: Double, _ y: Double, _ width: Double, _ height: Double)
    -> ListedWindow
  {
    ListedWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: width, height: height))
  }

  func tiles(_ area: SettleArea, _ windows: [ListedWindow], scale: Double = 1) -> Set<Int> {
    area.tiles(
      windows, columns: 4, rows: 2, display: CGRect(x: 0, y: 0, width: 128 / scale, height: 64 / scale), scale: scale)
  }

  @Test func aStepWaitsForItsOwnAppNotTheOneBeside() {
    let windows = [window(1, 10, 0, 0, 64, 64), window(2, 20, 64, 0, 64, 64)]
    #expect(tiles(SettleArea(pid: 10, before: ScreenBefore(windows: windows)), windows) == [0, 1, 4, 5])
  }

  @Test func whatCoversTheAppIsNotTheApps() {
    // Another app's window lies over the right half of this one's.
    let windows = [window(2, 20, 64, 0, 64, 64), window(1, 10, 0, 0, 128, 64)]
    #expect(tiles(SettleArea(pid: 10, before: ScreenBefore(windows: windows)), windows) == [0, 1, 4, 5])
  }

  @Test func aTileSharedWithAnotherWindowIsWatched() {
    let windows = [window(1, 10, 0, 0, 80, 64), window(2, 20, 80, 0, 48, 64)]
    #expect(tiles(SettleArea(pid: 10, before: ScreenBefore(windows: windows)), windows) == [0, 1, 2, 4, 5, 6])
  }

  @Test func whatAClosedWindowUncoversCounts() {
    // The app's front window closes: another app's, known before, shows where it was.
    let (front, back, other) = (window(1, 10, 64, 0, 64, 64), window(2, 20, 64, 0, 64, 64), window(3, 10, 0, 0, 32, 32))
    let area = SettleArea(pid: 10, before: ScreenBefore(windows: [front, back, other]))
    #expect(tiles(area, [back, other]).isSuperset(of: [2, 3, 6, 7]))
    // Nothing behind it: the desktop.
    #expect(tiles(area, [other]).isSuperset(of: [2, 3, 6, 7]))
  }

  @Test func theLastStripOfTheDisplayIsWatched() {
    // 1.25 rows of tiles: the second row's middle is past the display's edge.
    let windows = [window(1, 10, 0, 0, 32, 40)]
    let area = SettleArea(pid: 10, before: ScreenBefore(windows: windows))
    let display = CGRect(x: 0, y: 0, width: 32, height: 40)
    #expect(area.tiles(windows, columns: 1, rows: 2, display: display, scale: 1) == [0, 1])
  }

  @Test func aWindowThatOpenedSinceCounts() {
    let before = [window(1, 10, 0, 0, 64, 64), window(2, 20, 64, 0, 64, 64)]
    let area = SettleArea(pid: 10, before: ScreenBefore(windows: before))
    let after = [window(3, 30, 64, 0, 64, 32)] + before
    #expect(tiles(area, after) == [0, 1, 2, 3, 4, 5])
  }

  @Test func theAppThatCameToTheFrontCounts() {
    // A click on a link in one app brings up the browser's window that was open behind it.
    let (mail, browser) = (window(1, 10, 0, 0, 64, 64), window(2, 20, 64, 0, 64, 64))
    let area = SettleArea(pid: 10, before: ScreenBefore(windows: [mail, browser]))
    #expect(tiles(area, [browser, mail]) == Set(0..<8))
  }

  @Test func anAppWithNothingOnShowHasNoTiles() {
    #expect(tiles(SettleArea(pid: 10, before: ScreenBefore(windows: [])), []).isEmpty)
  }

  @Test func theGridFollowsTheDisplaysScale() {
    // Half a frame pixel a point: a tile is 64 points across.
    let windows = [window(1, 10, 0, 0, 128, 64)]
    #expect(tiles(SettleArea(pid: 10, before: ScreenBefore(windows: windows)), windows, scale: 0.5) == [0, 1])
  }

  // MARK: Hidden apps

  @Test func theWindowListLeavesOutSosiaAndTheUnseen() {
    func entry(_ id: UInt32, _ pid: Int32, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
      [
        kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
        kCGWindowAlpha as String: alpha,
        kCGWindowBounds as String: CGRect(x: 1, y: 2, width: 3, height: 4).dictionaryRepresentation,
      ]
    }
    let pointer = Int(CGWindowLevelForKey(.cursorWindow))
    let read = ListedWindow.read(
      [
        entry(1, 5), entry(2, 6), entry(3, 7, alpha: 0), entry(4, 8, layer: pointer), entry(5, 9, layer: -5),
      ], own: 6)
    #expect(read == [window(1, 5, 1, 2, 3, 4)])
  }

  @Test func aPictureFillsItsSize() {
    // On a display with one pixel a point, macOS otherwise leaves it small in the corner (plan 100).
    let configuration = ScreenCapture.configuration(size: CGSize(width: 2800, height: 1747))
    #expect(configuration.scalesToFit && configuration.width == 2800 && configuration.height == 1747)
  }

  @Test func anExcludedAppMissedByTheFilterIsNoticedOnceItShows() {
    #expect(!CaptureFilter.shows([7], in: [window(1, 5, 0, 0, 9, 9)]))
    #expect(CaptureFilter.shows([7], in: [window(1, 5, 0, 0, 9, 9), window(2, 7, 0, 0, 9, 9)]))
  }

  @Test func oneAppsPictureNeedsAWindowOnThatDisplay() {
    let windows = [window(1, 5, 0, 0, 90, 90), window(2, 7, 200, 0, 90, 90)]
    #expect(CaptureFilter.shows([7], in: windows, on: CGRect(x: 100, y: 0, width: 200, height: 100)))
    #expect(!CaptureFilter.shows([7], in: windows, on: CGRect(x: 0, y: 0, width: 100, height: 100)))
  }

  @Test func anAppIsOnTheDisplayOfItsLargestWindow() {
    let displays = [
      DisplayInfo(number: 1, id: 11, frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
      DisplayInfo(number: 2, id: 12, frame: CGRect(x: 100, y: 0, width: 100, height: 100)),
    ]
    let small = window(1, 7, 0, 0, 20, 20)
    let menu = ListedWindow(id: 2, pid: 7, frame: CGRect(x: 0, y: 0, width: 90, height: 90), layer: 101)
    let windows = [menu, small, window(3, 7, 110, 0, 60, 60), window(4, 5, 0, 0, 99, 99)]
    #expect(CaptureFilter.display(showing: 7, in: windows, of: displays) == 12)
    #expect(CaptureFilter.display(showing: 7, in: [small], of: displays) == 11)
    #expect(CaptureFilter.display(showing: 9, in: windows, of: displays) == nil)
  }
}
