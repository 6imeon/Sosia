import AXKit
import CoreGraphics
import Foundation
import Testing

@testable import Eyes

/// How long a step waits on the real screen, for the whole display and for each app with a window (plan 65). Prints
/// times and outcomes only: no app names, and no picture is kept. `SOSIA_SETTLE=1 swift test --filter LiveSettle`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_SETTLE"] == "1"), .timeLimit(.minutes(1)))
struct LiveSettleTests {
  @Test func waitsOnThisScreen() async throws {
    let main = CGMainDisplayID()
    let display = DisplayInfo(number: 1, id: main, frame: CGDisplayBounds(main))
    let capture = ScreenCapture(excluded: { [] })
    try await capture.start(on: display)
    try await Task.sleep(for: .seconds(2))
    let windows = ListedWindow.onScreen()
    let big = windows.filter { $0.frame.width > 300 && $0.frame.height > 300 && display.frame.intersects($0.frame) }
    var apps: [pid_t?] = [nil]
    for window in big where !apps.contains(window.pid) { apps.append(window.pid) }
    for (number, app) in apps.prefix(6).enumerated() {
      var waits: [String] = []
      for _ in 0..<4 {
        let start = ContinuousClock.now
        let how = await capture.settle(after: start, on: display, app: app, rule: SettleRule(cap: .milliseconds(700)))
        waits.append("\(Int((ContinuousClock.now - start) / .milliseconds(1))) \(how.rawValue)")
      }
      let size = display.modelSize
      let (columns, rows) = (Int(size.width) / ScreenTiles.side, Int(size.height) / ScreenTiles.side)
      let seen = app.map {
        SettleArea(pid: $0, before: ScreenBefore(windows: windows)).tiles(
          windows, columns: columns, rows: rows, display: display.frame, scale: display.scale
        ).count
      }
      print("SETTLE tiles on show: \(seen ?? columns * rows) of \(columns * rows)")
      print("SETTLE \(number == 0 ? "whole display" : "app \(number)"): \(waits.joined(separator: ", "))")
    }
    let start = ContinuousClock.now
    for _ in 0..<50 { _ = ListedWindow.onScreen() }
    print("SETTLE window list: \((ContinuousClock.now - start) / .milliseconds(50)) ms")
    await capture.stop()
  }
}
