import AXKit
import Brain
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// "Undo that" (plan 77), on controls that aren't there.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct UndoTests {
  private static let app = AppInfo(pid: 5, bundleID: "com.example.form", name: "Form")

  /// The controls, by key, and what each holds.
  private nonisolated final class Controls: Sendable {
    let values = Mutex<[Int: String]>([:])
    let letGo = Mutex<[Int]>([])

    var ways: SosiaToolHost.PutBackWays {
      var ways = SosiaToolHost.PutBackWays()
      ways.hold = { id, app in
        self.values.withLock { values in
          guard let key = id?.index, let value = values[key] else { return nil }
          return HeldControl(key: key, kind: .field, label: "Field \(key)", app: app, before: value)
        }
      }
      ways.value = { held in self.values.withLock { $0[held.key] } }
      ways.putBack = { held, after async throws(HandsError) in
        self.values.withLock { values in
          guard let now = values[held.key] else { return .gone }
          guard now == after else { return .changedSince }
          values[held.key] = held.before
          return .back
        }
      }
      ways.letGo = { held in self.letGo.withLock { $0 += held.map(\.key) } }
      return ways
    }
  }

  private func set(_ key: Int, _ text: String, _ controls: Controls, tool: String = "ui_act") -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: tool, action: tool == "ui_act" ? "set_value" : "click",
      kind: tool == "ui_act" ? .setValue(text) : .click(count: 1, button: "left"),
      facts: TargetFacts(bundleID: Self.app.bundleID, appName: "Form", role: "AXTextField", label: "Field \(key)"),
      app: Self.app, id: ElementID(key), frame: nil, because: .user, hashParts: [text], typed: nil, aim: nil
    ) { () throws(HandsError) in
      controls.values.withLock { if tool == "ui_act" { $0[key] = text } }
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(1))
    }
  }

  private func settled(_ rig: HostRig, _ count: Int) async throws {
    while rig.host.changes.count(where: { $0.after != nil }) < count { try await Task.sleep(for: .milliseconds(5)) }
  }

  @Test func whatCanBeIsPutBackAndTheRestIsSaid() async throws {
    let controls = Controls()
    controls.values.withLock { $0 = [1: "Sam", 2: ""] }
    let rig = HostRig(answer: .confirmed, approvals: .standard, putBack: controls.ways)
    _ = await rig.host.perform(set(1, "Alex", controls), approved: false)
    try await settled(rig, 1)
    _ = await rig.host.perform(set(1, "Alexa", controls), approved: false)
    try await settled(rig, 2)
    _ = await rig.host.perform(set(2, "Leeds", controls), approved: false)
    try await settled(rig, 3)
    _ = await rig.host.perform(set(3, "Next", controls, tool: "click"), approved: false)
    let said = await rig.call("undo", ["because": "user"])
    #expect(controls.values.withLock { $0 } == [1: "Sam", 2: ""])
    let asked = try #require(rig.asked.list.withLock { $0.last?.summary })
    #expect(
      asked.hasPrefix(
        "Put these back?\nField 1 in Form: back to “Sam”\nField 2 in Form: back to empty\nCan’t be put back: "))
    #expect(!said.isError && said.firstText?.contains("Can’t be put back") == true)
    // The model needn't be told what they held.
    #expect(said.firstText?.contains("Sam") == false)
    // Once.
    #expect(await rig.call("undo", ["because": "user"]).firstText?.hasPrefix("nothing") == true)
    #expect(Set(controls.letGo.withLock { $0 }).isSuperset(of: [1, 2]))
  }

  /// What the owner has written since is theirs.
  @Test func oneChangedSinceIsLeft() async throws {
    let controls = Controls()
    controls.values.withLock { $0 = [1: "Sam"] }
    let rig = HostRig(answer: .confirmed, approvals: .standard, putBack: controls.ways)
    _ = await rig.host.perform(set(1, "Alex", controls), approved: false)
    try await settled(rig, 1)
    controls.values.withLock { $0[1] = "The owner's" }
    let said = await rig.call("undo", ["because": "user"])
    #expect(said.isError && said.firstText?.contains("changed since") == true)
    #expect(controls.values.withLock { $0[1] } == "The owner's")
  }

  @Test func aNoLeavesEverythingAsItIs() async throws {
    let controls = Controls()
    controls.values.withLock { $0 = [1: "Sam"] }
    let rig = HostRig(answer: .cancelled, approvals: .standard, putBack: controls.ways)
    _ = await rig.host.perform(set(1, "Alex", controls), approved: false)
    try await settled(rig, 1)
    _ = await rig.call("undo", ["because": "user"])
    #expect(controls.values.withLock { $0[1] } == "Alex")
    rig.host.forget()
    #expect(rig.host.changes.isEmpty)
  }

  private func change(_ key: Int, _ before: String, _ after: String, submits: Bool = false) -> ChangeMade {
    ChangeMade(
      job: 1, words: "Set", held: HeldControl(key: key, kind: .toggle, label: nil, app: Self.app, before: before),
      after: after, submits: submits)
  }

  /// Two switches with no names are two; one changed twice is one; nothing joins across something sent.
  @Test func onlyTheSameControlIsJoined() {
    #expect(SosiaToolHost.merged([change(1, "0", "1"), change(2, "1", "0")]).count == 2)
    let one = SosiaToolHost.merged([change(1, "0", "1"), change(1, "1", "2")])
    #expect(one.count == 1 && one.first?.held?.before == "0" && one.first?.after == "2")
    #expect(one.first?.joined.count == 1)
    #expect(SosiaToolHost.merged([change(1, "", "hi"), change(1, "hi", "", submits: true)]).count == 2)
    #expect(SosiaToolHost.counted(["a", "b", "a"]) == ["a (2 of them)", "b"])
  }

  /// A message typed with a Return has gone, though its field is empty again as before.
  @Test func whatWasSentIsSaid() async throws {
    let controls = Controls()
    controls.values.withLock { $0 = [1: ""] }
    let rig = HostRig(answer: .confirmed, approvals: .standard, putBack: controls.ways)
    var send = set(1, "hi\n", controls)
    (send.typed, send.kind) = ("hi\n", .setValue("hi"))
    send.run = { () throws(HandsError) in StepResult(via: .events, changed: true, elapsed: .milliseconds(1)) }
    _ = await rig.host.perform(send, approved: false)
    let said = await rig.call("undo", ["because": "user"])
    #expect(said.firstText?.contains("Can’t be put back") == true)
  }

  /// Halted half way, what it had written by then is still known.
  @Test func aStepCutShortCanBePutBack() async throws {
    let controls = Controls()
    controls.values.withLock { $0 = [1: "Sam"] }
    let rig = HostRig(answer: .confirmed, approvals: .standard, putBack: controls.ways)
    var step = set(1, "Alexander", controls)
    step.run = { () throws(HandsError) in
      controls.values.withLock { $0[1] = "Alex" }
      throw .failed("it went away")
    }
    _ = await rig.host.perform(step, approved: false)
    _ = await rig.call("undo", ["because": "user"])
    #expect(controls.values.withLock { $0[1] } == "Sam")
  }
}
