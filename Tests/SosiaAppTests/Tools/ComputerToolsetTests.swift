import Brain
import Foundation
import Testing

@testable import SosiaApp

struct ComputerToolsetTests {
  private func translate(_ name: String, _ input: JSONValue) -> ComputerToolset.Translation {
    ComputerToolset.translate(ToolCall(id: "t1", name: name, arguments: input, toolset: "computer"))
  }

  private func sosia(_ name: String, _ arguments: JSONValue) -> ComputerToolset.Translation {
    .call(ToolCall(id: "t1", name: name, arguments: arguments))
  }

  @Test func screenshotAndZoomAreSosiasScreenshot() {
    #expect(translate("screenshot", [:]) == sosia("screenshot", [:]))
    #expect(
      translate("zoom", ["region": [100, 50, 300, 250]]) == sosia("screenshot", ["region": [100, 50, 200, 200]]))
    #expect(translate("zoom", ["region": [300, 50, 100, 250]]) != sosia("screenshot", [:]))
    if case .refuse = translate("zoom", [:]) {} else { Issue.record("zoom without a region ran") }
  }

  @Test func eachClickIsSosiasClickAsTheUsersOwn() {
    let at: JSONValue = ["coordinate": [10, 20]]
    let base: [String: JSONValue] = ["x": 10, "y": 20, "because": "user"]
    func click(_ button: String, _ count: Int) -> ComputerToolset.Translation {
      var arguments = base
      arguments["button"] = .string(button)
      arguments["count"] = .number(Double(count))
      return sosia("click", .object(arguments))
    }
    #expect(translate("left_click", at) == click("left", 1))
    #expect(translate("right_click", at) == click("right", 1))
    #expect(translate("middle_click", at) == click("middle", 1))
    #expect(translate("double_click", at) == click("left", 2))
    #expect(translate("triple_click", at) == click("left", 3))
  }

  @Test func heldKeysOnAClickBecomeModifiers() {
    guard case .call(let call) = translate("left_click", ["coordinate": [1, 2], "text": "super+shift"]) else {
      Issue.record("not a call")
      return
    }
    #expect(call.arguments["modifiers"] == ["cmd", "shift"])
    if case .refuse = translate("left_click", ["coordinate": [1, 2], "text": "a"]) {
    } else {
      Issue.record("a letter was taken as a held key")
    }
  }

  @Test func aClickWithoutACoordinateIsRefused() {
    #expect(translate("left_click", [:]) == .refuse(ComputerToolset.noCoordinate))
    #expect(translate("scroll", ["scroll_direction": "down"]) == .refuse(ComputerToolset.noCoordinate))
    if case .refuse = translate("left_click", ["coordinate": [1]]) {} else { Issue.record("one number ran") }
    if case .refuse = translate("left_click", ["coordinate": ["a", "b"]]) {} else { Issue.record("words ran") }
  }

  @Test func aDragIsAClickWithDragTo() {
    #expect(
      translate("left_click_drag", ["start_coordinate": [1, 2], "coordinate": [30, 40]])
        == sosia("click", ["x": 1, "y": 2, "drag_to": [30, 40], "because": "user"]))
    if case .refuse = translate("left_click_drag", ["coordinate": [30, 40]]) {
    } else {
      Issue.record("a drag without a start ran")
    }
  }

  @Test func scrollKeepsItsDirectionAndCapsItsAmount() {
    #expect(
      translate("scroll", ["coordinate": [5, 6], "scroll_direction": "down", "scroll_amount": 50])
        == sosia("scroll", ["x": 5, "y": 6, "direction": "down", "amount": 20]))
    if case .refuse = translate("scroll", ["coordinate": [5, 6], "scroll_direction": "sideways"]) {
    } else {
      Issue.record("a bad direction ran")
    }
  }

  @Test func typeAndKeyAreSosias() {
    #expect(translate("type", ["text": "Hello"]) == sosia("type", ["text": "Hello", "because": "user"]))
    #expect(
      translate("key", ["text": "ctrl+s", "repeat": 100])
        == sosia("key", ["keys": "ctrl+s", "repeat": 20, "because": "user"]))
    #expect(
      translate("key", ["text": "Return"]) == sosia("key", ["keys": "return", "repeat": 1, "because": "user"]))
  }

  @Test(arguments: [
    ("super+c", "cmd+c"), ("meta+v", "cmd+v"), ("ctrl+Return", "ctrl+return"), ("alt+Left", "alt+left"),
    ("KP_Enter", "keypadenter"), ("BackSpace", "delete"), ("Delete", "forwarddelete"), ("Page_Down", "pagedown"),
    ("Escape", "escape"), ("Tab", "tab"), ("space", "space"), ("F5", "f5"), ("ctrl+period", "ctrl+."),
    ("shift+Home", "shift+home"),
  ])
  func keyNamesBecomeSosias(_ toolset: String, _ sosia: String) throws {
    #expect(try ComputerToolset.keyName(toolset) == sosia)
  }

  @Test func severalKeysInOneCallAreRefused() {
    #expect(throws: ComputerToolset.Bad.self) { try ComputerToolset.keyName("ctrl+a Delete") }
    #expect(throws: ComputerToolset.Bad.self) { try ComputerToolset.keyName("ctrl+") }
  }

  @Test func hugeCountsAreCappedNotACrash() {
    #expect(
      translate("key", ["text": "a", "repeat": 1e300])
        == sosia("key", ["keys": "a", "repeat": 20, "because": "user"]))
    #expect(
      translate("scroll", ["coordinate": [1, 2], "scroll_direction": "up", "scroll_amount": -1e300])
        == sosia("scroll", ["x": 1, "y": 2, "direction": "up", "amount": 1]))
  }

  /// Every translated call must pass Sosia's own argument check, or it fails before it runs.
  @Test(
    arguments: [
      ("left_click", ["coordinate": [1, 2], "text": "shift"]),
      ("double_click", ["coordinate": [1, 2]]), ("right_click", ["coordinate": [1, 2]]),
      ("left_click_drag", ["start_coordinate": [1, 2], "coordinate": [3, 4], "text": "alt"]),
      ("scroll", ["coordinate": [1, 2], "scroll_direction": "down", "scroll_amount": 3]),
      ("type", ["text": "Hi"]), ("key", ["text": "cmd+s", "repeat": 2]), ("screenshot", [:]),
      ("zoom", ["region": [0, 0, 10, 10]]),
    ] as [(String, JSONValue)])
  func everyTranslationPassesSosiasArgumentCheck(_ name: String, _ input: JSONValue) throws {
    guard case .call(let call) = translate(name, input) else {
      Issue.record("\(name) didn't translate")
      return
    }
    let names = try #require(ToolSchemas.argumentNames[call.name])
    #expect(throws: Never.self) { try ToolArgs(call.arguments, known: names) }
  }

  @Test func askConfirmCarriesAComputerAction() throws {
    let (tool, arguments) = try SosiaToolHost.confirmable(
      ["tool": "computer", "args": ["action": "left_click", "coordinate": [10, 20]]])
    #expect(tool == "click")
    #expect(arguments == ["x": 10, "y": 20, "because": "user", "button": "left", "count": 1])
    let own = try SosiaToolHost.confirmable(["tool": "key", "args": ["keys": "return"]])
    #expect(own.0 == "key")
    // Only actions: a look, a wait or a missing member can't be confirmed.
    for bad: JSONValue in [
      ["tool": "computer", "args": ["action": "screenshot"]], ["tool": "computer", "args": ["action": "wait"]],
      ["tool": "computer", "args": [:]], ["tool": "scroll", "args": [:]],
    ] {
      #expect(throws: SosiaToolHost.Failure.self) { try SosiaToolHost.confirmable(bad) }
    }
  }

  @Test func waitIsCapped() {
    #expect(translate("wait", ["duration": 2.5]) == .wait(.milliseconds(2500)))
    #expect(translate("wait", ["duration": 60]) == .wait(.seconds(10)))
  }

  @Test(arguments: ["mouse_move", "left_mouse_down", "left_mouse_up", "cursor_position", "hold_key", "new_thing"])
  func membersSwitchedOffAreRefused(_ name: String) {
    if case .refuse(let words) = translate(name, ["coordinate": [1, 2]]) {
      #expect(words.hasPrefix("unknown_tool"))
    } else {
      Issue.record("\(name) ran")
    }
  }
}

