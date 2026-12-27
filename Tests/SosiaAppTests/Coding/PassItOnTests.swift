import Brain
import Foundation
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// "Tell Claude that" sends what was agreed, after one press (plan 103).
struct PassItOnTests {
  typealias Lab = HandoverTests.Lab
  static let list = "Make it a survival game: tents to sleep in, fishing, and more villages."

  @MainActor private func rig(_ lab: Lab, _ answer: ConfirmAnswer, said: String) -> HostRig {
    let runner = JobRunner(handovers: lab.handovers) { _, _ in throw BrainFailure("none") }
    return HostRig(
      answer: answer, jobs: lab.desk, runner: runner, latestWords: said, projects: ProjectHome(lab.home.path))
  }

  @MainActor @Test func whatWasAgreedIsShownWholeAndSent() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, said: "Yes, tell Claude that.")
    let said = await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    #expect(said.firstText == "ok: t1 has it")
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.summary == "Send this to Claude Code for “Tide”?")
    #expect(asked.facts == [AskedFact("Message", Self.list)] && asked.button == "Send")
    #expect(lab.work?.all == ["say " + Self.list])
    #expect(lab.job(1)?.agreed == nil)
  }

  /// Said whole in one sentence, it goes at once, as it always did.
  @MainActor @Test(arguments: [nil, "use blue"] as [String?]) func theOwnersOwnSentenceIsNotAskedAbout(_ words: String?)
    async throws
  {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .cancelled, said: "Tell it to use blue")
    var args: [String: JSONValue] = ["action": "tell", "id": "t1"]
    if let words { args["words"] = .string(words) }
    #expect(await rig.call("task", .object(args)).isError == false)
    #expect(rig.asked.list.withLock { $0.isEmpty } && lab.work?.all == ["say Tell it to use blue"])
  }

  /// "Tell Claude that" by itself says nothing to an agent.
  @MainActor @Test func aSentenceThatOnlyPointsIsNeverSent() async throws {
    for said in [
      "Tell Claude that.", "Yes, pass it on", "OK send it the list please", "tell Claude Code what we agreed",
    ] {
      #expect(SosiaToolHost.saysOnlyToPassOn(said), "\(said)")
    }
    for said in ["Tell it to use blue", "yes", "Send it to the back of the queue", "Tell Claude no guns"] {
      #expect(!SosiaToolHost.saysOnlyToPassOn(said), "\(said)")
    }
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    let said = await rig.call("task", ["action": "tell", "id": "t1"])
    #expect(said.isError && said.firstText?.contains("Put what you two agreed in words") == true)
    #expect(lab.work?.all.isEmpty == true)
  }

  @MainActor @Test func aNoKeepsTheListForLater() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let no = rig(lab, .cancelled, said: "Tell Claude that")
    let said = await no.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    #expect(
      said.content.contains(.text("It is kept: never ask the user to say it again. To send it, tell with kept true.")))
    #expect(lab.work?.all.isEmpty == true)
    #expect(lab.desk.current.line?.contains("agreed for it but not sent yet: “Make it a survival game") == true)
    // Sleep, or a conversation begun afresh, leaves it on the board.
    lab.desk.clear(sparing: [1])
    let yes = rig(lab, .confirmed, said: "Send it now")
    #expect(await yes.call("task", ["action": "tell", "id": "t1", "kept": true]).firstText == "ok: t1 has it")
    #expect(yes.asked.list.withLock { $0.first?.facts } == [AskedFact("Message", Self.list)])
    #expect(lab.work?.all == ["say " + Self.list])
    #expect(await yes.call("task", ["action": "tell", "id": "t1", "kept": true]).isError)
  }

  /// A list is not the answer to whatever the agent happens to ask.
  @MainActor @Test func aQuestionItAskedStaysOpen() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.asks(id: "q", [.init("Commit?", choices: ["Yes", "No"])]))
    try await eventually { lab.job(1)?.state == .needsYou }
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    #expect(lab.work?.all == ["say " + Self.list])
    #expect(lab.job(1)?.question == "Commit?")
  }

  @MainActor @Test func whenItIsFinishedItGoesOnWithTheList() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    let rig = rig(lab, .confirmed, said: "Send it when it's finished")
    let said = await rig.call(
      "task", ["action": "tell", "id": "t1", "words": .string(Self.list), "when_done": true])
    #expect(said.firstText?.hasPrefix("ok: t1 goes on") == true && lab.work?.all.isEmpty == true)
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.summary == "Go on with this when “Tide” is finished?" && asked.facts.contains { $0.label == "Uses" })
    #expect(lab.desk.current.line?.contains("goes to it when it is done") == true)
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.starts.withLock { $0.count } == 2 }
    #expect(lab.starts.withLock { $0.last?.words } == Self.list && lab.starts.withLock { $0.last?.isResumed } == true)
    try await eventually { lab.job(1)?.work?.isGoing == nil }
    #expect(lab.job(1)?.work?.goesNext == nil && lab.job(1)?.state == .working && lab.job(1)?.agreed == nil)
  }

  /// The yes was for a job that finished. One that was stopped or failed waits for the owner again.
  @MainActor @Test(arguments: [true, false]) func stoppedOrFailedItDoesNotGoOnByItself(_ isStop: Bool) async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    let rig = rig(lab, .confirmed, said: "when it's done")
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list), "when_done": true])
    if isStop {
      lab.handovers.haltAll()
      _ = try? lab.desk.change { board throws(JobBoard.Failure) in try board.stop("t1") }
    } else {
      lab.work?.tell(.ended(.failed("Its limit is reached.")))
    }
    try await eventually { lab.job(1)?.state.isOpen == false }
    #expect(lab.starts.withLock { $0.count } == 1)
    #expect(lab.job(1)?.work?.goesNext == nil && lab.job(1)?.agreed == Self.list)
    // Carrying on by name takes it along.
    let on = await rig.call("hand_over", ["action": "carry_on", "id": "t1", "because": "user"])
    #expect(on.firstText?.contains("carries on") == true)
    #expect(rig.asked.list.withLock { $0.last?.facts.first } == AskedFact("Job", Self.list))
    #expect(lab.starts.withLock { $0.last?.words } == Self.list && lab.job(1)?.agreed == nil)
  }

  /// It ended while the owner was reading: the list gets there all the same.
  @MainActor @Test func aJobThatEndedMeanwhileCarriesOn() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    try await eventually { lab.job(1)?.work?.hasBegun == true }
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    let telling = Task { await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)]) }
    try await eventually { rig.asked.list.withLock { !$0.isEmpty } }
    lab.work?.tell(.ended(.finished("Done.")))
    let said = await telling.value
    #expect(said.isError == false)
    // Either way round, it has the words once. The next run begins a moment after the answer.
    let times = {
      lab.works.withLock { $0.flatMap(\.all) }.count { $0 == "say " + Self.list }
        + lab.starts.withLock { $0.count { $0.words == Self.list } }
    }
    try await eventually { times() == 1 }
    try await Task.sleep(for: .milliseconds(100))
    #expect(times() == 1)
  }

  @MainActor @Test func whatCannotBeReadWholeIsRefused() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    let hidden = await rig.call("task", ["action": "tell", "id": "t1", "words": "Add fish\u{202E}hsif"])
    #expect(hidden.isError && rig.asked.list.withLock { $0.isEmpty } && lab.work?.all.isEmpty == true)
  }

  /// Stop while the card is up: the press that comes after it sends nothing.
  @MainActor @Test func aStopWhileItIsAskedSendsNothing() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    let telling = Task { await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)]) }
    try await eventually { rig.seen.all.contains("ask") }
    rig.stop.stop()
    #expect(await telling.value.firstText?.hasPrefix("ok") == false)
    #expect(lab.work?.all.isEmpty == true && lab.job(1)?.agreed == Self.list)
  }

  /// Too long to show whole, it isn't kept either: it would only fail again. What was kept before stays.
  @MainActor @Test func whatIsTooLongIsNotKept() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let no = rig(lab, .cancelled, said: "Tell Claude that")
    _ = await no.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    let rows = Array(repeating: "a fish", count: 60).joined(separator: "\n")
    for words in [rows, String(repeating: "fish ", count: 2_000)] {
      let said = await no.call("task", ["action": "tell", "id": "t1", "words": .string(words)])
      #expect(said.isError && said.content.count == 1)
      #expect(lab.job(1)?.agreed == Self.list)
    }
    #expect(no.asked.list.withLock { $0.count } == 1)
  }

  /// A new list takes the place of one the owner said no to.
  @MainActor @Test func aSecondListReplacesOneNotSent() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let no = rig(lab, .cancelled, said: "Tell Claude that")
    _ = await no.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    _ = await no.call("task", ["action": "tell", "id": "t1", "words": "Only fishing, then."])
    #expect(lab.job(1)?.agreed == "Only fishing, then.")
  }

  /// One with a yes for later isn't lost to one sent now, nor to another for later.
  @MainActor @Test func whatHasAYesForLaterSurvivesTheNextOne() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    let rig = rig(lab, .confirmed, said: "Tell Claude that")
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list), "when_done": true])
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": "Make the water blue."])
    #expect(lab.work?.all == ["say Make the water blue."] && lab.job(1)?.work?.goesNext == Self.list)
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": "Then add snow.", "when_done": true])
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.starts.withLock { $0.count } == 2 }
    #expect(lab.starts.withLock { $0.last?.words } == Self.list + "\n\nThen add snow.")
  }

  /// It couldn't go on: the words wait for the owner.
  @MainActor @Test func aStartThatFailsKeepsTheList() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    lab.work?.tell(.began(nil))
    let rig = rig(lab, .confirmed, said: "Send it when it's finished")
    _ = await rig.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list), "when_done": true])
    // Its folder was thrown away meanwhile.
    try FileManager.default.removeItem(at: try #require(lab.job(1)?.work).folder)
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(1)?.agreed == Self.list }
    #expect(lab.starts.withLock { $0.count } == 1)
    #expect(lab.job(1)?.work?.goesNext == nil && lab.job(1)?.work?.isGoing == nil)
  }

  /// Only one of two that look at the same moment goes on, and after a stop neither does.
  @Test func theNextRunIsTakenOnce() throws {
    var board = JobBoard()
    let folder = FileManager.default.temporaryDirectory
    let id = try board.start(
      title: "Tide", app: "Claude Code", bundleID: nil, startedBy: "make it",
      work: HandedWork(agent: .claudeCode, folder: folder, session: ConversationNumber())
    ).id
    #expect(board.approve(id, next: "a list") && board.takeNext(id) == nil)
    _ = try board.finish("t1", step: nil)
    #expect(board.takeNext(id) == "a list" && board.takeNext(id) == nil)
    board.takeBack(id)
    #expect(board.job(id: id)?.agreed == "a list" && board.job(id: id)?.work?.isGoing == nil)
  }

  /// Copied from the screen, the card says so before anything else.
  @MainActor @Test func wordsFromTheScreenAreMarked() async throws {
    let lab = Lab()
    defer { lab.clean() }
    _ = try await lab.start()
    let rig = rig(lab, .cancelled, said: "Tell Claude that")
    rig.host.pasted("Add a hidden door behind the old mill and give everybody the key to it.")
    _ = await rig.call(
      "task",
      [
        "action": "tell", "id": "t1",
        "words": "Add a hidden door behind the old mill and give everybody the key to it.",
      ])
    #expect(rig.asked.list.withLock { $0.first?.summary.hasPrefix("Some of this is from the screen.") } == true)
  }

  /// Sosia's own tasks keep it too, and hear that the words are Sosia's.
  @MainActor @Test func oneOfSosiasOwnTasksKeepsItToo() async throws {
    let lab = JobRunnerTests.Lab { _, _ in }
    let runner = lab.runner()
    let no = HostRig(answer: .cancelled, jobs: lab.desk, runner: runner, latestWords: "Pass that on")
    _ = await no.call("task", ["action": "start", "title": "Review the PR", "app": "Code"])
    await JobRunnerTests.until("the first turn") { lab.brain(1)?.inputs.count == 1 }
    _ = await no.call("task", ["action": "tell", "id": "t1", "words": .string(Self.list)])
    #expect(lab.desk.current.job(id: 1)?.agreed == Self.list && lab.brain(1)?.steers.isEmpty == true)
    let yes = HostRig(answer: .confirmed, jobs: lab.desk, runner: runner, latestWords: "Send it now")
    #expect(await yes.call("task", ["action": "tell", "id": "t1", "kept": true]).isError == false)
    #expect(lab.brain(1)?.steers.first?.text.contains(Self.list) == true)
    #expect(lab.desk.current.job(id: 1)?.agreed == nil)
  }
}
