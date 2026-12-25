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
    foreground: Foreground = Foreground(quietAfter: .zero), quiet: Duration = .milliseconds(60),
    front: AppInfo? = nil
  ) -> SosiaToolHost.HandsSharing {
    SosiaToolHost.HandsSharing(lock: lock, idle: idle, foreground: foreground, front: { front }, quiet: quiet)
  }

  /// The app in front in the switching tests: never the task's.
  static let mail = AppInfo(pid: 77, bundleID: "com.apple.mail", name: "Mail")

  @Test func aTaskHasOnlyTheLookingAndActingToolsAndReport() {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    #expect(Set(rig.host.tools.map(\.name)) == ToolSchemas.taskTools)
    let type = rig.host.tools.first { $0.name == "type" }
    let required = type?.inputSchema["required"]?.array?.compactMap(\.string) ?? []
    // The owner's words are taken but not required: without them Sosia asks the owner (plan 40).
    #expect(type?.inputSchema["properties"]?["owner_words"] != nil)
    #expect(!required.contains("owner_words"))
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

  static func gap(_ rig: HostRig, _ tool: String, _ arguments: JSONValue) throws -> String? {
    let names = try #require(ToolSchemas.argumentNames[tool])
    return try rig.host.ownerWordsGap(tool, ToolArgs(arguments, known: names))
  }

  static func keysGap(_ rig: HostRig, _ arguments: JSONValue) throws -> String? {
    let names = try #require(ToolSchemas.argumentNames["key"])
    return try rig.host.taskKeysGap("key", ToolArgs(arguments, known: names))
  }

  /// Text the owner's words don't back isn't refused (plan 40): the owner is asked, with its first words.
  @Test func aTasksTextWithoutTheOwnersWordsAsksThem() async throws {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let none = try Self.gap(rig, "type", ["text": "Use the dark theme", "because": "user"])
    #expect(none == "you didn't say this text: “Use the dark theme”")
    let made = try Self.gap(
      rig, "type", ["text": "Use the dark theme", "because": "user", "owner_words": "use the light theme"])
    #expect(made != nil)
    let backed = try Self.gap(
      rig, "type", ["text": "Use the dark theme", "because": "user", "owner_words": "Use the dark theme."])
    #expect(backed == nil)
    let value = try Self.gap(rig, "ui_act", ["action": "set_value", "id": "e1", "value": "dark", "because": "user"])
    #expect(value != nil)
    // Not refused: it gets as far as the hands, which this rig doesn't have.
    let typed = await rig.call("type", ["text": "import bpy", "because": "user"])
    #expect(typed.firstText?.hasPrefix("unavailable") == true)
    // The conductor needs no owner's words.
    #expect(try Self.gap(HostRig(answer: .confirmed), "type", ["text": "hello", "because": "user"]) == nil)
  }

  @Test func theQuoteMustBePartOfTheText() throws {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    let elsewhere = try Self.gap(
      rig, "type", ["text": "Delete the branch", "because": "user", "owner_words": "use the dark theme"])
    #expect(elsewhere == "you didn't say this text: “Delete the branch”")
    let value = try Self.gap(
      rig, "ui_act",
      ["action": "set_value", "id": "e1", "value": "light", "because": "user", "owner_words": "use the dark theme"])
    #expect(value != nil)
  }

  @Test func theQuestionShowsTheFirstLineOfTheText() {
    #expect(
      SosiaToolHost.notSaid("\n  import bpy\nbpy.ops.object.delete()") == "you didn't say this text: “import bpy”")
    let long = String(repeating: "a", count: 80)
    #expect(SosiaToolHost.notSaid(long) == "you didn't say this text: “\(String(repeating: "a", count: 60))…”")
    #expect(SosiaToolHost.notSaid(" \n\t") == "you didn't say this text")
  }

  @Test func keysAskWithPressAndTextWithType() {
    let keys = ProposedAction(.keys([KeyChord("y"), KeyChord("e")]), target: TargetFacts(), because: .user)
    let key = ProposedAction(.key(KeyChord("a")), target: TargetFacts(), because: .user)
    let text = ProposedAction(.type("x"), target: TargetFacts(), because: .user)
    func button(_ action: ProposedAction) -> String? {
      if case .confirm(_, let button, _) = SosiaToolHost.askingOwner(.allow, "why", action) { return button }
      return nil
    }
    #expect(button(keys) == "Press")
    #expect(button(key) == "Press")
    #expect(button(text) == "Type")
    let asked = SosiaToolHost.askingOwner(.confirm(summary: "s", button: "Run", reason: "it runs"), "why", text)
    #expect(asked == .confirm(summary: "s: “x”", button: "Run", reason: "it runs; why"))
    #expect(SosiaToolHost.withText("Press y", keys) == "Press y")
  }

  /// An unbacked step asks the owner even when their settings would let it through; declined, it doesn't run; a
  /// block still blocks.
  @Test func anUnbackedStepAsksWhateverTheSettings() async {
    let all = Approvals(Dictionary(uniqueKeysWithValues: ApprovalKind.allCases.map { ($0, ApprovalLevel.justDoIt) }))
    let rig = HostRig(answer: .cancelled, approvals: all, role: Self.role())
    var step = Self.typeStep("import bpy", rig.seen)
    step.unbacked = SosiaToolHost.notSaid("import bpy")
    let result = await rig.host.perform(step, approved: false)
    #expect(result.firstText?.hasPrefix("cancelled_by_user") == true)
    #expect(rig.asked.list.withLock { $0.map(\.reason) } == ["you didn't say this text: “import bpy”"])
    // The row shows only the summary, so the text's first line is in it.
    #expect(rig.asked.list.withLock { $0.first?.summary.hasSuffix(": “import bpy”") } == true)
    #expect(!rig.seen.all.contains("typed"))

    let yes = HostRig(answer: .confirmed, role: Self.role())
    var again = Self.typeStep("import bpy", yes.seen)
    again.unbacked = SosiaToolHost.notSaid("import bpy")
    _ = await yes.host.perform(again, approved: false)
    #expect(yes.seen.all.contains("typed"))

    let action = ProposedAction(.type("x"), target: TargetFacts(), because: .user)
    #expect(SosiaToolHost.askingOwner(.block(reason: "secure"), "why", action) == .block(reason: "secure"))
    #expect(SosiaToolHost.askingOwner(.allow, nil, action) == .allow)
  }

  @Test func aTasksOtherCharacterKeysAskTheOwner() async throws {
    let rig = HostRig(answer: .confirmed, role: Self.role())
    for args: JSONValue in [
      ["keys": "a", "because": "user"], ["keys": "y", "repeat": 2, "because": "user"],
      ["sequence": ["y", "e", "s"], "because": "user"],
    ] {
      #expect(try Self.keysGap(rig, args) == SosiaToolHost.keysNotSaid)
    }
    #expect(try Self.keysGap(rig, ["keys": "y", "because": "user"]) == nil)
    #expect(try Self.keysGap(rig, ["keys": "cmd+s", "because": "user"]) == nil)
    #expect(try Self.keysGap(rig, ["keys": "cmd+v", "because": "user"]) == SosiaToolHost.keysNotSaid)
    // After one character key, the next asks until another step comes between.
    _ = await rig.host.perform(Self.keyStep("y", rig.seen), approved: false)
    #expect(try Self.keysGap(rig, ["keys": "1", "because": "user"]) == SosiaToolHost.keysNotSaid)
    _ = await rig.host.newTurn()
    #expect(try Self.keysGap(rig, ["keys": "1", "because": "user"]) == nil)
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
    let foreground = Foreground(quietAfter: .zero)
    foreground.conductor(busy: true)
    let rig = HostRig(
      answer: .confirmed, role: Self.role(),
      sharing: Self.sharing(idle: idle, foreground: foreground, quiet: .milliseconds(60)))
    idle.input()
    let start = ContinuousClock.now
    let step = GateOrderTests.step(
      "click", label: "Open", kind: .click(count: 1, button: "left"), presses: false, seen: rig.seen)
    let running = Task { await rig.host.perform(step, approved: false) }
    try? await Task.sleep(for: .milliseconds(100))
    // Idle long enough, but the conductor's turn is under way.
    #expect(!rig.seen.all.contains("run"))
    foreground.conductor(busy: false)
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
    let foreground = Foreground()
    foreground.conductor(busy: true)
    let rig = HostRig(answer: .confirmed, sharing: Self.sharing(lock, idle: idle, foreground: foreground))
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

  // MARK: - Foreground first (plan 34)

  /// A click in the task's own app, which isn't the app in front; with `running` false, the app isn't open yet.
  static func clickElsewhere(_ seen: Seen, running: Bool = true) -> SosiaToolHost.Step {
    let app = running ? AppInfo(pid: 78, bundleID: "com.example.code", name: "Code") : nil
    return SosiaToolHost.Step(
      tool: "click", action: "click", kind: .click(count: 1, button: "left"),
      facts: TargetFacts(bundleID: "com.example.code", appName: "Code", role: "AXButton", label: "Open"), app: app,
      id: nil, frame: nil, because: .user, hashParts: ["click", "Open"], typed: nil, aim: nil, presses: false
    ) { () throws(HandsError) in
      seen.add("run")
      return StepResult(via: .ax, changed: true, elapsed: .milliseconds(5))
    }
  }

  @Test func aStepThatSwitchesAppsWaitsAWhileAfterTheConductorsTurn() async {
    let foreground = Foreground(quietAfter: .milliseconds(150))
    let brought = Seen()
    let rig = HostRig(
      answer: .confirmed, role: Self.role(brought: brought),
      sharing: Self.sharing(foreground: foreground, front: Self.mail))
    foreground.conductor(busy: true)
    foreground.conductor(busy: false)
    let start = ContinuousClock.now
    _ = await rig.host.perform(Self.clickElsewhere(rig.seen), approved: false)
    #expect(rig.seen.all.contains("run"))
    #expect(ContinuousClock.now - start >= .milliseconds(150))
  }

  @Test func aStepThatSwitchesAppsWaitsWhileAnotherTaskWorksInFront() async {
    let foreground = Foreground(quietAfter: .zero)
    let rig = HostRig(
      answer: .confirmed, role: Self.role(), sharing: Self.sharing(foreground: foreground, front: Self.mail))
    foreground.turnStarted(2, in: Foreground.TaskApp(name: "Mail", bundleID: "com.apple.mail"))
    // Its app isn't open: the step would open it, which is a switch too.
    let running = Task { await rig.host.perform(Self.clickElsewhere(rig.seen, running: false), approved: false) }
    try? await Task.sleep(for: .milliseconds(120))
    #expect(!rig.seen.all.contains("run"))
    foreground.turnEnded(2)
    _ = await running.value
    #expect(rig.seen.all.contains("run"))
  }

  @Test func aStepInTheAppInFrontDoesntWaitForTheForeground() async {
    let foreground = Foreground(quietAfter: .seconds(30))
    let front = AppInfo(pid: 78, bundleID: "com.example.code", name: "Code")
    let rig = HostRig(
      answer: .confirmed, role: Self.role(), sharing: Self.sharing(foreground: foreground, front: front))
    foreground.conductor(busy: true)
    foreground.conductor(busy: false)
    _ = await rig.host.perform(Self.clickElsewhere(rig.seen), approved: false)
    #expect(rig.seen.all.contains("run"))
  }

  @Test func aTaskLooksWithoutTheHandsOrBringingItsAppForward() async {
    let lock = HandsLock(poll: .milliseconds(5))
    let brought = Seen()
    let rig = HostRig(answer: .confirmed, role: Self.role(brought: brought), sharing: Self.sharing(lock))
    // The conductor holds the hands: a look that needed them would wait past the suite's time limit.
    #expect(await lock.take(.conductor))
    _ = await rig.call("screenshot", [:])
    _ = await rig.call("ui_snapshot", [:])
    #expect(brought.all.isEmpty)
    lock.release(.conductor)
  }
}