@Suite(.timeLimit(.minutes(1)))
struct ComputerToolsetHostTests {
  @Test func aComputerActionTakesSosiasOwnPath() async {
    let rig = HostRig(answer: .confirmed, confirmed: { false })
    let result = await rig.host.call(
      ToolCall(id: "t1", name: "key", arguments: ["text": "super+a"], toolset: "computer"))
    // Through the same turn gate as Sosia's own key tool.
    #expect(result.firstText == SosiaToolHost.superseded)
    #expect(rig.seen.all == ["gate"])
  }

  @Test func aComputerClickWithoutHandsSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.host.call(
      ToolCall(id: "t1", name: "left_click", arguments: ["coordinate": [10, 10]], toolset: "computer"))
    #expect(result.isError)
    #expect(result.firstText?.hasPrefix("unavailable") == true)
  }

  @Test func refusalsAndWaitsNeverReachTheGate() async {
    let rig = HostRig(answer: .confirmed)
    let refused = await rig.host.call(ToolCall(id: "t1", name: "mouse_move", arguments: [:], toolset: "computer"))
    #expect(refused.isError)
    let waited = await rig.host.call(
      ToolCall(id: "t2", name: "wait", arguments: ["duration": 0.01], toolset: "computer"))
    #expect(waited.firstText == "OK")
    #expect(rig.seen.all.isEmpty)
  }

  @Test func aWaitAfterStopSaysSo() async {
    let rig = HostRig(answer: .confirmed)
    rig.host.halt()
    let waited = await rig.host.call(ToolCall(id: "t1", name: "wait", arguments: ["duration": 0], toolset: "computer"))
    #expect(waited.endsBatch)
  }

  @Test func stepLabelsNameTheSosiaStep() {
    let rig = HostRig(answer: .confirmed)
    let host = rig.host
    #expect(
      host.summary(for: ToolCall(id: "1", name: "key", arguments: ["text": "super+n"], toolset: "computer"))
        == "Pressing cmd+n")
    #expect(
      host.summary(for: ToolCall(id: "1", name: "left_click", arguments: ["coordinate": [1, 2]], toolset: "computer"))
        == "Clicking")
    #expect(host.summary(for: ToolCall(id: "1", name: "wait", arguments: [:], toolset: "computer")) == "Waiting")
    #expect(
      host.summary(for: ToolCall(id: "1", name: "zoom", arguments: ["region": [0, 0, 5, 5]], toolset: "computer"))
        == "Looking")
  }
}
