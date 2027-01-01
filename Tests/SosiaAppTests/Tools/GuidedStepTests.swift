import AXKit
import Brain
import CoreGraphics
import Foundation
import Safety
import Testing

@testable import SosiaApp

/// `wait_for_user` (plan 26): Sosia shows a step, the owner does it, and the wait says what they did.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct WaitForUserTests {
  /// Calls `wait_for_user` and, once it is listening, does `act` as the owner. What `act` returns comes back with
  /// the result, so the test checks it here rather than inside the task.
  private func wait<Seen: Sendable>(
    _ rig: HostRig, _ arguments: JSONValue = [:], then act: @escaping @MainActor (OwnerTurn) async -> Seen
  ) async -> (result: ToolResult, seen: Seen) {
    let turn = rig.ownerTurn
    let owner = Task { @MainActor in
      while !turn.isWaiting { try? await Task.sleep(for: .milliseconds(1)) }
      return await act(turn)
    }
    let result = await rig.call("wait_for_user", arguments)
    return (result, await owner.value)
  }

  @Test func returnIsSaid() async {
    let rig = HostRig(answer: .confirmed)
    let (result, _) = await wait(rig) { $0.input(.init(.key, isReturn: true)) }
    #expect(result.firstText == "ok: the user pressed Return")
    #expect(!result.isError)
  }

  @Test func typingIsSaidOnceItSettles() async {
    let rig = HostRig(answer: .confirmed)
    let (result, _) = await wait(rig) { $0.input(.init(.key)) }
    #expect(result.firstText == "ok: the user typed")
  }

  @Test func speakingIsSaid() async {
    let rig = HostRig(answer: .confirmed)
    let (result, _) = await wait(rig) { $0.spoke() }
    #expect(result.firstText == "ok: the user spoke; their words follow")
  }

  @Test func aClickWithNothingKnownUnderItSaysWhere() async {
    let rig = HostRig(answer: .confirmed)
    let (result, _) = await wait(rig) { $0.input(.init(.click, at: CGPoint(x: 40, y: 50))) }
    #expect(result.firstText?.hasPrefix("ok: the user clicked at ") == true)
  }

  @Test func stopEndsTheWaitAsStopped() async {
    let rig = HostRig(answer: .confirmed)
    let host = rig.host
    let (result, _) = await wait(rig) { _ in host.halt() }
    #expect(result.firstText == StopController.Halt.stopped.words)
    #expect(result.endsBatch)
  }

  @Test func theUsersInputDuringTheWaitIsNotATakeover() async {
    let rig = HostRig(answer: .confirmed)
    // Sosia acted earlier this turn, so input would latch a takeover without the hand-over.
    rig.stop.end(rig.stop.begin())
    let stop = rig.stop
    let (_, tookOver) = await wait(rig) { turn in
      let tookOver = stop.userInput()
      turn.input(.init(.key, isReturn: true))
      return tookOver
    }
    #expect(!tookOver)
    #expect(rig.stop.halted == nil)
  }

  @Test func nothingWaitsAfterStop() async {
    let rig = HostRig(answer: .confirmed)
    rig.host.halt()
    let result = await rig.call("wait_for_user", [:])
    #expect(result.firstText == StopController.Halt.stopped.words)
    #expect(!rig.ownerTurn.isWaiting)
  }

  @Test func nothingWaitsAfterATakeover() async {
    let rig = HostRig(answer: .confirmed)
    rig.stop.end(rig.stop.begin())
    rig.stop.userInput()
    let result = await rig.call("wait_for_user", [:])
    #expect(result.firstText == StopController.Halt.userTookOver.words)
    #expect(result.endsBatch)
    #expect(!rig.ownerTurn.isWaiting)
  }

  @Test func withoutTheInputWatcherItSaysToAskInstead() async {
    let rig = HostRig(answer: .confirmed, canWatch: false)
    let result = await rig.call("wait_for_user", [:])
    #expect(result.firstText == SosiaToolHost.cantWatch)
    #expect(!rig.ownerTurn.isWaiting)
  }

  @Test(arguments: [4, 91]) func secondsOutOfRangeAreRefused(seconds: Int) async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("wait_for_user", ["seconds": .number(Double(seconds))])
    #expect(result.isError)
    #expect(!rig.ownerTurn.isWaiting)
  }

  @Test func aSecondWaitIsBusyAndHandsNothingOver() async {
    let rig = HostRig(answer: .confirmed)
    let (host, stop) = (rig.host, rig.stop)
    let (result, second) = await wait(rig) { turn in
      // Sosia acts while the first wait runs; a refused second wait must not hand over again.
      stop.end(stop.begin())
      let second = await host.call(ToolCall(id: "2", name: "wait_for_user", arguments: [:]))
      let tookOver = stop.userInput()
      turn.spoke()
      return (second, tookOver)
    }
    #expect(second.0.isError)
    #expect(second.0.firstText == SosiaToolHost.busyWaiting)
    #expect(second.1)
    #expect(result.firstText == "ok: the user spoke; their words follow")
  }

  /// Plan 118: a wait nothing comes of isn't begun again and again, looking stuck.
  @Test func aThirdWaitAfterTwoEmptyOnesIsRefused() async {
    let rig = HostRig(answer: .confirmed)
    let host = rig.host
    let empty = { host.state.withLock { $0.emptyWaits } }
    host.state.withLock { $0.emptyWaits = 1 }
    _ = await wait(rig) { $0.spoke() }
    #expect(empty() == 0)
    host.state.withLock { $0.emptyWaits = SosiaToolHost.mostEmptyWaits }
    let refused = await rig.call("wait_for_user", [:])
    #expect(refused.firstText == SosiaToolHost.waitedEnough)
    #expect(!rig.ownerTurn.isWaiting && rig.stop.halted == nil)
    // The owner's next words begin afresh.
    _ = await host.newTurn("Carry on")
    #expect(empty() == 0)
  }

  @Test func thePillSaysYourTurn() {
    let rig = HostRig(answer: .confirmed)
    #expect(
      rig.host.summary(for: ToolCall(id: "1", name: "wait_for_user", arguments: ["step": "click Record"]))
        == "Your turn: click Record")
    #expect(rig.host.summary(for: ToolCall(id: "1", name: "wait_for_user", arguments: [:])) == "Your turn")
  }

  @Test func waitingNeedsNoConfirmedTurnAndIsNotAStep() {
    #expect(SosiaToolHost.readOnly.contains("wait_for_user"))
    #expect(SosiaToolHost.unseen.contains("wait_for_user"))
  }

  @Test func theSchemaOffersIt() {
    let spec = ToolSchemas.all.first { $0.name == "wait_for_user" }
    #expect(spec?.inputSchema["properties"]?["seconds"]?["minimum"] == 5)
    #expect(spec?.inputSchema["properties"]?["seconds"]?["maximum"] == 90)
  }
}