/// Who works in front (plan 34).
@Suite struct ForegroundTests {
  static let code = AppInfo(pid: 10, bundleID: "com.microsoft.VSCode", name: "Code")

  @Test func theConductorsTurnAndAWhileAfterHoldBackASwitch() {
    let foreground = Foreground(quietAfter: .seconds(10))
    let start = ContinuousClock.now
    #expect(foreground.mayBringForward(1, over: Self.code, at: start))
    foreground.conductor(busy: true, at: start)
    #expect(foreground.conductorBusy)
    #expect(!foreground.mayBringForward(1, over: Self.code, at: start + .seconds(30)))
    foreground.conductor(busy: false, at: start + .seconds(30))
    #expect(!foreground.mayBringForward(1, over: Self.code, at: start + .seconds(39)))
    #expect(foreground.mayBringForward(1, over: Self.code, at: start + .seconds(40)))
    // Saying not busy again doesn't move the end of the turn.
    foreground.conductor(busy: false, at: start + .seconds(45))
    #expect(foreground.mayBringForward(1, over: Self.code, at: start + .seconds(46)))
  }

  @Test func anotherTasksTurnInTheFrontAppAndAWhileAfterHoldBackASwitch() {
    let foreground = Foreground(quietAfter: .seconds(10))
    let start = ContinuousClock.now
    foreground.turnStarted(2, in: Foreground.TaskApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"))
    #expect(!foreground.mayBringForward(1, over: Self.code, at: start))
    // Its own turn, or a turn in another app, doesn't.
    #expect(foreground.mayBringForward(2, over: Self.code, at: start))
    foreground.turnStarted(3, in: Foreground.TaskApp(name: "Notes", bundleID: nil))
    foreground.turnEnded(2, at: start + .seconds(5))
    #expect(!foreground.mayBringForward(1, over: Self.code, at: start + .seconds(14)))
    #expect(foreground.mayBringForward(1, over: Self.code, at: start + .seconds(15)))
    // A turn ended in another app doesn't, and a mark that is gone already changes nothing.
    foreground.turnEnded(3, at: start + .seconds(15))
    foreground.turnEnded(2, at: start + .seconds(15))
    #expect(foreground.mayBringForward(1, over: Self.code, at: start + .seconds(16)))
  }

  @Test func anAppWithoutABundleIdMatchesByName() {
    let app = Foreground.TaskApp(name: "code", bundleID: nil)
    #expect(app.matches(Self.code))
    #expect(!app.matches(AppInfo(pid: 11, bundleID: nil, name: "Notes")))
    #expect(!Foreground.TaskApp(name: "Code", bundleID: "com.example.other").matches(Self.code))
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
