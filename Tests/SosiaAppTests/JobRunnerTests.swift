import Brain
import Foundation
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// Background tasks' sessions (plan 30): each its own brain and host, at most three, woken only while waiting.
@Suite(.timeLimit(.minutes(1)))
struct JobRunnerTests {
  /// Sessions made with fake brains and the test host; each brain is kept so the test can read what it was sent.
  nonisolated final class Lab: Sendable {
    let desk: JobDesk
    let brains = Mutex<[Int: FakeBrain]>([:])
    let rigs = Mutex<[HostRig]>([])
    let script: FakeBrain.Script
    let usage = Mutex<[PlanUsage]>([])

    init(
      script: @escaping FakeBrain.Script = FakeBrain.replying("ok"),
      news: @escaping @Sendable ([JobNews]) -> Void = { _ in }, laterDelay: Duration = .seconds(300)
    ) {
      self.laterDelay = laterDelay
      desk = JobDesk(news: news)
      self.script = script
    }

    /// How long a task that hears its own notices waits after its app changed (plan 52).
    let laterDelay: Duration

    func runner(leaving: @escaping @Sendable (_ id: Int, _ byItself: Bool) -> Void = { _, _ in }) -> JobRunner {
      JobRunner(leaving: leaving) { spec, ended in
        let brain = FakeBrain(script: self.script)
        let record = OwnerRecord(spec.words)
        let rig = await HostRig(
          answer: .confirmed, jobs: self.desk,
          role: .task(SosiaToolHost.TaskRole(job: spec.id, app: spec.app, bundleID: nil, record: record)))
        self.brains.withLock { $0[spec.id] = brain }
        self.rigs.withLock { $0.append(rig) }
        return JobSession(
          spec: spec, brain: brain, host: rig.host, stop: rig.stop, record: record, desk: self.desk,
          usage: { used, _ in self.usage.withLock { $0.append(used) } }, laterDelay: self.laterDelay,
          ended: ended)
      }
    }

    func brain(_ id: Int) -> FakeBrain? { brains.withLock { $0[id] } }

    /// Puts a task on the board and returns how to start it.
    func spec(_ title: String = "Review the PR", words: String = "review the PR in Code") throws -> JobSpec {
      let job = try desk.change { board throws(JobBoard.Failure) in
        try board.start(title: title, app: "Code", bundleID: nil, startedBy: words)
      }
      return JobSpec(id: job.id, title: job.title, app: job.app, bundleID: nil, words: words)
    }

    func state(_ id: Int) -> Job.State? { desk.current.jobs.first { $0.id == id }?.state }
  }

