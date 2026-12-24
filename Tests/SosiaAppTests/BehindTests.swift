import AXKit
import Brain
import Foundation
import Hands
import Safety
import Testing

@testable import SosiaApp

/// A task's step done in its own app while the owner works in theirs (plan 76).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BehindTests {
  private static let code = AppInfo(pid: 5, bundleID: "com.microsoft.VSCode", name: "Code")

  private func step(_ seen: Seen, label: String = "Next", changed: Bool = true) -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: "ui_act", action: "press", kind: .element(verb: "press"),
      facts: TargetFacts(bundleID: "com.microsoft.VSCode", appName: "Code", role: "AXButton", label: label),
      app: Self.code, id: nil, frame: nil, because: .user, hashParts: ["press", label], typed: nil,
      aim: CGPoint(x: 10, y: 10), presses: true,
      behind: { () throws(HandsError) in
        seen.add("behind")
        return StepResult(via: .ax, changed: changed, elapsed: .milliseconds(1))
      }
    ) { () throws(HandsError) in
      seen.add("in front")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(1))
    }
  }

  private func rig(front: AppInfo, idle: OwnerIdle = OwnerIdle(), brought: Seen = Seen()) -> HostRig {
    HostRig(
      answer: .confirmed, role: TaskHostTests.role(brought: brought),
      sharing: TaskHostTests.sharing(idle: idle, front: front))
  }

  /// The owner is typing: it doesn't wait for them, move the pointer or bring its app forward.
  @Test func itGoesWhileTheOwnerWorks() async {
    let (idle, brought) = (OwnerIdle(), Seen())
    idle.input()
    let rig = rig(front: TaskHostTests.mail, idle: idle, brought: brought)
    let result = await rig.host.perform(step(rig.seen), approved: false)
    #expect(!result.isError)
    #expect(rig.seen.all.filter { $0 != "seen" && $0 != "gate" } == ["behind"])
    #expect(brought.all.isEmpty && !rig.stop.isActing)
  }

  @Test func inFrontOrAfterNothingChangedItGoesTheOldWay() async {
    let front = rig(front: Self.code)
    _ = await front.host.perform(step(front.seen), approved: false)
    #expect(front.seen.all.contains("in front") && !front.seen.all.contains("behind"))
    let rig = rig(front: TaskHostTests.mail)
    _ = await rig.host.perform(step(rig.seen, changed: false), approved: false)
    #expect(rig.seen.all.contains("behind") && !rig.seen.all.contains("in front"))
    _ = await rig.host.perform(step(rig.seen), approved: false)
    #expect(rig.seen.all.contains("in front"))
  }

  /// A page or an app is opened at once too, running or not: that was what a task's start waited for.
  @Test func openingDoesNotWaitForTheOwner() async {
    let (idle, brought) = (OwnerIdle(), Seen())
    idle.input()
    let rig = rig(front: TaskHostTests.mail, idle: idle, brought: brought)
    var step = step(rig.seen)
    (step.tool, step.action, step.kind) = ("open", "app", .open(app: "Code", url: nil))
    (step.app, step.aim, step.presses) = (nil, nil, false)
    step.opens = ("com.example.not-running", "Code")
    let result = await rig.host.perform(step, approved: false)
    #expect(!result.isError && rig.seen.all.contains("behind") && !rig.seen.all.contains("in front"))
    #expect(brought.all.isEmpty)
  }

  /// The noise of the owner's keys counts as Sosia hearing: a step behind doesn't wait for quiet.
  @Test func itGoesWhileSosiaHears() async {
    let foreground = Foreground()
    foreground.conductor(busy: true)
    let sharing = TaskHostTests.sharing(foreground: foreground, front: TaskHostTests.mail)
    let rig = HostRig(answer: .confirmed, role: TaskHostTests.role(), sharing: sharing)
    #expect(!(await rig.host.perform(step(rig.seen), approved: false)).isError)
    #expect(rig.seen.all.contains("behind"))
  }

  /// The tools that can be done behind don't wait outside the gate either: `open` once did, for as long as the owner typed.
  /// There are no hands here, so each says so, at once.
  @Test(arguments: ["open", "ui_act", "type"]) func theCallItselfDoesNotWait(_ tool: String) async {
    let foreground = Foreground()
    foreground.conductor(busy: true)
    let sharing = TaskHostTests.sharing(foreground: foreground, front: TaskHostTests.mail)
    let rig = HostRig(answer: .confirmed, role: TaskHostTests.role(), sharing: sharing)
    // Had it waited, only Stop would end it.
    let limit = Task {
      try? await Task.sleep(for: .seconds(5))
      if !Task.isCancelled { rig.stop.stop() }
    }
    let result = await rig.call(tool, ["because": "user"])
    limit.cancel()
    #expect(result.firstText?.hasPrefix("unavailable") == true)
  }

  @Test func twoLooksAtTheSameWindowReadTheSame() {
    let first = SosiaToolHost.contents("app Calculator · 40 ms\ne1 window \"C\"\n e2 text \"5\"")
    #expect(first == SosiaToolHost.contents("app Calculator · 43 ms\ne8 window \"C\"\n e9 text \"5\""))
    #expect(first != SosiaToolHost.contents("app Calculator · 40 ms\ne8 window \"C\"\n e9 text \"57\""))
  }

  /// A question would take the keyboard from the owner while they type.
  @Test func oneThatAsksIsNeverDoneBehind() async {
    let rig = rig(front: TaskHostTests.mail)
    _ = await rig.host.perform(step(rig.seen, label: "Delete"), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 1)
    #expect(rig.seen.all.contains("in front") && !rig.seen.all.contains("behind"))
  }

  /// The app can't be typed into while it is behind: it is done in front at once, not refused each time.
  @Test func oneWithNoFieldBehindIsDoneInFront() async {
    let rig = rig(front: TaskHostTests.mail)
    var step = step(rig.seen)
    step.behind = { () throws(HandsError) in throw .notFound("a field") }
    let result = await rig.host.perform(step, approved: false)
    #expect(!result.isError && rig.seen.all.contains("in front"))
  }

  @Test func theOwnersInputEndsNothingBehindButStopDoes() throws {
    let stop = StopController()
    stop.behind(true)
    let ticket = stop.begin()
    #expect(!stop.userInput())
    try stop.check(ticket)
    stop.stop()
    #expect(throws: StopController.Halt.stopped) { try stop.check(ticket) }
    stop.end(ticket)
    stop.behind(false)
    stop.resume()
    _ = stop.begin()
    #expect(stop.userInput())
  }
}
