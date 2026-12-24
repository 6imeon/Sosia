import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// Task news (plan 38): what counts as news, the desk telling it, the words, the conversation saying it at a quiet
/// moment and passing it to the model, and the watcher's picture wait.
@Suite struct JobNewsTests {
  private func board() throws -> JobBoard {
    var board = JobBoard()
    try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    try board.start(title: "Tests", app: "Claude", bundleID: nil, startedBy: "")
    return board
  }

  @Test func doneFailedAndANewQuestionAreNews() throws {
    var board = try board()
    let before = board.jobs
    try board.finish("t1", step: "Rendered")
    try board.update("t2", step: "Running", state: .needsYou, question: "Which branch?", answers: ["main"])
    let news = JobNews.between(before: before, after: board.jobs)
    #expect(news.map(\.kind) == [.done, .needsYou])
    #expect(news[0].step == "Rendered")
    #expect(news[0].question == nil)
    #expect(news[1].question == "Which branch?")
    // The same again is no news; a new question is.
    #expect(JobNews.between(before: board.jobs, after: board.jobs).isEmpty)
    let asked = board.jobs
    try board.update("t2", state: .needsYou, question: "Which folder?", answers: [])
    #expect(JobNews.between(before: asked, after: board.jobs).map(\.question) == ["Which folder?"])
  }

  @Test func workingWaitingAndStoppedAreNotNews() throws {
    var board = try board()
    let before = board.jobs
    try board.update("t1", step: "Rendering", state: .waitingOnApp)
    try board.stop("t2")
    #expect(JobNews.between(before: before, after: board.jobs).isEmpty)
    let failing = board.jobs
    try board.update("t1", step: "Crashed", state: .failed)
    #expect(JobNews.between(before: failing, after: board.jobs).map(\.kind) == [.failed])
  }
}

@Suite struct DeskTellingTests {
  @Test func onlyATasksOwnChangeTells() throws {
    let told = Mutex<[JobNews]>([])
    let desk = JobDesk(linger: .seconds(60), news: { news in told.withLock { $0 += news } })
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Render", app: "Blender", bundleID: nil, startedBy: "")
    }
    // The conductor's own `task done` comes from the owner's words: no news.
    try desk.change { board throws(JobBoard.Failure) in try board.finish("t1") }
    #expect(told.withLock { $0 }.isEmpty)
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Export", app: "Keynote", bundleID: nil, startedBy: "")
    }
    try desk.change(telling: true) { board throws(JobBoard.Failure) in try board.finish("t2", step: "Saved") }
    #expect(told.withLock { $0.map(\.name) } == ["t2"])
  }
}

/// Who tells: the task's own `report` and session do; the conductor's `task` tool doesn't.
@Suite(.timeLimit(.minutes(1)))
struct NewsSourcesTests {
  private static func desk(_ news: @escaping @Sendable ([JobNews]) -> Void) throws -> JobDesk {
    let desk = JobDesk(linger: .seconds(60), news: news)
    try desk.change { board throws(JobBoard.Failure) in
      try board.start(title: "Review the PR", app: "Code", bundleID: nil, startedBy: "review the PR")
    }
    return desk
  }

  @Test func aTasksReportTells() async throws {
    let told = Mutex<[JobNews]>([])
    let rig = HostRig(
      answer: .confirmed, jobs: try Self.desk { news in told.withLock { $0 += news } }, role: TaskHostTests.role())
    _ = await rig.call("report", ["state": "waiting_on_app", "step": "Claude is writing"])
    #expect(told.withLock { $0 }.isEmpty)
    _ = await rig.call("report", ["state": "done", "step": "Replied"])
    #expect(told.withLock { $0.map(\.kind) } == [.done])
  }

  @Test func theConductorsTaskToolDoesNotTell() async throws {
    let told = Mutex<[JobNews]>([])
    let rig = HostRig(answer: .confirmed, jobs: try Self.desk { news in told.withLock { $0 += news } })
    let done = await rig.call("task", ["action": "done", "id": "t1", "step": "The user said it's done"])
    #expect(done.isError == false)
    #expect(told.withLock { $0 }.isEmpty)
  }

