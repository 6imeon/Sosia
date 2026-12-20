import AXKit
import AppKit
import ApplicationServices
import Eyes
import Foundation
import Safety
import Synchronization
import Testing

@testable import Hands

// End-to-end checks against the fixture app (docs/plan/06-eyes-hands-safety.md, "End to end"). They drive a real
// window, so they run only when asked (`SOSIA_UI_TESTS=1 swift test --filter FixtureTests`) and only from a runner
// that has Accessibility; otherwise they are skipped.

private let uiTestsWanted = ProcessInfo.processInfo.environment["SOSIA_UI_TESTS"] == "1"

/// The fixture, launched fresh for one test and quit after it.
private final class FixtureApp {
  let process: Process
  let app: AppInfo
  let ax = AXService()
  let snapshotter: Snapshotter
  let stop = StopController()
  let hands: Hands

  init() async throws {
    guard
      let bundle = Bundle.allBundles.first(where: { $0.bundlePath.hasSuffix(".xctest") }),
      case let binary = bundle.bundleURL.deletingLastPathComponent().appending(path: "SosiaFixture"),
      FileManager.default.isExecutableFile(atPath: binary.path)
    else { throw Missing("the SosiaFixture binary next to the test bundle") }
    process = Process()
    process.executableURL = binary
    try process.run()
    app = AppInfo(pid: process.processIdentifier, bundleID: nil, name: "SosiaFixture")
    snapshotter = Snapshotter(ax: ax)
    guard let hands = Hands(ax: ax, stop: stop) else { throw Missing("an event source") }
    self.hands = hands
    // Wait for its window.
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
      if (try? await snapshotter.snapshot(of: app)) != nil { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw Missing("the fixture's window")
  }

  func quit() {
    process.terminate()
    process.waitUntilExit()
  }

  func snapshot() async throws -> UISnapshot { try await snapshotter.snapshot(of: app) }

  func node(_ identifier: String, in snapshot: UISnapshot) throws -> UINode {
    guard let node = snapshot.nodes.first(where: { $0.identifier == identifier }) else {
      throw Missing(identifier)
    }
    return node
  }

  /// The status label's text, after waiting a moment for the fixture to update it.
  func status(becomes expected: String) async throws -> String {
    var last = ""
    for _ in 0..<20 {
      let snapshot = try await snapshot()
      let node = try node("fx.status", in: snapshot)
      last = node.value ?? node.label ?? ""
      if last == expected { return last }
      try await Task.sleep(for: .milliseconds(50))
    }
    return last
  }

  struct Missing: Error, CustomStringConvertible {
    let description: String
    init(_ what: String) { description = "missing: \(what)" }
  }
}

@Suite(
  .serialized, .timeLimit(.minutes(2)),
  .enabled(if: uiTestsWanted && AXIsProcessTrusted(), "needs SOSIA_UI_TESTS=1 and Accessibility for the test runner"))
struct FixtureTests {
  @Test func theSnapshotFindsEveryControlQuickly() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    _ = try await fixture.snapshot()
    let snapshot = try await fixture.snapshot()
    let roles: [String: String] = [
      "fx.name": "AXTextField", "fx.send": "AXButton", "fx.save": "AXButton", "fx.delete": "AXButton",
      "fx.unlabelled": "AXButton", "fx.remember": "AXCheckBox", "fx.size": "AXPopUpButton", "fx.table": "AXTable",
      "fx.status": "AXStaticText",
    ]
    for (identifier, role) in roles {
      #expect(try fixture.node(identifier, in: snapshot).axRole == role, "\(identifier)")
    }
    let password = try fixture.node("fx.password", in: snapshot)
    #expect(password.isSecure)
    #expect(password.value == nil)
    #expect(snapshot.elapsed < .milliseconds(150))
  }

  @Test func pressingSaveWorksAndSendWouldAskFirst() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let snapshot = try await fixture.snapshot()
    let save = try fixture.node("fx.save", in: snapshot)
    let result = try await fixture.hands.act(save.id, .press)
    #expect(result.via == .ax)
    #expect(try await fixture.status(becomes: "did:fx.save") == "did:fx.save")

    let send = try fixture.node("fx.send", in: snapshot)
    let facts = try await fixture.hands.facts(of: send.id).facts
    let verdict = RiskRules.evaluate(
      ProposedAction(.element(verb: "press"), target: facts, because: .user), SafetyContext())
    #expect(verdict.name == "confirm")
  }

  @Test func typingIntoThePasswordFieldIsBlocked() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let snapshot = try await fixture.snapshot()
    let password = try fixture.node("fx.password", in: snapshot)
    let facts = try await fixture.hands.facts(of: password.id).facts
    #expect(facts.isSecure)
    let verdict = RiskRules.evaluate(ProposedAction(.type("hunter2"), target: facts, because: .user), SafetyContext())
    #expect(verdict.name == "block")
  }

  @Test func setValueReadsBack() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let name = try fixture.node("fx.name", in: try await fixture.snapshot())
    _ = try await fixture.hands.act(name.id, .setValue("Ada"))
    let after = try await fixture.snapshot()
    #expect(try fixture.node("fx.name", in: after).value == "Ada")
  }

  @Test func aPopUpItemCanBePicked() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let size = try fixture.node("fx.size", in: try await fixture.snapshot())
    _ = try await fixture.hands.act(size.id, .showMenu)
    try await Task.sleep(for: .milliseconds(200))
    let open = try await fixture.snapshotter.snapshot(of: fixture.app, scope: .element(size.id))
    let large = try #require(open.nodes.first { $0.axRole == "AXMenuItem" && $0.label == "Large" })
    _ = try await fixture.hands.act(large.id, .press)
    #expect(try await fixture.status(becomes: "did:fx.size") == "did:fx.size")
  }

  @Test func aTableRowCanBeSelected() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let rows = try await fixture.snapshot().nodes.filter { $0.axRole == "AXRow" }
    try #require(rows.count == 3)
    _ = try await fixture.hands.act(rows[1].id, .select)
    #expect(try await fixture.status(becomes: "did:fx.table") == "did:fx.table")
  }

  @Test func aSyntheticClickHitsTheUnlabelledButtonAndIsNeverSeenAsTheUsers() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let seen = Mutex<[InputWatcher.Kind]>([])
    let watcher = InputWatcher { input in seen.withLock { $0.append(input.kind) } }
    let watching = watcher.start()
    defer { watcher.stop() }
    let star = try fixture.node("fx.unlabelled", in: try await fixture.snapshot())
    await fixture.hands.launcher.bringToFront(fixture.app)
    let frame = try await fixture.hands.frame(of: star.id)
    _ = try await fixture.hands.click(at: CGPoint(x: frame.midX, y: frame.midY))
    #expect(try await fixture.status(becomes: "did:fx.unlabelled") == "did:fx.unlabelled")
    if watching {
      // Our own events carry the marker; nothing the user did should have been seen meanwhile.
      #expect(seen.withLock { $0.filter { $0 != .move } }.isEmpty)
    }
  }

  @Test func anIdFromThreeSnapshotsAgoIsStale() async throws {
    let fixture = try await FixtureApp()
    defer { fixture.quit() }
    let old = try fixture.node("fx.save", in: try await fixture.snapshot())
    _ = try await fixture.snapshot()
    _ = try await fixture.snapshot()
    await #expect(throws: HandsError.ax(.staleID)) { try await fixture.hands.act(old.id, .press) }
  }
}
