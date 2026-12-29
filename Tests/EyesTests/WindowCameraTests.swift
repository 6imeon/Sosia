import AXKit
import CoreGraphics
import Foundation
import Testing

@testable import Eyes

/// Clear pictures of one window (plan 106).
struct WindowCameraTests {
  private static let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
  private static func window(_ id: CGWindowID, _ pid: pid_t = 7, _ frame: CGRect? = nil, layer: Int = 0) -> ListedWindow
  {
    ListedWindow(id: id, pid: pid, frame: frame ?? CGRect(x: 90, y: 60, width: 900, height: 600), layer: layer)
  }
  private static func pick(_ windows: [ListedWindow], _ id: CGWindowID?) -> CGWindowID? {
    WindowCamera.pick(windows, of: 7, named: id, screens: [screen])?.id
  }

  @Test func onlyTheNamedWindowIsLookedAt() {
    // Another window of the same app is in front of it, and another app's in front of both.
    #expect(Self.pick([Self.window(9, 8), Self.window(2), Self.window(1)], 1) == 1)
    #expect(Self.pick([Self.window(9, 8)], 1) == nil)
    // A palette is no window to review.
    #expect(Self.pick([Self.window(3, 7, CGRect(x: 0, y: 0, width: 200, height: 500)), Self.window(1)], nil) == 1)
  }

  /// A deck being presented covers the screen, over the window it is made in.
  @Test func aPresentedDeckIsLookedAt() {
    #expect(Self.pick([Self.window(4, 7, Self.screen, layer: 25), Self.window(1)], 1) == 4)
    #expect(Self.pick([Self.window(4, 7, Self.screen)], 1) == 4, "on a Space of its own")
    #expect(Self.pick([Self.window(4, 7, Self.screen), Self.window(1)], 1) == 1, "only another big window")
    #expect(Self.pick([Self.window(2), Self.window(3)], 1) == nil, "the named one was closed")
  }

  @Test func aPictureIsSharpButNotTooBig() {
    #expect(WindowCamera.size(of: CGSize(width: 700, height: 500), scale: 2) == CGSize(width: 1_400, height: 1_000))
    #expect(WindowCamera.size(of: CGSize(width: 1_600, height: 1_000), scale: 2) == CGSize(width: 1_600, height: 1_000))
  }

  @Test func theAnswerOfAPageIsHowFarDownItIs() throws {
    let seen = CGRect(x: 0, y: 100, width: 900, height: 600)
    #expect(Snapshotter.down(page: CGRect(x: 0, y: 100, width: 900, height: 2_600), seen: seen) == 0)
    #expect(Snapshotter.down(page: CGRect(x: 0, y: -900, width: 900, height: 2_600), seen: seen) == 0.5)
    #expect(Snapshotter.down(page: seen, seen: seen) == nil)
  }

  /// How long it takes: SOSIA_SHOOT=<pid of an app with a window>.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_SHOOT"] != nil))
  func howLongAPictureTakes() async throws {
    let pid = try #require(ProcessInfo.processInfo.environment["SOSIA_SHOOT"].flatMap(pid_t.init))
    let camera = WindowCamera()
    var times: [Int] = []
    var last: WindowShot?
    for _ in 0..<20 {
      let start = ContinuousClock.now
      last = await camera.shoot(pid, named: nil)
      times.append(Int((ContinuousClock.now - start) / .milliseconds(1)))
      try await Task.sleep(for: .milliseconds(80))
    }
    let shot = try #require(last)
    let start = ContinuousClock.now
    let box = CGRect(x: 0.3, y: 0.3, width: 0.1, height: 0.1)
    let sizes = [shot.image, shot.closer(box), shot.boxed(box, width: 1_280)].map {
      $0.flatMap { ImageEncoder.jpeg($0) }?.count ?? 0
    }
    let encoding = Int((ContinuousClock.now - start) / .milliseconds(1))
    print(
      "SHOT first \(times[0]) ms, then \(times.dropFirst().sorted()), \(shot.image.width) wide; files \(sizes) in \(encoding) ms"
    )
  }
}