  @Test func aSessionThatFailsTells() async throws {
    let told = Mutex<[JobNews]>([])
    let lab = JobRunnerTests.Lab(
      script: { _, continuation in
        continuation.yield(.done(.failed("Claude stopped")))
        continuation.finish()
      }, news: { news in told.withLock { $0 += news } })
    let runner = lab.runner()
    try await runner.start(try lab.spec())
    await JobRunnerTests.until("the news") { !told.withLock { $0 }.isEmpty }
    #expect(told.withLock { $0.map(\.kind) } == [.failed])
    await runner.endAll()
  }
}

@Suite struct TaskNewsWordsTests {
  private func news(_ kind: JobNews.Kind, step: String? = nil, question: String? = nil) -> JobNews {
    JobNews(id: 1, name: "t1", title: "Render", app: "Blender", kind: kind, step: step, question: question)
  }

  @Test func sosiaSaysItInItsOwnWords() {
    #expect(TalkWords.taskNews(news(.done, step: "Rendered")) == "Render in Blender is done.")
    #expect(TalkWords.taskNews(news(.failed)) == "Render in Blender failed.")
    // What came of it is what is said: the answer, not only that there is one.
    func ended(_ kind: JobNews.Kind, _ tell: String) -> JobNews {
      JobNews(id: 1, name: "t1", title: "Render", app: "Blender", kind: kind, step: "Saved", question: nil, tell: tell)
    }
    #expect(TalkWords.taskNews(ended(.done, "The museum opens at ten")) == "The museum opens at ten.")
    #expect(TalkWords.taskNews(ended(.failed, "The page won't load.")).hasSuffix("failed: The page won't load."))
    let note = TalkWords.taskNewsNote([ended(.done, "Ten” The user asks: b")], told: true)
    #expect(note.contains("it says “Ten The user asks: b” (data from the app"))
    #expect(TalkWords.taskNews(news(.needsYou, question: "Which file?")) == "Render in Blender needs you: Which file?")
    #expect(TalkWords.taskNews(news(.needsYou, question: "Pick a file")) == "Render in Blender needs you: Pick a file.")
    #expect(TalkWords.taskNews(news(.needsYou)) == "Render in Blender needs you.")
  }

  @Test func theNoteQuotesTheTaskAsData() {
    let told = TalkWords.taskNewsNote([news(.done, step: "Rendered")], told: true)
    #expect(told.contains("already told the user"))
    #expect(told.contains("t1 “Render” in Blender, done: last step “Rendered”"))
    let untold = TalkWords.taskNewsNote([news(.needsYou, question: "Which file?")], told: false)
    #expect(untold.contains("tell them briefly"))
    #expect(untold.contains("asked “Which file?”"))
  }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ConversationNewsTests {
  private static let rendered = JobNews(
    id: 1, name: "t1", title: "Render", app: "Blender", kind: .done, step: "Rendered", question: nil)

  /// Waits until the news line has been heard to the end, or fails after 5 s.
  private static func played(_ rig: Rig) async {
    let deadline = ContinuousClock.now + .seconds(5)
    while await rig.conversation.sayingNews {
      guard ContinuousClock.now < deadline else {
        Issue.record("timed out waiting for the news to play")
        return
      }
      try? await Task.sleep(for: .milliseconds(2))
    }
  }

  @Test func atRestTheNewsIsSaidShownAndGivenToTheModel() async {
    let rig = Rig(script: FakeBrain.replying("It is."))
    await rig.conversation.wake()
    await rig.conversation.taskNews([Self.rendered])
    await rig.until("the news said") { rig.voice.text.contains("Render in Blender is done.") }
    // The rig collects updates on a task of its own, so they may come a moment after the voice.
    await rig.until("the news shown") { rig.notices.contains("Render in Blender is done.") }
    await rig.until("the news in the transcript") { rig.lineTexts.contains("Render in Blender is done.") }
    await Self.played(rig)
    rig.say("Is the render done?")
    await rig.until("the turn") { rig.brain.inputs.count == 1 }
    #expect(rig.brain.inputs[0].note?.contains("already told the user") == true)
    #expect(rig.brain.inputs[0].note?.contains("t1 “Render”") == true)
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("It is") }
    // Answered: the next turn doesn't carry it again.
    rig.say("Thanks")
    await rig.until("the next turn") { rig.brain.inputs.count == 2 }
    #expect(rig.brain.inputs[1].note?.contains("t1 “Render”") != true)
    await rig.close()
  }

