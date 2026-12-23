import Brain
import Foundation
import Overlay
import Synchronization
import Testing

@testable import SosiaApp

/// Records an issue unless `body` throws `expected`.
func fails(
  _ expected: JobBoard.Failure, sourceLocation: SourceLocation = #_sourceLocation,
  _ body: () throws(JobBoard.Failure) -> Void
) {
  do {
    try body()
    Issue.record("expected \(expected)", sourceLocation: sourceLocation)
  } catch {
    #expect(error == expected, sourceLocation: sourceLocation)
  }
}

/// Tasks (plan 29): the board's rules, and the `task` tool.
@Suite struct JobBoardTests {
  private func board(_ count: Int) throws -> JobBoard {
    var board = JobBoard()
    for index in 1...count {
      try board.start(title: "Task \(index)", app: "Claude", bundleID: nil, startedBy: "")
    }
    return board
  }

  @Test func tasksKeepTheOrderTheyStartedIn() throws {
    let board = try board(3)
    #expect(board.jobs.map(\.name) == ["t1", "t2", "t3"])
    #expect(board.jobs.allSatisfy { $0.state == .working })
  }

  @Test func aFullBoardMakesRoomOnlyFromTasksThatAreOver() throws {
    var board = try board(JobBoard.cap)
    fails(.full) { () throws(JobBoard.Failure) in
      _ = try board.start(title: "One more", app: "Claude", bundleID: nil, startedBy: "")
    }
    try board.finish("t2")
    let added = try board.start(title: "One more", app: "Claude", bundleID: nil, startedBy: "")
    #expect(added.name == "t7")
    #expect(board.jobs.map(\.name) == ["t1", "t3", "t4", "t5", "t6", "t7"])
  }

  /// Research that waits is never refused, and takes no task's place (plan 55).
  @Test func whatWaitsFillsNoBoard() throws {
    var board = JobBoard()
    for _ in 0..<20 { try board.start(title: "R", app: "Xcode", bundleID: nil, startedBy: "", queued: true) }
    for _ in 0..<JobBoard.cap { try board.start(title: "T", app: "Claude", bundleID: nil, startedBy: "") }
    fails(.full) { () throws(JobBoard.Failure) in
      _ = try board.start(title: "T", app: "Claude", bundleID: nil, startedBy: "")
    }
  }

  /// A research waiting its turn is open, says so on its card and in the turn's note, and can be stopped (plan 55).
  @Test func aQueuedOneSaysItWaits() throws {
    var board = JobBoard()
    let job = try board.start(title: "Research: a", app: "Xcode", bundleID: nil, startedBy: "", queued: true)
    #expect(job.state.isOpen && job.card.state == .queued)
    #expect(job.card.line == "Starts when another research finishes")
    #expect(board.line == "Tasks: t1 “Research: a” in Xcode, waiting its turn, and starts by itself")
    try board.stop("t1")
    #expect(board.jobs.first?.state == .stopped)
  }

  @Test func needsYouNeedsAQuestion() throws {
    var board = try board(1)
    fails(.needsQuestion) { () throws(JobBoard.Failure) in _ = try board.update("t1", state: .needsYou) }
    fails(.needsQuestion) { () throws(JobBoard.Failure) in _ = try board.update("t1", state: .needsYou, question: "  ")
    }
    let asks = try board.update(
      "t1", state: .needsYou, question: "Tailwind or plain CSS?",
      answers: ["Plain CSS", "Tailwind", "", "Either", "Neither", "Too many"])
    #expect(asks.question == "Tailwind or plain CSS?")
    #expect(asks.answers == ["Plain CSS", "Tailwind", "Either", "Neither"])
    #expect(asks.card.line == "Tailwind or plain CSS?")
    #expect(asks.card.state == .needsYou)
    // A step while it still asks keeps the question; moving on clears it.
    let still = try board.update("t1", step: "Still asking")
    #expect(still.question == "Tailwind or plain CSS?")
    let moved = try board.update("t1", step: "Building", state: .working)
    #expect(moved.question == nil && moved.answers.isEmpty)
    #expect(moved.card.line == "Building")
  }

  @Test func aTaskThatIsOverCanOnlyBeCleared() throws {
    var board = try board(2)
    try board.finish("t1", step: "Built it")
    fails(.over("t1")) { () throws(JobBoard.Failure) in _ = try board.update("t1", step: "More") }
    fails(.unknown("t9")) { () throws(JobBoard.Failure) in _ = try board.update("t9", step: "More") }
    // Stopping one that is over changes nothing.
    let over = try board.stop("t1")
    #expect(over.state == .done)
    let stopped = try board.stop("2")
    #expect(stopped.state == .stopped)
    board.remove(1)
    #expect(board.jobs.map(\.name) == ["t2"])
  }

