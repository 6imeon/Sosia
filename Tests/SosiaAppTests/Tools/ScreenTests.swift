import AXKit
import Brain
import CoreGraphics
import Testing

@testable import SosiaApp

/// Screens (plan 28): the turn's line, the "use this screen only" fence, and where opened windows go.
@MainActor
@Suite struct ScreenTests {
  /// Two screens side by side. Their IDs are not real ones, so neither is the Mac's main display.
  static let left = DisplayInfo(number: 1, id: 101, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
  static let right = DisplayInfo(number: 2, id: 102, frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440))
  static let both = [left, right]
  static let names: [CGDirectDisplayID: String] = [101: "Built-in Retina Display", 102: "LG UltraFine"]
  static let fenceRight = ScreenFence(id: 102, name: "LG UltraFine")

  // MARK: The line

  @Test func oneScreenAndNoLimitSayNothing() {
    #expect(ScreenLine.text(displays: [Self.left], names: Self.names, here: 101, fence: nil) == nil)
  }

  @Test func twoScreensAreNamedWithMainAndWhereTheUserIs() {
    let line = ScreenLine.text(displays: Self.both, names: Self.names, here: 102, fence: nil)
    #expect(
      line
        == "Displays: 1 Built-in Retina Display 1512×982 (main) · 2 LG UltraFine 2560×1440 (you're here)")
  }

  @Test func aScreenWithNoNameStillHasItsNumberAndSize() {
    let line = ScreenLine.text(displays: Self.both, names: [:], here: nil, fence: nil)
    #expect(line == "Displays: 1 1512×982 (main) · 2 2560×1440")
  }

  @Test func theLimitIsSaidAfterTheScreens() throws {
    let line = try #require(ScreenLine.text(displays: Self.both, names: Self.names, here: 101, fence: Self.fenceRight))
    #expect(line.contains(". Use display 2 only: the user asked"))
    // With one screen, a limit is still said.
    let gone = try #require(
      ScreenLine.text(displays: [Self.left], names: Self.names, here: nil, fence: Self.fenceRight))
    #expect(gone.contains("the screen LG UltraFine, which isn't connected"))
  }

  // MARK: The fence

  @Test func theFenceResolvesNumbers() throws {
    #expect(try Self.fenceRight.resolve(0, in: Self.both) == Self.right)
    #expect(try Self.fenceRight.resolve(2, in: Self.both) == Self.right)
    #expect(throws: SosiaToolHost.Failure.self) { try Self.fenceRight.resolve(1, in: Self.both) }
    #expect(throws: SosiaToolHost.Failure.self) { try Self.fenceRight.resolve(0, in: [Self.left]) }
  }

  @Test func theFenceAllowsOnlyItsOwnScreen() {
    #expect(Self.fenceRight.allows(CGPoint(x: 2000, y: 500), in: Self.both))
    #expect(!Self.fenceRight.allows(CGPoint(x: 400, y: 500), in: Self.both))
    // A rect counts by its middle, so a window hanging over the edge still counts where most of it is.
    #expect(Self.fenceRight.allows(rect: CGRect(x: 1400, y: 100, width: 800, height: 400), in: Self.both))
    #expect(!Self.fenceRight.allows(rect: CGRect(x: 1000, y: 100, width: 800, height: 400), in: Self.both))
    // Nothing is allowed while the fenced screen is away.
    #expect(!Self.fenceRight.allows(CGPoint(x: 400, y: 500), in: [Self.left]))
  }

  @Test func theTagNamesTheNumberOrTheAbsentScreen() {
    #expect(Self.fenceRight.tag(in: Self.both) == "Screen 2 only")
    #expect(Self.fenceRight.tag(in: [Self.left]) == "LG UltraFine only")
  }

  // MARK: Windows

  @Test func aWindowThatFitsStaysWhereItIs() {
    let visible = CGRect(x: 1512, y: 25, width: 2560, height: 1350)
    let window = CGRect(x: 1600, y: 100, width: 800, height: 600)
    #expect(WindowPlacement.frame(for: window, in: visible) == window)
  }

  @Test func aWindowFromAnotherScreenIsCentredAndShrunkToFit() {
    let visible = CGRect(x: 1512, y: 25, width: 1000, height: 700)
    let placed = WindowPlacement.frame(for: CGRect(x: 10, y: 10, width: 1400, height: 500), in: visible)
    #expect(visible.contains(placed))
    #expect(placed.width == 1000)
    #expect(placed.height == 500)
    #expect(abs(placed.midY - visible.midY) <= 1)
  }

  // MARK: The tool

  private func rig(fence: ScreenFence? = nil, words: String = "") -> (HostRig, ScreenFenceSetting) {
    let setting = ScreenFenceSetting(fence)
    let details = ScreenDetails([
      101: .init(name: "Built-in Retina Display", visible: Self.left.frame),
      102: .init(name: "LG UltraFine", visible: Self.right.frame),
    ])
    let rig = HostRig(
      answer: .confirmed, recentWords: words, displays: Self.both, fence: setting, screenDetails: details,
      here: CGPoint(x: 100, y: 100))
    return (rig, setting)
  }

  @Test func onlyTheUsersWordsSetTheLimit() async {
    let (rig, setting) = rig()
    let fromScreen = await rig.call("screens", ["only": 2, "because": "screen"])
    #expect(fromScreen.isError)
    #expect(setting.current == nil)
    let fromUser = await rig.call("screens", ["only": 2, "because": "user"])
    #expect(fromUser.firstText == "ok: using display 2 (LG UltraFine) only, until the user lifts it")
    #expect(setting.current == Self.fenceRight)
  }

  @Test func theLimitLiftsOnlyWhenTheUserSpokeOfScreens() async {
    let (quiet, quietFence) = rig(fence: Self.fenceRight, words: "open safari")
    let refused = await quiet.call("screens", ["all": true, "because": "user"])
    #expect(refused.isError)
    #expect(quietFence.current == Self.fenceRight)

    let (asked, askedFence) = rig(fence: Self.fenceRight, words: "you can use both screens now")
    let lifted = await asked.call("screens", ["all": true, "because": "user"])
    #expect(lifted.firstText == "ok: every screen can be used again")
    #expect(askedFence.current == nil)
  }

  @Test func badScreenArgumentsAreRefused() async {
    let (rig, setting) = rig()
    #expect(await rig.call("screens", ["only": 3, "because": "user"]).isError)
    #expect(await rig.call("screens", ["only": 2, "all": true, "because": "user"]).isError)
    #expect(setting.current == nil)
  }

  @Test func withNoArgumentsTheToolListsTheScreens() async {
    let (rig, _) = rig()
    let listed = await rig.call("screens", ["because": "user"])
    #expect(listed.firstText?.hasPrefix("Displays: 1 Built-in Retina Display 1512×982") == true)
    #expect(listed.firstText?.contains("(main, you're here)") == true)
  }

  @Test func marksAndLooksOffTheFencedScreenAreRefused() async {
    let (rig, _) = rig(fence: Self.fenceRight)
    let screenshot = await rig.call("screenshot", ["display": 1])
    #expect(screenshot.isError)
    #expect(screenshot.firstText?.hasPrefix("fenced:") == true)
    let highlight = await rig.call("highlight", ["rect": [10, 10, 100, 100], "display": 1])
    #expect(highlight.firstText?.hasPrefix("fenced:") == true)
    let note = await rig.call("note", ["text": "Here", "display": 1])
    #expect(note.firstText?.hasPrefix("fenced:") == true)
    #expect(rig.shown.notes.withLock { $0.isEmpty })
    // On the fenced screen, the same note goes up.
    let allowed = await rig.call("note", ["text": "Here", "display": 2])
    #expect(allowed.isError == false)
  }

  @Test func eachTurnNamesTheScreens() async throws {
    let (rig, _) = rig(fence: Self.fenceRight)
    let note = try #require(await rig.host.newTurn())
    #expect(note.contains("Displays: 1 Built-in Retina Display"))
    #expect(note.contains("Use display 2 only"))
  }

  @Test func movingTheLimitNeedsTheUsersWordsAboutScreens() async {
    let leftFence = ScreenFence(id: 101, name: "Built-in Retina Display")
    let (quiet, quietFence) = rig(fence: leftFence, words: "open safari")
    let refused = await quiet.call("screens", ["only": 2, "because": "user"])
    #expect(refused.isError)
    #expect(quietFence.current == leftFence)

    let (asked, askedFence) = rig(fence: leftFence, words: "use the big monitor instead")
    let moved = await asked.call("screens", ["only": 2, "because": "user"])
    #expect(moved.isError == false)
    #expect(askedFence.current == Self.fenceRight)
  }

  @Test func afterStopTheLimitIsNotChanged() async {
    let (rig, setting) = rig()
    rig.host.halt()
    let result = await rig.call("screens", ["only": 2, "because": "user"])
    #expect(result.firstText?.contains("ok:") != true)
    #expect(setting.current == nil)
  }

  @Test func theWordChecks() {
    #expect(ScreenFence.ownerSpokeOfScreens("use the other monitor too"))
    #expect(ScreenFence.ownerSpokeOfScreens("Put it on the second Display"))
    #expect(!ScreenFence.ownerSpokeOfScreens("open mail"))
    #expect(ScreenFence.ownerAskedToLift("you can use both screens now"))
    #expect(ScreenFence.ownerAskedToLift("lift the screen limit"))
    #expect(ScreenFence.ownerAskedToLift("use all displays"))
    // Asking for one screen is not asking for more.
    #expect(!ScreenFence.ownerAskedToLift("use this screen only"))
    #expect(!ScreenFence.ownerAskedToLift("open all the tabs"))
    // A word that only contains a widening one doesn't count.
    #expect(!ScreenFence.ownerAskedToLift("the screen is tall"))
  }

  @Test func refusalsNameTheDisplay() {
    let off = Self.fenceRight.refusal("that spot", at: CGPoint(x: 400, y: 500), in: Self.both)
    #expect(off.hasPrefix("fenced: that spot is on display 1"))
    #expect(off.contains("use display 2 only"))
    let nowhere = Self.fenceRight.refusal("that spot", at: CGPoint(x: -5000, y: 0), in: Self.both)
    #expect(nowhere.hasPrefix("fenced: that spot is off display 2"))
  }

  @Test func aScreenWithANewIDIsFoundByItsName() {
    let replugged = DisplayInfo(number: 2, id: 202, frame: Self.right.frame)
    let names: [CGDirectDisplayID: String] = [101: "Built-in Retina Display", 202: "LG UltraFine"]
    #expect(
      Self.fenceRight.rematched(names: names, in: [Self.left, replugged]) == ScreenFence(id: 202, name: "LG UltraFine"))
    // Still connected under its own ID: kept.
    #expect(Self.fenceRight.rematched(names: Self.names, in: Self.both) == Self.fenceRight)
    // Two screens with the same name: no guess.
    let twin = DisplayInfo(number: 3, id: 203, frame: CGRect(x: 4072, y: 0, width: 2560, height: 1440))
    let twins = names.merging([203: "LG UltraFine"]) { first, _ in first }
    #expect(Self.fenceRight.rematched(names: twins, in: [Self.left, replugged, twin]) == Self.fenceRight)
  }

  @Test func anOpenedWindowCountsAsMovedByItsMiddle() {
    let onIt = CGRect(x: 1400, y: 100, width: 800, height: 600)
    #expect(SosiaToolHost.placed(onIt, on: Self.right) == "opened on display 2")
    let mostlyOff = CGRect(x: 900, y: 100, width: 800, height: 600)
    #expect(SosiaToolHost.placed(mostlyOff, on: Self.right).contains("didn't move to display 2"))
    #expect(SosiaToolHost.placed(nil, on: Self.right).contains("didn't move"))
  }

  @Test func theUnplugNoticeNamesTheScreen() {
    let notice = Talk.fencedScreenGone("LG UltraFine")
    #expect(notice.contains("LG UltraFine was disconnected"))
    #expect(notice.contains("stopped"))
  }

  @Test func coordinateMarksPastTheEdgeAreRefused() async {
    let (rig, _) = rig(fence: Self.fenceRight)
    // Display 2's own coordinates, but past its left edge onto display 1.
    let past = await rig.call("highlight", ["rect": [-900, 100, 200, 100], "display": 2])
    #expect(past.firstText?.hasPrefix("fenced:") == true)
    let pointer = await rig.call("point", ["x": -900, "y": 100, "display": 2])
    #expect(pointer.firstText?.hasPrefix("fenced:") == true)
    let inside = await rig.call("highlight", ["rect": [100, 100, 200, 100], "display": 2])
    #expect(inside.isError == false)
  }

  @Test func aLookAtTheWholeAppIsRefusedWhileLimited() async {
    let (rig, _) = rig(fence: Self.fenceRight)
    let look = await rig.call("ui_snapshot", ["scope": "app", "app": "Finder"])
    #expect(look.firstText?.hasPrefix("fenced:") == true)
  }
}