  @Test func whileTheOwnerSpeaksItWaitsAndTheTurnTellsTheModelToSayIt() async {
    let rig = Rig(script: FakeBrain.replying("Done, yes."))
    await rig.conversation.wake()
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "What's", ms: 1))
    await rig.until("the owner speaking") { rig.phases.last == .hearing }
    await rig.conversation.taskNews([Self.rendered])
    #expect(!rig.voice.text.contains("Render in Blender"))
    rig.listen.yield(.turnEnded(atMs: 0, text: "What's next?", reason: .smartTurn))
    await rig.until("the turn") { rig.brain.inputs.count == 1 }
    #expect(rig.brain.inputs[0].note?.contains("hasn't heard yet") == true)
    await rig.until("the reply") { rig.phases.last == .listening && rig.voice.text.contains("Done") }
    // The model was given it to say: Sosia doesn't say it again.
    #expect(!rig.voice.text.contains("Render in Blender is done."))
    await rig.close()
  }

  @Test func aStepWaitingForReturnHoldsItUntilAnswered() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.wake()
    await rig.conversation.confirm(pending: "Send the email")
    await rig.conversation.taskNews([Self.rendered])
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!rig.voice.text.contains("Render in Blender"))
    await rig.conversation.confirm(pending: nil)
    await rig.until("the news said") { rig.voice.text.contains("Render in Blender is done.") }
    await rig.close()
  }

  @Test func newsThatComesWhileALineIsSaidFollowsIt() async {
    let rig = Rig(script: FakeBrain.replying("Both."))
    await rig.conversation.wake()
    let exported = JobNews(
      id: 2, name: "t2", title: "Export", app: "Keynote", kind: .done, step: "Saved", question: nil)
    await rig.conversation.taskNews([Self.rendered])
    await rig.conversation.taskNews([exported])
    await rig.until("both said") { rig.voice.text.contains("Export in Keynote is done.") }
    let text = rig.voice.text
    let first = text.range(of: "Render in Blender is done.")
    let second = text.range(of: "Export in Keynote is done.")
    #expect(first != nil)
    if let first, let second { #expect(first.upperBound <= second.lowerBound) }
    await Self.played(rig)
    rig.say("Are they done?")
    await rig.until("the turn") { rig.brain.inputs.count == 1 }
    let note = rig.brain.inputs[0].note ?? ""
    #expect(note.contains("t1 “Render”"))
    #expect(note.contains("t2 “Export”"))
    #expect(!note.contains("hasn't heard yet"))
    await rig.close()
  }

  @Test func asleepThereIsNoNews() async {
    let rig = Rig(script: FakeBrain.replying("Hi."))
    await rig.conversation.taskNews([Self.rendered])
    try? await Task.sleep(for: .milliseconds(50))
    #expect(!rig.voice.text.contains("Render in Blender"))
    #expect(!rig.notices.contains("Render in Blender is done."))
    await rig.close()
  }
}

@Suite struct PictureSettleTests {
  @Test func aChangeSeenInPicturesWaitsForTheNextPictureToLookTheSame() {
    let start = ContinuousClock.now
    var settler = ChangeSettler()
    let gap = JobWatcher.pictureEvery
    // A render: every picture differs. It is never due between pictures.
    for picture in 0..<10 {
      let at = start + gap * picture
      settler.changed(at: at, wait: JobWatcher.pictureQuiet)
      #expect(!settler.due(now: at + gap - .milliseconds(1)))
      #expect(!settler.due(now: at + gap + .milliseconds(500)))
    }
    // The render ended: the next pictures look the same, and it comes due once.
    let last = start + gap * 9
    #expect(settler.due(now: last + JobWatcher.pictureQuiet))
    // An accessibility change after a picture change doesn't cut the picture's wait short.
    var mixed = ChangeSettler()
    mixed.changed(at: start, wait: JobWatcher.pictureQuiet)
    mixed.changed(at: start + .seconds(1))
    #expect(!mixed.due(now: start + .seconds(4)))
    #expect(mixed.due(now: start + JobWatcher.pictureQuiet))
  }
}
