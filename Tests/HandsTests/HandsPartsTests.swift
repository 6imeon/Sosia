import CoreGraphics
import Foundation
import Safety
import Testing

@testable import Hands

@Suite struct HandsPartsTests {
  /// One window as the window server lists it.
  private func window(pid: Int32, layer: Int, _ rect: CGRect) -> [String: Any] {
    [
      kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
      kCGWindowBounds as String: rect.dictionaryRepresentation as NSDictionary,
    ]
  }

  /// The pointer rests where Sosia last pressed, which is where the next arrow starts (plan 39's owner test).
  @Test func thePointerIsNotAWindowOverTheCanvas() {
    let point = CGPoint(x: 400, y: 300)
    let windows = [
      window(pid: 603, layer: WindowOwner.pointerLayer, CGRect(x: 395, y: 295, width: 28, height: 40)),
      window(pid: 42, layer: 1000, CGRect(x: 0, y: 0, width: 800, height: 600)),
      window(pid: 7, layer: 0, CGRect(x: 0, y: 0, width: 800, height: 600)),
    ]
    // Sosia's own overlay (42) is skipped too, so the click lands in the app below.
    #expect(WindowOwner.frontmost(in: windows, at: point, own: 42) == 7)
    // Another app's window over the point still counts.
    let covered = [window(pid: 9, layer: 0, CGRect(x: 300, y: 200, width: 200, height: 200))] + windows
    #expect(WindowOwner.frontmost(in: covered, at: point, own: 42) == 9)
  }

  @Test func everyVerbRoundTrips() {
    let verbs = [
      "press", "confirm", "show_menu", "pick", "set_value", "focus", "select", "expand", "collapse", "raise",
      "increment", "decrement", "cancel",
    ]
    for verb in verbs { #expect(UIAction(verb: verb, value: "x")?.verb == verb) }
    #expect(UIAction(verb: "menu", value: nil) == nil)
    #expect(UIAction(verb: "set_value", value: "Ada") == .setValue("Ada"))
  }

  @Test func modifiersBecomeEventFlags() {
    #expect(KeyMap.flags([.cmd, .shift]) == [.maskCommand, .maskShift])
    #expect(KeyMap.flags([]) == [])
  }

  @Test func resultsSayHowAndWhetherAnythingChanged() {
    #expect(StepResult(via: .ax, changed: true, elapsed: .milliseconds(38)).words == "ok via ax in 38 ms, changed")
    #expect(StepResult(via: .events, changed: nil, elapsed: .milliseconds(5)).words == "ok via events in 5 ms")
    #expect(StepResult(via: .ax, changed: false, elapsed: .zero).words.contains("no visible change"))
    #expect(HandsError.halted(.userTookOver).words.hasPrefix("interrupted_by_user"))
  }

  @Test func aPartNamePicksTheShortestApp() {
    let apps = [
      "pages helper": URL(fileURLWithPath: "/Applications/Pages Helper.app"),
      "pages": URL(fileURLWithPath: "/Applications/Pages.app"),
      "pagemaker": URL(fileURLWithPath: "/Applications/PageMaker.app"),
    ]
    #expect(AppLauncher.shortestMatch("pag", in: apps)?.lastPathComponent == "Pages.app")
    #expect(AppLauncher.shortestMatch("pages h", in: apps)?.lastPathComponent == "Pages Helper.app")
    #expect(AppLauncher.shortestMatch("keynote", in: apps) == nil)
  }

  @Test func anEmptyNameFindsNoApp() {
    #expect(AppLauncher().find("  ") == nil)
    #expect(AppLauncher().find(".app") == nil)
  }
}
