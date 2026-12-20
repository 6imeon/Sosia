import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// Tasks through sleep, and always on (plan 37): the setting, the board and desk at sleep, the runner telling when a
/// task leaves, the wake words, and the quiet spell.
@Suite @MainActor
struct QuietSleepSettingsTests {
  @Test func theChoiceIsSavedAndOldOrOddSettingsTakeTheDefault() throws {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    #expect(store.settings.quietSleep == .thirtySeconds)
    store.settings.quietSleep = .never
    #expect(SettingsStore(defaults: defaults).settings.quietSleep == .never)
    defaults.set(Data(#"{"remember":"off","quietSleep":"a-week"}"#.utf8), forKey: SettingsStore.key)
    let odd = SettingsStore(defaults: defaults).settings
    #expect(odd.quietSleep == .thirtySeconds)
    #expect(odd.remember == .off)
  }

  @Test func onlyAQuietSpellOrTheShortcutLeavesTasksRunning() {
    #expect(SleepReason.idle.keepsTasks)
    #expect(SleepReason.shortcut.keepsTasks)
    #expect(!SleepReason.stop.keepsTasks)
    #expect(!SleepReason.other.keepsTasks)
  }

  @Test func eachChoiceHasItsWait() {
    #expect(QuietSleep.thirtySeconds.duration == .seconds(30))
    #expect(QuietSleep.twoMinutes.duration == .seconds(120))
    #expect(QuietSleep.tenMinutes.duration == .seconds(600))
    #expect(QuietSleep.never.duration == nil)
  }
}

@Suite struct BoardAtSleepTests {
  private func board() throws -> JobBoard {
    var board = JobBoard()
    try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    try board.start(title: "Tests", app: "Claude", bundleID: nil, startedBy: "")
    try board.start(title: "Export", app: "Keynote", bundleID: nil, startedBy: "")
    try board.update("t2", step: "Running", state: .needsYou, question: "Which branch?", answers: ["main"])
    return board
  }

  @Test func aTaskThatRunsOnIsLeftAsItIs() throws {
    var board = try board()
    #expect(board.stopForSleep(sparing: [2]) == ["t1", "t3"])
    #expect(board.jobs.map(\.state) == [.stopped, .needsYou, .stopped])
    #expect(board.jobs[1].answers == ["main"])
  }

  @Test func stopEndsEveryOpenTaskAndKeepsItsStep() throws {
    var board = try board()
    try board.finish("t3", step: "Saved")
    board.stopAll()
    #expect(board.jobs.map(\.state) == [.stopped, .stopped, .done])
    #expect(board.jobs[1].step == "Running")
    #expect(board.jobs[1].question == nil)
    #expect(board.jobs[1].answers.isEmpty)
    #expect(board.jobs[2].step == "Saved")
  }

  @Test func forgettingKeepsTheTasksThatRunOnAndTheirIds() throws {
    var board = try board()
    board.clear(sparing: [2])
    #expect(board.jobs.map(\.name) == ["t2"])
    // Ids go on counting while a task is left, so an old name never means a new task.
    #expect(try board.start(title: "Next", app: "Claude", bundleID: nil, startedBy: "").name == "t4")
    board.clear(sparing: [])
    #expect(board.jobs.isEmpty)
    #expect(try board.start(title: "New", app: "Claude", bundleID: nil, startedBy: "").name == "t1")
  }

  @Test func aForgetKeepsRunningOpenCardsAndThoseThatEndedAsleep() throws {
    var board = try board()
    try board.finish("t1", step: "Rendered")
    board.stopAll()
    // t1 ended asleep; t2's session hasn't emptied from the runner yet, but Stop has stopped its card.
    #expect(board.keptAtForget(running: [2], endedAsleep: [1]) == [1])
    var running = try self.board()
    #expect(running.keptAtForget(running: [2, 3], endedAsleep: []) == [2, 3])
    try running.finish("t3")
    #expect(running.keptAtForget(running: [2, 3], endedAsleep: []) == [2])
  }

  @Test func aCardThatEndedAsleepHoldsTheDozeUntilCleared() throws {
    var board = try board()
    #expect(!board.holdsDoze(endedAsleep: []))
    #expect(board.holdsDoze(endedAsleep: [3]))
    board.remove(3)
    #expect(!board.holdsDoze(endedAsleep: [3]))
  }

  @Test func theLineCanNameSomeTasksOnly() throws {
    let board = try board()
    let line = try #require(board.line(only: [2]))
    #expect(line.contains("t2 “Tests”"))
    #expect(line.contains("asked “Which branch?”"))
    #expect(!line.contains("t1"))
    #expect(board.line(only: [9]) == nil)
  }
}

@Suite(.timeLimit(.minutes(1)))
struct DeskHoldTests {
  @Test func doneTasksStayWhileHeldAndLeaveOnceLetGo() async throws {
    let desk = JobDesk(linger: .milliseconds(30))
    desk.hold()
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
      try board.finish("t1")
    }
    try await Task.sleep(for: .milliseconds(120))
    #expect(desk.current.jobs.map(\.state) == [.done])
    desk.release()
    await JobRunnerTests.until("the done card left") { desk.current.jobs.isEmpty }
  }

  @Test func letGoWithoutHoldingChangesNothing() throws {
    let desk = JobDesk(linger: .seconds(60))
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    }
    desk.release()
    #expect(desk.current.jobs.count == 1)
  }
}