  static func until(_ what: String, _ check: @Sendable () async -> Bool) async {
    for _ in 0..<400 {
      if await check() { return }
      try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("timed out waiting for \(what)")
  }

  @Test func atMostThreeTasksRunAtOnce() async throws {
    let lab = Lab()
    let runner = lab.runner()
    for _ in 0..<3 { try await runner.start(try lab.spec()) }
    #expect(runner.running.count == 3)
    await #expect(throws: JobRunner.Failure.full) { try await runner.start(try lab.spec()) }
  }

  /// A task that hears its own conversation's notices isn't woken by its app's changes, but is by a notice (plan 52).
  @Test func aNoticeComesBeforeTheLaterWake() async throws {
    let lab = Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    let session = try #require(runner.session(spec.id))
    for _ in 0..<5 { await session.wakeLater() }
    try await Task.sleep(for: .milliseconds(100))
    #expect(lab.brain(spec.id)?.inputs.count == 1)
    await session.heard(HookNotice(event: "Stop", session: "s", folder: "/p"))
    await Self.until("the notice") { lab.brain(spec.id)?.inputs.count == 2 }
    #expect(await session.wakes == 1)
  }

  /// With no notice, the change is looked at in the end.
  @Test func theLaterWakeComesWithoutANotice() async throws {
    let lab = Lab(laterDelay: .milliseconds(20))
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    await runner.session(spec.id)?.wakeLater()
    await Self.until("the later wake") { lab.brain(spec.id)?.inputs.count == 2 }
  }

  @Test func theFirstTurnCarriesTheGoalAndTheOwnersWords() async throws {
    let lab = Lab()
    let runner = lab.runner()
    let spec = try lab.spec("Answer the review", words: "tell it to use the dark theme")
    try await runner.start(spec)
    await Self.until("the first turn") { lab.brain(spec.id)?.inputs.count == 1 }
    let first = lab.brain(spec.id)?.inputs.first?.text ?? ""
    #expect(first.contains("Answer the review"))
    #expect(first.contains("tell it to use the dark theme"))
    // Its turn ended while it was still working: it now waits on its app.
    await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
  }

  @Test func onlyATaskWaitingOnItsAppIsWoken() async throws {
    let lab = Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    await Self.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    await runner.session(spec.id)?.wake()
    await Self.until("the wake") { lab.brain(spec.id)?.inputs.count == 2 }
    #expect(lab.brain(spec.id)?.inputs.last?.text.contains("changed") == true)
    await Self.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    _ = try lab.desk.change { board throws(JobBoard.Failure) in
      try board.update(spec.name, state: .needsYou, question: "Keep the name?", answers: ["Keep"])
    }
    await runner.session(spec.id)?.wake()
    try await Task.sleep(for: .milliseconds(30))
    #expect(lab.brain(spec.id)?.inputs.count == 2)
  }

  @Test func anAnswerJoinsTheRecordAndGoesToTheTask() async throws {
    let lab = Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    _ = try lab.desk.change { board throws(JobBoard.Failure) in
      try board.update(spec.name, state: .needsYou, question: "Keep the name?", answers: ["Keep", "Rename"])
    }
    #expect(await runner.answer(spec.id, "Rename"))
    await Self.until("the answer") { lab.brain(spec.id)?.inputs.count == 2 }
    #expect(lab.brain(spec.id)?.inputs.last?.text.contains("Rename") == true)
    #expect(await runner.session(spec.id)?.record.covers("Rename") == true)
    #expect(await runner.answer(99, "Rename") == false)
  }

  @Test func tellingARunningTaskSteersItsTurn() async throws {
    // A turn that never ends by itself.
    let lab = Lab { _, _ in }
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("the first turn") { lab.brain(spec.id)?.inputs.count == 1 }
    await runner.tell(spec.id, "and keep the old name")
    #expect(lab.brain(spec.id)?.steers.first?.text.contains("keep the old name") == true)
    #expect(await runner.session(spec.id)?.record.covers("keep the old name") == true)
  }

  @Test func endingEveryTaskStopsTheirStepsAndBrains() async throws {
    let lab = Lab { _, _ in }
    let runner = lab.runner()
    let one = try lab.spec()
    let two = try lab.spec()
    try await runner.start(one)
    try await runner.start(two)
    let stops = [await runner.session(one.id)?.stop, await runner.session(two.id)?.stop]
    await runner.endAll()
    #expect(runner.running.isEmpty)
    #expect(stops.allSatisfy { $0?.halted == .stopped })
    #expect((lab.brain(one.id)?.interrupts ?? 0) >= 1)
    #expect((lab.brain(two.id)?.interrupts ?? 0) >= 1)
  }

  @Test func aTaskThatFinishesLeavesTheRunner() async throws {
    let desk = Mutex<JobDesk?>(nil)
    let lab = Lab { input, continuation in
      // The model reports done, then its turn ends.
      if let desk = desk.withLock({ $0 }) {
        _ = try? desk.change { board throws(JobBoard.Failure) in try board.finish("t1", step: "Replied") }
      }
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    desk.withLock { $0 = lab.desk }
    let runner = lab.runner()
    try await runner.start(try lab.spec())
    await Self.until("it left") { runner.running.isEmpty }
    #expect(lab.state(1) == .done)
  }

  @Test func aTaskWhoseDoneCardLeftBeforeItsTurnEndedStillEnds() async throws {
    let desk = Mutex<JobDesk?>(nil)
    let lab = Lab { _, continuation in
      // The model reports done, the card leaves, then the turn ends.
      if let desk = desk.withLock({ $0 }) {
        _ = try? desk.change { board throws(JobBoard.Failure) in try board.finish("t1", step: "Replied") }
        desk.remove(1)
      }
      continuation.yield(.done(.completed))
      continuation.finish()
    }
    desk.withLock { $0 = lab.desk }
    let runner = lab.runner()
    try await runner.start(try lab.spec())
    await Self.until("it left") { runner.running.isEmpty }
  }

  @Test func aChangeWhileATurnRunsWakesTheTaskAfter() async throws {
    let turns = Mutex<[AsyncStream<BrainEvent>.Continuation]>([])
    let lab = Lab { _, continuation in turns.withLock { $0.append(continuation) } }
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await Self.until("the first turn") { turns.withLock { $0.count } == 1 }
    // The app settles while the turn still runs.
    await runner.session(spec.id)?.wake()
    let first = try #require(turns.withLock { $0.first })
    first.yield(.done(.completed))
    first.finish()
    await Self.until("the kept wake") { lab.brain(spec.id)?.inputs.count == 2 }
    #expect(lab.brain(spec.id)?.inputs.last?.text.contains("changed") == true)
  }

  @Test func aCardsStopHaltsAtOnceThenEndsTheSession() async throws {
    let lab = Lab { _, _ in }
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    let stop = try #require(await runner.session(spec.id)?.stop)
    runner.halt(spec.id)
    #expect(stop.halted == .stopped)
    await Self.until("it left") { runner.running.isEmpty }
  }

  @Test func haltingEveryTaskStopsTheirStepsAtOnce() async throws {
    let lab = Lab { _, _ in }
    let runner = lab.runner()
    let one = try lab.spec()
    let two = try lab.spec()
    try await runner.start(one)
    try await runner.start(two)
    let stops = [await runner.session(one.id)?.stop, await runner.session(two.id)?.stop]
    runner.haltAll()
    #expect(stops.allSatisfy { $0?.halted == .stopped })
    await runner.endAll()
  }

  @Test func aFailedTurnFailsTheTask() async throws {
    let lab = Lab { _, continuation in
      continuation.yield(.done(.failed("Claude Code isn't signed in")))
      continuation.finish()
    }
    let runner = lab.runner()
    try await runner.start(try lab.spec())
    await Self.until("failed") { lab.state(1) == .failed }
    await Self.until("it left") { runner.running.isEmpty }
  }

  @Test func aTaskWokenTooOftenFails() async throws {
    let lab = Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    for _ in 0..<JobSession.wakeLimit {
      await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
      await Self.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
      await runner.session(spec.id)?.wake()
    }
    await Self.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    await Self.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    await runner.session(spec.id)?.wake()
    await Self.until("failed") { lab.state(spec.id) == .failed }
    await Self.until("it left") { runner.running.isEmpty }
  }

  @Test func theOwnersInputPausesEveryTask() async throws {
    let lab = Lab { _, _ in }
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    let pauses = TaskPauses()
    let stop = try #require(await runner.session(spec.id)?.stop)
    pauses.add(spec.id, stop)
    let ticket = stop.begin()
    pauses.input()
    stop.end(ticket)
    #expect(stop.halted == .userTookOver)
    // Another controller with the same id (a new task after sleep) isn't removed in its place.
    pauses.remove(spec.id, StopController())
    stop.resume()
    let kept = stop.begin()
    pauses.input()
    stop.end(kept)
    #expect(stop.halted == .userTookOver)
    // Gone from the pauses once its session ends.
    pauses.remove(spec.id, stop)
    stop.resume()
    let next = stop.begin()
    pauses.input()
    stop.end(next)
    #expect(stop.halted == nil)
  }

  @Test func theTurnNoteNamesHighUsage() {
    let usage = TaskUsage()
    #expect(usage.line == nil)
    #expect(!usage.note(PlanUsage(status: .allowed, windows: [UsageWindow(minutes: 300, used: 0.4)]), maker: "Claude"))
    #expect(usage.line == nil)
    #expect(usage.note(PlanUsage(status: .allowed, windows: [UsageWindow(minutes: 300, used: 0.85)]), maker: "Claude"))
    #expect(usage.line?.contains("85 %") == true)
    #expect(usage.line?.contains("Claude limit") == true)
    // Another plan has a count of its own, and doesn't start this one's again.
    #expect(!usage.note(PlanUsage(status: .allowed, windows: [UsageWindow(minutes: 300, used: 0.1)]), maker: "Other"))
    #expect(!usage.note(PlanUsage(status: .warning), maker: "Claude"))
    #expect(usage.line?.contains("85 %") == true)
  }

  @Test func usageIsToldOnceWhenItIsHigh() {
    var watch = UsageWatch()
    let low = watch.note(PlanUsage(status: .allowed, windows: [UsageWindow(minutes: 300, used: 0.5)]))
    let high = watch.note(PlanUsage(status: .allowed, windows: [UsageWindow(minutes: 300, used: 0.82)]))
    let again = watch.note(PlanUsage(status: .warning, windows: [UsageWindow(minutes: 300, used: 0.9)]))
    #expect(!low && high && !again)
    #expect(watch.highest == 0.9)
    var warned = UsageWatch()
    let warning = warned.note(PlanUsage(status: .warning))
    #expect(warning)
  }
}

@Suite struct WatchedPictureTests {
  @Test func aCursorBlinkingBetweenTwoLooksIsNoChange() {
    let off = [UInt8](repeating: 10, count: 4)
    let on = [UInt8](repeating: 200, count: 4)
    let new = [UInt8](repeating: 90, count: 4)
    #expect(!JobWatcher.changed(on, since: []))
    #expect(JobWatcher.changed(on, since: [off]))
    #expect(!JobWatcher.changed(off, since: [off, on]))
    #expect(JobWatcher.changed(new, since: [off, on]))
  }
}

@Suite struct ChangeSettlerTests {
  @Test func aTaskIsWokenOnceChangesStopForTwoSeconds() {
    let start = ContinuousClock.now
    var settler = ChangeSettler()
    #expect(!settler.due(now: start + .seconds(10)))
    settler.changed(at: start)
    settler.changed(at: start + .seconds(1))
    #expect(!settler.due(now: start + .seconds(2)))
    #expect(settler.due(now: start + .seconds(3)))
    settler.fired()
    #expect(!settler.due(now: start + .seconds(30)))
  }
}

/// The conductor's side (plan 30): `task start` starts a session, `tell` passes the owner's own words, `stop` ends it.
@Suite(.timeLimit(.minutes(1)))
struct ConductorTaskTests {
  @Test func startingATaskStartsItsSession() async {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let rig = HostRig(answer: .confirmed, recentWords: "review the PR in Code", jobs: lab.desk, runner: runner)
    let started = await rig.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    #expect(started.firstText?.contains("runs on its own") == true)
    #expect(runner.running == [1])
    await JobRunnerTests.until("the first turn") { lab.brain(1)?.inputs.count == 1 }
    #expect(lab.brain(1)?.inputs.first?.text.contains("review the PR in Code") == true)
  }

  @Test func tellPassesTheOwnersOwnWords() async throws {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let rig = HostRig(
      answer: .confirmed, jobs: lab.desk, runner: runner, latestWords: "tell it to keep the old name")
    _ = await rig.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    await JobRunnerTests.until("the first turn") { lab.brain(1)?.inputs.count == 1 }
    let told = await rig.call("task", ["action": "tell", "id": "t1"])
    #expect(told.isError == false)
    #expect(lab.brain(1)?.steers.first?.text.contains("tell it to keep the old name") == true)
    let unknown = await rig.call("task", ["action": "tell", "id": "t9"])
    #expect(unknown.isError)
  }

  @Test func stoppingATaskEndsItsSession() async {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let rig = HostRig(answer: .confirmed, jobs: lab.desk, runner: runner)
    _ = await rig.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    let stopped = await rig.call("task", ["action": "stop", "id": "t1"])
    #expect(stopped.isError == false)
    #expect(runner.running.isEmpty)
    #expect(lab.state(1) == .stopped)
  }

  @Test func theConductorsDoneEndsTheSession() async {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let rig = HostRig(answer: .confirmed, jobs: lab.desk, runner: runner)
    _ = await rig.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    let done = await rig.call("task", ["action": "done", "id": "t1"])
    #expect(done.isError == false)
    #expect(runner.running.isEmpty)
  }

  @Test func aTaskThatCantStartIsMarkedOnItsCard() async {
    let runner = JobRunner { _, _ in throw BrainFailure("Claude Code isn't signed in") }
    let desk = JobDesk()
    let rig = HostRig(answer: .confirmed, jobs: desk, runner: runner)
    let result = await rig.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    #expect(result.firstText?.hasPrefix("unavailable") == true)
    #expect(desk.current.job(id: 1)?.state == .failed)
    #expect(desk.current.job(id: 1)?.step == "Didn't start")
  }

  @Test func aFourthTaskIsRefusedBeforeItReachesTheBoard() async {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let rig = HostRig(answer: .confirmed, jobs: lab.desk, runner: runner)
    for number in 1...3 {
      _ = await rig.call("task", ["action": "start", "title": .string("Task \(number)"), "app": "Code"])
    }
    let fourth = await rig.call("task", ["action": "start", "title": "Task 4", "app": "Code"])
    #expect(fourth.firstText?.hasPrefix("busy") == true)
    #expect(lab.desk.current.jobs.count == 3)
  }
}
