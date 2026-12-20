import AXKit
import Brain
import CoreGraphics
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// A background task's tool host (plan 30): its own tools, its owner's words, its card, and the shared hands.
@Suite(.timeLimit(.minutes(1)))
struct TaskHostTests {
  static func role(
    _ record: OwnerRecord = OwnerRecord("reply to the review saying use the dark theme"), brought: Seen? = nil
  )
    -> SosiaToolHost.Role
  {
    .task(
      SosiaToolHost.TaskRole(
        job: 1, app: "Code", bundleID: nil, record: record,
        bringForward: { app in brought?.add("forward \(app.pid)") }))
  }

  static func desk() throws -> JobDesk {
    let desk = JobDesk()
    _ = try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Review the PR", app: "Code", bundleID: nil, startedBy: "review the PR")
    }
    return desk
  }

  static func sharing(
    _ lock: HandsLock = HandsLock(poll: .milliseconds(5)), idle: OwnerIdle = OwnerIdle(),
    busy: @escaping @Sendable () -> Bool = { false }, quiet: Duration = .milliseconds(60)
  ) -> SosiaToolHost.HandsSharing {
    SosiaToolHost.HandsSharing(lock: lock, idle: idle, conductorBusy: busy, quiet: quiet)
  }

  @Test func aTaskHasOnlyTheLookingAndActingToolsAndReport() {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    #expect(Set(rig.host.tools.map(\.name)) == ToolSchemas.taskTools)
    let type = rig.host.tools.first { $0.name == "type" }
    let required = type?.inputSchema["required"]?.array?.compactMap(\.string) ?? []
    #expect(required.contains("owner_words"))
    #expect(HostRig(answer: .confirmed).host.tools.contains { $0.name == "report" } == false)
  }

  @Test func aTaskCantUseTheConductorsTools() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let note = await rig.call("note", ["text": "hi"])
    #expect(note.isError)
    #expect(note.firstText?.hasPrefix("unknown_tool") == true)
    let task = await rig.call("task", ["action": "start", "title": "x", "app": "Notes"])
    #expect(task.isError)
  }

  @Test func aTaskTypesOnlyWhatTheOwnersWordsBack() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let none = await rig.call("type", ["text": "Use the dark theme", "because": "user"])
    #expect(none.firstText?.hasPrefix("not_backed") == true)
    let made = await rig.call(
      "type", ["text": "Use the dark theme", "because": "user", "owner_words": "use the light theme"])
    #expect(made.firstText?.hasPrefix("not_backed") == true)
    #expect(made.firstText?.contains("needs_you") == true)
    // Backed, so it gets as far as the hands, which this rig doesn't have.
    let backed = await rig.call(
      "type", ["text": "Use the dark theme", "because": "user", "owner_words": "Use the dark theme."])
    #expect(backed.firstText?.hasPrefix("unavailable") == true)
    let value = await rig.call(
      "ui_act", ["action": "set_value", "id": "e1", "value": "dark", "because": "user"])
    #expect(value.firstText?.hasPrefix("not_backed") == true)
  }

  @Test func theQuoteMustBePartOfTheText() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let elsewhere = await rig.call(
      "type", ["text": "Delete the branch", "because": "user", "owner_words": "use the dark theme"])
    #expect(elsewhere.firstText?.contains("part of the text") == true)
    let value = await rig.call(
      "ui_act",
      ["action": "set_value", "id": "e1", "value": "light", "because": "user", "owner_words": "use the dark theme"])
    #expect(value.firstText?.contains("part of the text") == true)
  }

  @Test func aTaskPressesOnlyAnswerKeysOneAtATime() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    for args: JSONValue in [
      ["keys": "a", "because": "user"], ["keys": "y", "repeat": 2, "because": "user"],
      ["sequence": ["y", "e", "s"], "because": "user"],
    ] {
      let result = await rig.call("key", args)
      #expect(result.firstText == SosiaToolHost.taskTypes)
    }
    // An answer key gets as far as the hands, which this rig doesn't have.
    let answer = await rig.call("key", ["keys": "y", "because": "user"])
    #expect(answer.firstText?.hasPrefix("unavailable") == true)
    // After one character key, the next is refused until another step comes between.
    _ = await rig.host.perform(Self.keyStep("y", rig.seen), approved: false)
    let again = await rig.call("key", ["keys": "1", "because": "user"])
    #expect(again.firstText == SosiaToolHost.taskTypes)
    _ = await rig.host.newTurn()
    let nextTurn = await rig.call("key", ["keys": "1", "because": "user"])
    #expect(nextTurn.firstText?.hasPrefix("unavailable") == true)
  }

  static func keyStep(_ key: String, _ seen: Seen) -> SosiaToolHost.Step {
    let chord = KeyChord(key)
    return SosiaToolHost.Step(
      tool: "key", action: key, kind: .key(chord),
      facts: TargetFacts(bundleID: "com.microsoft.VSCode", appName: "Code", role: "AXTextArea", label: "Chat"),
      app: nil, id: nil, frame: nil, because: .user, hashParts: ["key", key], typed: nil, aim: nil, presses: false
    ) { () throws(HandsError) in
      seen.add("run")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
  }

  static func typeStep(_ text: String, _ seen: Seen) -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: "type", action: "type", kind: .type(text),
      facts: TargetFacts(bundleID: "com.microsoft.VSCode", appName: "Code", role: "AXTextArea", label: "Chat"),
      app: nil, id: nil, frame: nil, because: .user, hashParts: ["type", text], typed: text, aim: nil, presses: false
    ) { () throws(HandsError) in
      seen.add("typed")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
  }

  @Test func returnAfterTypingSendsButNotInTheNextTurn() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    // Return with nothing typed answers the other AI: it asks.
    _ = await rig.host.perform(Self.keyStep("return", rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 1)
    // Return straight after typing sends what was typed.
    _ = await rig.host.perform(Self.typeStep("use the dark theme", rig.seen), approved: false)
    _ = await rig.host.perform(Self.keyStep("return", rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 1)
    // A new turn forgets the typing: Return answers the other AI again.
    _ = await rig.host.perform(Self.typeStep("use the dark theme", rig.seen), approved: false)
    _ = await rig.host.newTurn()
    _ = await rig.host.perform(Self.keyStep("return", rig.seen), approved: false)
    #expect(rig.asked.list.withLock { $0.count } == 2)
  }

  @Test func aStepOutsideTheTasksAppIsRefused() async {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let mail = AppInfo(pid: 1, bundleID: "com.apple.mail", name: "Mail")
    let step = SosiaToolHost.Step(
      tool: "click", action: "click", kind: .click(count: 1, button: "left"),
      facts: TargetFacts(bundleID: "com.apple.mail", appName: "Mail", role: "AXButton", label: "Open"), app: mail,
      id: nil, frame: nil, because: .user, hashParts: ["click", "Open"], typed: nil, aim: nil, presses: false
    ) { () throws(HandsError) in
      rig.seen.add("run")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
    let result = await rig.host.perform(step, approved: false)
    #expect(result.firstText?.hasPrefix("outside") == true)
    #expect(!rig.seen.all.contains("run"))
  }

  @Test func theConductorTypesWithoutOwnerWords() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("type", ["text": "hello", "because": "user"])
    #expect(result.firstText?.hasPrefix("unavailable") == true)
  }

  @Test func reportChangesTheTasksOwnCard() async throws {
    let desk = try Self.desk()
    let rig = HostRig(answer: .confirmed, jobs: desk, role: Self.role())
    let asked = await rig.call(
      "report", ["state": "needs_you", "question": "Keep the old name?", "answers": ["Keep", "Rename"]])
    #expect(asked.isError == false)
    #expect(desk.current.jobs.first?.state == .needsYou)
    #expect(desk.current.jobs.first?.answers == ["Keep", "Rename"])
    let waiting = await rig.call("report", ["state": "waiting_on_app", "step": "Claude is writing"])
    #expect(waiting.firstText?.contains("wakes you") == true)
    #expect(desk.current.jobs.first?.state == .waitingOnApp)
    let done = await rig.call("report", ["state": "done", "step": "Replied"])
    #expect(done.isError == false)
    #expect(desk.current.jobs.first?.state == .done)
    let late = await rig.call("report", ["state": "working"])
    #expect(late.isError)
  }

  @Test func aTasksQuestionNamesItsApp() async {
    let rig = HostRig(answer: .confirmed, role: Self.role(), sharing: Self.sharing())
    let result = await rig.call("ask_confirm", ["summary": "Allow Claude to run the tests", "risk": "command"])
    #expect(result.firstText?.hasPrefix("confirmed") == true)
    #expect(rig.asked.list.withLock { $0.map(\.summary) } == ["Code task: Allow Claude to run the tests"])
  }

  @Test func aTaskIsToldItPausedRatherThanToWaitForTheOwner() {
    let paused = SosiaToolHost.pausedWords(.notDone(StopController.Halt.userTookOver.words))
    #expect(paused.firstText == SosiaToolHost.taskPaused)
    #expect(paused.endsBatch)
    let stopped = SosiaToolHost.pausedWords(.notDone(StopController.Halt.stopped.words))
    #expect(stopped.firstText?.hasPrefix("stopped") == true)
  }

  // MARK: - The hands

  @Test func aTaskWaitsWhileTheConductorHoldsTheHands() async {
    let lock = HandsLock(poll: .milliseconds(5))
    let rig = HostRig(answer: .confirmed, role: Self.role(), sharing: Self.sharing(lock))
    #expect(await lock.take(.conductor))
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let running = Task { await rig.host.perform(step, approved: false) }
    try? await Task.sleep(for: .milliseconds(80))
    #expect(!rig.seen.all.contains("run"))
    lock.release(.conductor)
    let result = await running.value
    #expect(result.isError == false)
    #expect(rig.seen.all.contains("run"))
    #expect(lock.holder == nil)
  }

  @Test func aTaskWaitsUntilTheOwnerIsIdleAndTheConductorQuiet() async {
    let idle = OwnerIdle()
    let busy = Mutex(true)
    let rig = HostRig(
      answer: .confirmed, role: Self.role(),
      sharing: Self.sharing(idle: idle, busy: { busy.withLock { $0 } }, quiet: .milliseconds(60)))
    idle.input()
    let start = ContinuousClock.now
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let running = Task { await rig.host.perform(step, approved: false) }
    try? await Task.sleep(for: .milliseconds(100))
    // Idle long enough, but the conductor's turn is under way.
    #expect(!rig.seen.all.contains("run"))
    busy.withLock { $0 = false }
    _ = await running.value
    #expect(rig.seen.all.contains("run"))
    #expect(ContinuousClock.now - start >= .milliseconds(100))
  }

  @Test func theOwnersInputPausesATaskOnlyUntilTheyAreIdleAgain() async {
    let rig = HostRig(answer: .confirmed, role: Self.role(), sharing: Self.sharing())
    let ticket = rig.stop.begin()
    rig.stop.userInput()
    rig.stop.end(ticket)
    #expect(rig.stop.halted == .userTookOver)
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let result = await rig.host.perform(step, approved: false)
    #expect(result.isError == false)
    #expect(rig.seen.all.contains("run"))
  }

  @Test func stopIsNotLiftedForATask() async {
    let lock = HandsLock(poll: .milliseconds(5))
    let rig = HostRig(answer: .confirmed, role: Self.role(), sharing: Self.sharing(lock))
    rig.stop.stop()
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let result = await rig.host.perform(step, approved: false)
    #expect(result.firstText?.hasPrefix("stopped") == true)
    #expect(!rig.seen.all.contains("run"))
    #expect(lock.holder == nil)
  }

  @Test func theConductorTakesAndGivesBackTheHands() async {
    let lock = HandsLock(poll: .milliseconds(5))
    let idle = OwnerIdle()
    idle.input()
    // The owner is busy and a turn is under way: neither holds the conductor back.
    let rig = HostRig(answer: .confirmed, sharing: Self.sharing(lock, idle: idle, busy: { true }))
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let result = await rig.host.perform(step, approved: false)
    #expect(result.isError == false)
    #expect(lock.holder == nil)
  }

  @Test func aTasksAppComesForwardForItsStep() async throws {
    let brought = Seen()
    let rig = HostRig(answer: .confirmed, role: Self.role(brought: brought), sharing: Self.sharing())
    // Only meaningful where some app is in front.
    guard let front = Apps.front() else { return }
    let app = AppInfo(pid: front.pid + 100_000, bundleID: "com.example.code", name: "Code")
    let step = SosiaToolHost.Step(
      tool: "click", action: "click", kind: .click(count: 1, button: "left"),
      facts: TargetFacts(bundleID: "com.example.code", appName: "Code", role: "AXButton", label: "Open"), app: app,
      id: nil, frame: nil, because: .user, hashParts: ["click", "Open"], typed: nil, aim: nil, presses: false
    ) { () throws(HandsError) in
      StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
    _ = await rig.host.perform(step, approved: false)
    #expect(brought.all.first == "forward \(app.pid)")
  }
}

@Suite struct OwnerRecordTests {
  @Test func aQuoteMustBeTheOwnersOwnWords() {
    let record = OwnerRecord("Reply to the review saying we'll use the dark theme.")
    record.add("yes")
    #expect(record.covers("use the dark theme"))
    #expect(record.covers("USE the   dark, theme!"))
    #expect(record.covers("yes"))
    #expect(!record.covers("dark"))
    #expect(!record.covers("use the light theme"))
    #expect(!record.covers("the dark theme and delete the branch"))
    #expect(!record.covers(""))
    // Whole words only.
    #expect(!record.covers("se the dark"))
  }

  @Test func theRecordKeepsWhatTheOwnerSaidInOrder() {
    let record = OwnerRecord("start it")
    record.add("  ")
    record.add("keep the old name")
    #expect(record.all == "start it\nkeep the old name")
    record.add("and the dark theme")
    // Ask when risky reads only the last two things said.
    #expect(record.recent == "keep the old name\nand the dark theme")
  }

  @Test func theTextMustHoldTheQuote() {
    #expect(OwnerRecord.contains("Please use the dark theme for the app", "use the dark theme"))
    #expect(!OwnerRecord.contains("Please use a dark theme", "use the dark theme"))
    #expect(!OwnerRecord.contains("anything", ""))
  }
}