/// The words for what the owner clicked.
struct ClickWordsTests {
  private let point = CGPoint(x: 410.4, y: 220.6)
  private let id = ElementID(7)

  private func words(_ target: SosiaToolHost.ClickTarget?) -> String {
    SosiaToolHost.clickWords(target, at: point)
  }

  @Test func aLabelledControlFromTheSnapshotIsNamedWithItsRoleAndId() {
    let node = UINode(id: id, axRole: "AXButton", label: "  Record ")
    #expect(words(.init(node: node)) == "clicked “Record” (button, e7)")
  }

  @Test func rolesAreNamedAsTheSnapshotNamesThem() {
    let node = UINode(id: id, axRole: "AXTextField", axSubrole: "AXSearchField", label: "Search")
    #expect(words(.init(node: node)) == "clicked “Search” (textfield/search, e7)")
    let facts = TargetFacts(role: "AXPopUpButton", label: "Quality")
    #expect(words(.init(facts: facts)) == "clicked “Quality” (popup)")
  }

  @Test func aLongLabelIsCut() {
    let facts = TargetFacts(role: "AXStaticText", label: String(repeating: "a", count: 200))
    #expect(words(.init(facts: facts)) == "clicked “\(String(repeating: "a", count: 60))” (text)")
  }

  @Test func anUnlabelledControlIsNamedByRoleAndPlace() {
    #expect(
      words(.init(node: UINode(id: id, axRole: "AXCheckBox"))) == "clicked an unlabelled checkbox (e7) at 410, 221")
    #expect(words(.init(facts: TargetFacts(role: "AXCheckBox"))) == "clicked an unlabelled checkbox at 410, 221")
  }

  @Test func aSecureFieldGivesNoLabel() {
    let node = UINode(id: id, axRole: "AXSecureTextField", label: "Password")
    #expect(SosiaToolHost.ClickTarget(node: node).label == nil)
    #expect(words(.init(node: node)) == "clicked a secure text field (e7)")
    let facts = TargetFacts(role: "AXTextField", label: "Password", isSecure: true)
    #expect(SosiaToolHost.ClickTarget(facts: facts).label == nil)
    #expect(words(.init(facts: facts)) == "clicked a secure text field")
  }

  @Test func nothingKnownGivesThePoint() {
    #expect(words(nil) == "clicked at 410, 221")
    #expect(words(.init()) == "clicked at 410, 221")
  }
}
