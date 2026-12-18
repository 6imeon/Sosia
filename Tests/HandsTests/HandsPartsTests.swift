import CoreGraphics
import Foundation
import Safety
import Testing

@testable import Hands

@Suite struct HandsPartsTests {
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