  @Test func clearingTheDeskTakesEveryTaskAway() throws {
    let desk = JobDesk()
    _ = try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "T", app: "A", bundleID: nil, startedBy: "")
    }
    desk.clear()
    #expect(desk.current.jobs.isEmpty)
  }

  @Test func doneTasksLeaveAfterTheirTickAndTheRestStay() throws {
    let start = ContinuousClock.now
    var board = JobBoard()
    for index in 1...3 { try board.start(title: "T\(index)", app: "A", bundleID: nil, startedBy: "", now: start) }
    try board.finish("t1", now: start)
    try board.stop("t2", now: start)
    try board.update("t3", state: .failed, now: start)
    let early = board.ageOut(now: start + .seconds(2), linger: .seconds(3))
    #expect(!early)
    let later = board.ageOut(now: start + .seconds(3), linger: .seconds(3))
    #expect(later)
    #expect(board.jobs.map(\.name) == ["t2", "t3"])
  }

  @Test func theTurnLineGivesEachTaskItsStateAndStep() throws {
    var board = try board(2)
    try board.update("t1", step: "Running the tests")
    try board.update("t2", state: .needsYou, question: "Add a dark mode?")
    #expect(
      board.line
        == "Tasks: t1 “Task 1” in Claude, working: last step “Running the tests” · t2 “Task 2” in Claude, needs the user: "
        + "asked “Add a dark mode?”")
    #expect(JobBoard().line == nil)
  }

  @Test func longWordsAreCut() throws {
    var board = JobBoard()
    let job = try board.start(
      title: String(repeating: "word ", count: 30), app: "A", bundleID: nil, startedBy: "")
    #expect(job.title.count <= JobBoard.titleLimit)
    #expect(job.title.hasSuffix("…"))
  }

  @Test func theDeskShowsEachChangeAndLetsADoneTaskGo() async throws {
    let shown = ShownBoards()
    let desk = JobDesk(linger: .milliseconds(30)) { desk in shown.add(desk.current) }
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Build", app: "Claude", bundleID: nil, startedBy: "")
    }
    try desk.change { board throws(JobBoard.Failure) in try board.finish("t1") }
    #expect(shown.count == 2)
    let deadline = ContinuousClock.now + .seconds(2)
    while !desk.current.jobs.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    #expect(desk.current.jobs.isEmpty)
    #expect(shown.count == 3)
  }
}

nonisolated final class ShownBoards: Sendable {
  private let boards = Mutex<[JobBoard]>([])
  func add(_ board: JobBoard) { boards.withLock { $0.append(board) } }
  var count: Int { boards.withLock { $0.count } }
}

@MainActor
@Suite struct TaskToolTests {
  @Test func theToolStartsUpdatesAndEndsATask() async {
    let jobs = JobDesk()
    let rig = HostRig(answer: .confirmed, recentWords: "build me a landing page in claude", jobs: jobs)
    let started = await rig.call("task", ["action": "start", "title": "Build the landing page", "app": "Claude"])
    #expect(started.firstText?.hasPrefix("ok: task t1 started") == true)
    #expect(jobs.current.jobs.first?.startedBy == "build me a landing page in claude")

    let asked = await rig.call("task", ["action": "update", "id": "t1", "state": "needs_you"])
    #expect(asked.isError)
    let asks = await rig.call(
      "task",
      ["action": "update", "id": "t1", "state": "needs_you", "question": "Tailwind?", "answers": ["Yes", "No"]])
    #expect(asks.firstText?.contains("needs the user") == true)
    #expect(jobs.current.jobs.first?.answers == ["Yes", "No"])

    let note = await rig.host.newTurn()
    #expect(note?.contains("Tasks: t1 “Build the landing page”") == true)

    let done = await rig.call("task", ["action": "done", "id": "1", "step": "Built and running"])
    #expect(done.firstText == "ok: task t1 is done; its icon ticks, then leaves")
    #expect(await rig.call("task", ["action": "update", "id": "t1", "step": "x"]).isError)
    #expect(await rig.call("task", ["action": "stop", "id": "t5"]).isError)
  }

  @Test func startNeedsATitleAndAnApp() async {
    let rig = HostRig(answer: .confirmed)
    #expect(await rig.call("task", ["action": "start", "title": "Build"]).isError)
    #expect(await rig.call("task", ["action": "start", "app": "Claude"]).isError)
    #expect(await rig.call("task", ["action": "finish", "id": "t1"]).isError)
  }

  @Test func aTaskIsKeptCurrentAfterStopButNoneStarts() async {
    // Tasks change nothing in any app, so like the checklist they may be kept current after Stop. A new one would
    // hold the next session awake, so none starts.
    let jobs = JobDesk()
    let rig = HostRig(answer: .confirmed, jobs: jobs)
    _ = await rig.call("task", ["action": "start", "title": "Build", "app": "Claude"])
    rig.host.halt()
    let late = await rig.call("task", ["action": "start", "title": "Another", "app": "Claude"])
    #expect(late.endsBatch)
    #expect(jobs.current.jobs.count == 1)
    let stopped = await rig.call("task", ["action": "stop", "id": "t1"])
    #expect(stopped.firstText == "ok: task t1 stopped")
  }

  @Test func withRepliesOnScreenTheQuestionIsLeftToTheCard() async {
    let replies = ReplyModeSetting()
    replies.set(.onScreen)
    let rig = HostRig(answer: .confirmed, replies: replies)
    _ = await rig.call("task", ["action": "start", "title": "Build", "app": "Claude"])
    let asks = await rig.call(
      "task", ["action": "update", "id": "t1", "state": "needs_you", "question": "Tailwind?", "answers": ["Yes"]])
    #expect(asks.firstText?.contains("don't repeat the question") == true)
  }

  @Test func aClickedAnswerCountsOnlyWhileTheTaskStillOffersIt() throws {
    var board = JobBoard()
    try board.start(title: "Build", app: "Claude", bundleID: nil, startedBy: "")
    #expect(board.jobs[0].offers("Yes") == false)
    try board.update("t1", state: .needsYou, question: "Which?", answers: ["Yes", "No"])
    #expect(board.jobs[0].offers("Yes"))
    #expect(board.jobs[0].offers("Maybe") == false)
    try board.update("t1", state: .working)
    #expect(board.jobs[0].offers("Yes") == false)
    #expect(
      TalkWords.choseAnswer(task: "t1", title: "Build", answer: "Yes")
        == "On the card for task t1 (“Build”), the user clicked the answer “Yes”.")
  }
}