@Suite(.timeLimit(.minutes(1)))
struct RunnerLeavingTests {
  @Test func aTaskThatEndsByItselfSaysSo() async throws {
    let left = Mutex<[(Int, Bool)]>([])
    let desk = Mutex<JobDesk?>(nil)
    let lab = JobRunnerTests.Lab { _, continuation in
      if let desk = desk.withLock({ $0 }) {
        _ = try? desk.change { board throws(JobBoard.Failure) in try board.finish("t1", step: "Rendered") }
      }
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    desk.withLock { $0 = lab.desk }
    let runner = lab.runner { id, byItself in left.withLock { $0.append((id, byItself)) } }
    try await runner.start(try lab.spec())
    await JobRunnerTests.until("it left") { !left.withLock { $0 }.isEmpty }
    #expect(left.withLock { $0.map(\.0) } == [1])
    #expect(left.withLock { $0.map(\.1) } == [true])
    #expect(runner.ids.isEmpty)
  }

  @Test func aTaskThatCouldNotStartLeaves() async throws {
    struct Broken: Error {}
    let left = Mutex<[(Int, Bool)]>([])
    let lab = JobRunnerTests.Lab()
    let runner = JobRunner(leaving: { id, byItself in left.withLock { $0.append((id, byItself)) } }) { _, _ in
      throw Broken()
    }
    await #expect(throws: JobRunner.Failure.self) { try await runner.start(try lab.spec()) }
    #expect(left.withLock { $0.map(\.0) } == [1])
    #expect(left.withLock { $0.map(\.1) } == [false])
    #expect(runner.ids.isEmpty)
  }

  @Test func aTaskThatIsStoppedDoesNotEndByItself() async throws {
    let left = Mutex<[(Int, Bool)]>([])
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner { id, byItself in left.withLock { $0.append((id, byItself)) } }
    try await runner.start(try lab.spec())
    #expect(runner.ids == [1])
    await runner.endAll()
    #expect(left.withLock { $0.map(\.0) } == [1])
    #expect(left.withLock { $0.map(\.1) } == [false])
    #expect(runner.ids.isEmpty)
  }
}

@Suite struct TasksAsleepWordsTests {
  @Test func theWakeNoteSaysWhereTheTasksAre() {
    let now = ContinuousClock.now
    let record = SleepRecord(at: now - .seconds(600), why: .idle, stoppedTurn: false, tasks: [])
    let line = "Tasks: t1 “Render” in Blender, done: last step “Saved”"
    let words = TalkWords.afterSleep(record, tasks: line, now: now)
    #expect(words.contains("Only background tasks ran while it slept"))
    #expect(words.contains(line))
    #expect(!words.contains("Nothing ran"))
    #expect(TalkWords.afterSleep(record, now: now).contains("Nothing ran while it slept"))
    #expect(TalkWords.tasksWhileAsleep(line).contains(line))
  }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct QuietSpellTests {
  @Test func neverMeansNoQuietSleep() async throws {
    var timing = Conversation.Timing()
    timing.idleAfter = .milliseconds(30)
    let rig = Rig(timing: timing, script: FakeBrain.replying("Hi."))
    await rig.conversation.sleepWhenQuiet(after: nil)
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("Hi") }
    try await Task.sleep(for: .milliseconds(150))
    #expect(!rig.updates.contains(.idle))
    await rig.close()
  }

  @Test func aNewLengthWhileAwakeAppliesAtOnce() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("Hi") }
    await rig.conversation.sleepWhenQuiet(after: .milliseconds(30))
    await rig.until("idle after the reply") { rig.idleAfter(reply: "Hi.") }
    await rig.close()
  }

  @Test func aQuietSpellWaitsWhileAQuestionWaits() async throws {
    var timing = Conversation.Timing()
    timing.idleAfter = .milliseconds(30)
    let rig = Rig(timing: timing, script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("Hi") }
    // A task's step waits for Return: Sosia stays awake however long it takes.
    await rig.conversation.confirm(pending: "Send the email")
    let before = rig.updates.count
    try await Task.sleep(for: .milliseconds(150))
    #expect(!rig.updates[before...].contains(.idle))
    // Answered, the quiet spell starts again.
    await rig.conversation.confirm(pending: nil)
    await rig.until("idle after the answer") { rig.updates[before...].contains(.idle) }
    await rig.close()
  }

  @Test func tasksThatRanOnAreInTheFirstTurnAfterTheWake() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    rig.say("Hello")
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("Hi") }
    // Remember Off: no kept conversation, but the tasks' news still comes.
    await rig.conversation.sleep()
    await rig.conversation.wake(tasksAsleep: "Tasks: t1 “Render” in Blender, done")
    rig.say("What happened?")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].note?.contains("Background tasks ran on while Sosia slept") == true)
    #expect(rig.brain.inputs[1].note?.contains("t1 “Render”") == true)
    await rig.close()
  }
}

extension Rig {
  /// Whether the conversation said it was idle after Sosia's reply `text`: the quiet spell starts only once the
  /// reply is over, so the island can say Listening a moment before.
  func idleAfter(reply text: String) -> Bool {
    let reply = updates.firstIndex {
      if case .line(let line) = $0 { line.source == .sosia && line.text == text } else { false }
    }
    guard let reply else { return false }
    return updates[reply...].contains(.idle)
  }
}
