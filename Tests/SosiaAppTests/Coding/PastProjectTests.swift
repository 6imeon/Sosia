import Brain
import Foundation
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// Going back to a project from before (plan 89), with a pretend agent.
@Suite(.timeLimit(.minutes(1)))
struct PastProjectTests {
  typealias Lab = HandoverTests.Lab

  /// A job that is done, and its card cleared.
  private func build(
    _ lab: Lab, _ name: String = "Tide", agent: CodeAgent = .codex, number: ConversationNumber = .init()
  ) async throws {
    let job = try await lab.start(name, agent: agent)
    lab.work?.tell(.began(number))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
    lab.handovers.cleared(try #require(lab.job(job.id)))
    lab.desk.remove(job.id)
  }

  @MainActor private func rig(_ lab: Lab, _ answer: ConfirmAnswer = .confirmed) -> HostRig {
    let runner = JobRunner(handovers: lab.handovers) { _, _ in throw BrainFailure("none") }
    return HostRig(answer: answer, jobs: lab.desk, runner: runner, projects: ProjectHome(lab.home.path))
  }

  private func back(_ name: String, _ job: String = "Add a dark mode", agent: String? = nil) -> JSONValue {
    var args: [String: JSONValue] = [
      "action": "carry_on", "name": .string(name), "job": .string(job), "because": "user",
    ]
    if let agent { args["agent"] = .string(agent) }
    return .object(args)
  }

  @MainActor @Test func itGoesOnInTheSameConversation() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let number = ConversationNumber()
    try await build(lab, number: number)
    #expect(await rig(lab, .cancelled).call("hand_over", back("Tide")).firstText?.hasPrefix("ok") != true)
    #expect(lab.desk.current.jobs.isEmpty && lab.starts.withLock { $0.count } == 1)
    let rig = rig(lab)
    #expect(await rig.call("hand_over", back("tide!")).firstText?.hasPrefix("ok:") == true)
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.summary == "Go back to “Tide” with Codex?")
    #expect(asked.facts.contains { $0.label == "Job" && $0.text == "Add a dark mode" })
    #expect(asked.facts.contains { $0.label == "Conversation" && $0.text.hasPrefix("The one it had") })
    #expect(!asked.facts.contains { $0.label == "Note" })
    let start = try #require(lab.starts.withLock { $0.last })
    #expect(start.isResumed && start.session == number && start.words == "Add a dark mode" && start.agent == .codex)
    #expect(lab.desk.current.jobs.map(\.state) == [.working] && lab.desk.current.jobs.first?.title == "Tide")
    // Quit in the middle, it is offered again.
    #expect(HandedRecords(file: lab.file).all.map(\.isOver) == [nil])
  }

  /// The card is still up, so its steps and its count go on.
  @Test func oneOnTheBoardKeepsItsCard() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start()
    lab.work?.tell(.began(nil))
    lab.work?.tell(.tokens(5_000))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
    let project = try #require(lab.handovers.projects(in: lab.home).first)
    #expect(try await lab.handovers.goBack(to: project, with: .claudeCode, words: "More").id == job.id)
    #expect(lab.desk.current.jobs.count == 1 && lab.starts.withLock { $0.last?.tokens } == 5_000)
  }

  /// Another day, with its card long gone (plan 87): the count goes on, and it lists its steps again.
  @Test func anotherDayItCountsOn() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start()
    lab.work?.tell(.began(nil))
    lab.work?.tell(.steps([.init(id: "1", name: "Shape the hills", state: .done)]))
    lab.work?.tell(.tokens(5_000))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
    // With its card still up, what is done isn't counted into the next job.
    let project = try #require(lab.handovers.projects(in: lab.home).first)
    _ = try await lab.handovers.goBack(to: project, with: .claudeCode, words: "More")
    let first = try #require(lab.starts.withLock { $0.last })
    #expect(first.steps.isEmpty && first.wordsToSend.contains("TaskCreate"))
    #expect(lab.job(job.id)?.work?.shown.steps == 0)
    lab.handovers.halt(job.id)
    try lab.desk.change { board throws(JobBoard.Failure) in
      _ = try board.stop(job.name)
      board.remove(job.id)
    }
    let later = try #require(lab.handovers.projects(in: lab.home).first)
    let again = try await lab.handovers.goBack(to: later, with: .claudeCode, words: "Rain, please")
    #expect(again.id != job.id && lab.starts.withLock { $0.last?.tokens } == 5_000)
    #expect(again.work?.shown.used == "5k tokens")
    // Another agent begins a count of its own.
    lab.handovers.halt(again.id)
    _ = try? lab.desk.change { board throws(JobBoard.Failure) in try board.stop(again.name) }
    _ = try await lab.handovers.goBack(to: later, with: .codex, words: "Snow")
    #expect(lab.starts.withLock { $0.last?.tokens } == 0)
  }

  @MainActor @Test func anotherAgentReadsTheProjectFirst() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try await build(lab)
    let rig = rig(lab)
    #expect(await rig.call("hand_over", back("Tide", agent: "Claude Code")).firstText?.hasPrefix("ok:") == true)
    let start = try #require(lab.starts.withLock { $0.last })
    #expect(
      !start.isResumed && start.agent == .claudeCode && start.origin == .earlier && start.words == "Add a dark mode")
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.facts.contains { $0.label == "Conversation" && $0.text.hasPrefix("A new one") })
    // The folder has one note, the new one.
    lab.work?.tell(.began(nil))
    try await eventually { HandedRecords(file: lab.file).all.map(\.agent) == [.claudeCode] }
  }

  /// An agent clears old conversations away: the work goes on in a new one, in the same folder.
  @Test func aConversationThatHasGoneIsBegunAnew() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try await build(lab, agent: .claudeCode)
    let project = try #require(lab.handovers.projects(in: lab.home).first)
    let job = try await lab.handovers.goBack(to: project, with: .claudeCode, words: "More")
    let old = try #require(lab.starts.withLock { $0.last })
    #expect(old.isResumed)
    lab.work?.tell(.ended(.gone))
    try await eventually { lab.starts.withLock { $0.count } == 3 && lab.works.withLock { $0.count } == 3 }
    let start = try #require(lab.starts.withLock { $0.last })
    #expect(!start.isResumed && start.session != old.session && start.words == "More" && start.origin == .earlier)
    #expect(start.folder == old.folder && lab.job(job.id)?.state == .working)
    try await eventually { lab.handovers.owns(start.session.text) }
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
  }

  /// A folder that Sosia never made can be named too. The owner is told, and Sosia keeps no version there.
  @MainActor @Test func aFolderWithoutANoteIsTrustedByAClick() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try ProjectFolder.make(lab.home.appending(path: "Pebble"))
    let rig = rig(lab)
    #expect(await rig.call("hand_over", back("pebbles", agent: "Codex")).firstText?.hasPrefix("ok:") == true)
    let asked = try #require(rig.asked.list.withLock { $0.first })
    #expect(asked.facts.contains { $0.label == "Note" && $0.text.contains("no note") })
    let start = try #require(lab.starts.withLock { $0.last })
    #expect(!start.isResumed && start.origin == .owners && start.folder.lastPathComponent == "Pebble")
    lab.work?.tell(.began(ConversationNumber()))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.desk.current.jobs.first?.state == .done }
    #expect(lab.kept.withLock { $0.isEmpty })
    #expect(HandedRecords(file: lab.file).all.map(\.made) == [nil])
  }

  @MainActor @Test func aNameThatIsntClearIsAskedAbout() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try await build(lab)
    try await build(lab)
    let rig = rig(lab)
    let two = await rig.call("hand_over", back("Tide"))
    #expect(two.isError && two.firstText?.contains("Tide 2") == true && two.firstText?.contains("ask the user") == true)
    let none = await rig.call("hand_over", back("Weather"))
    #expect(none.isError && none.firstText?.contains("None of them") == true)
    #expect(rig.asked.list.withLock { $0.isEmpty })
    // The whole path is one of them.
    let path = lab.home.appending(path: "Tide 2").path
    #expect(await rig.call("hand_over", back(path)).firstText?.hasPrefix("ok:") == true)
    #expect(lab.starts.withLock { $0.last?.folder.lastPathComponent } == "Tide 2")
    // The list can be read while a job is at work.
    let list = await rig.call("hand_over", ["action": "projects", "because": "user"]).firstText
    #expect(list?.contains("built with Codex") == true)
  }

  @Test func onlyPlainFoldersAreProjects() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try await build(lab)
    let files = FileManager.default
    for name in ["Own", ".hidden", "Old.app", "Own\u{202E}er"] {
      try ProjectFolder.make(lab.home.appending(path: name))
    }
    try Data().write(to: lab.home.appending(path: "a file"))
    try files.createSymbolicLink(at: lab.home.appending(path: "Link"), withDestinationURL: lab.home)
    let names = lab.handovers.projects(in: lab.home).map(\.name)
    // "kept" holds this test's own notes.
    #expect(names.first == "Tide" && Set(names) == ["Tide", "Own", "kept"])
    // A path to anywhere else is no project.
    for path in ["/etc", "~/Documents/Tide"] {
      #expect(PastProject.named(path, in: lab.handovers.projects(in: lab.home)).isEmpty)
    }
    // One whose folder has gone isn't offered.
    try files.removeItem(at: lab.home.appending(path: "Tide"))
    #expect(!lab.handovers.projects(in: lab.home).map(\.name).contains("Tide"))
  }

  /// The owner's own repository where one of Sosia's was: nothing is committed there, and the question says so.
  @MainActor @Test func anotherFolderInItsPlaceIsTheOwners() async throws {
    let lab = Lab()
    defer { lab.clean() }
    try await build(lab)
    let project = try #require(lab.handovers.projects(in: lab.home).first)
    #expect(project.isMade)
    // Made before the first goes, so it can't be given the same number.
    let other = lab.home.appending(path: "Other")
    try ProjectFolder.make(other)
    try FileManager.default.removeItem(at: project.folder)
    try FileManager.default.moveItem(at: other, to: project.folder)
    lab.kept.withLock { $0 = [] }
    let rig = rig(lab)
    #expect(await rig.call("hand_over", back("Tide")).firstText?.hasPrefix("ok:") == true)
    #expect(rig.asked.list.withLock { $0.first?.facts.contains { $0.label == "Note" } } == true)
    #expect(lab.starts.withLock { $0.last?.origin } == .owners)
    lab.work?.tell(.began(ConversationNumber()))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.desk.current.jobs.first?.state == .done }
    #expect(lab.kept.withLock { $0.isEmpty })
  }

  /// Codex says so before it begins. Cut off before the new conversation has begun, the latest words still count.
  @MainActor @Test func theLatestWordsOutliveTheirConversation() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start(agent: .codex)
    lab.work?.tell(.began(ConversationNumber()))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
    lab.isGone.withLock { $0 = true }
    let said = await rig(lab).call("hand_over", back("Tide")).firstText
    #expect(said?.contains(Handovers.isAnew) == true)
    #expect(lab.starts.withLock { $0.last?.isResumed } == false && lab.job(job.id)?.card.line == Handovers.isAnew)
    lab.handovers.halt(job.id)
    _ = try? lab.desk.change { board throws(JobBoard.Failure) in try board.stop(job.name) }
    try await lab.handovers.carryOn(job.id)
    #expect(lab.starts.withLock { $0.last?.words } == "Add a dark mode")
    // Cleared before it has begun, it doesn't come back by itself.
    lab.handovers.halt(job.id)
    lab.handovers.cleared(try #require(lab.job(job.id)))
    #expect(HandedRecords(file: lab.file).all.map(\.isOver) == [true])
  }

  /// Carry on, from the card, for a conversation that has gone.
  @Test func carryingOnWithoutWordsSaysWhatToDo() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start(agent: .codex)
    lab.work?.tell(.began(ConversationNumber()))
    lab.work?.tell(.ended(.failed("No.")))
    try await eventually { lab.job(job.id)?.state == .failed }
    lab.isGone.withLock { $0 = true }
    try await lab.handovers.carryOn(job.id)
    #expect(lab.starts.withLock { $0.last?.words } == Handovers.finish)
  }

  /// What the question says is what is done, whatever became of the file.
  @Test func aCardCountsWithoutItsNote() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start(agent: .codex)
    let number = ConversationNumber()
    lab.work?.tell(.began(number))
    lab.work?.tell(.ended(.finished("Done.")))
    try await eventually { lab.job(job.id)?.state == .done }
    try FileManager.default.removeItem(at: lab.file)
    #expect(lab.handovers.projects(in: lab.home).first { $0.name == "Tide" }?.session(for: .codex) == number)
  }

  @Test func clearingACardIsNotUsingIt() async throws {
    let lab = Lab()
    defer { lab.clean() }
    let job = try await lab.start()
    lab.work?.tell(.began(nil))
    try await eventually { !HandedRecords(file: lab.file).all.isEmpty }
    lab.handovers.halt(job.id)
    let used = HandedRecords(file: lab.file).all.first?.used
    lab.handovers.cleared(try #require(lab.job(job.id)))
    #expect(used != nil && HandedRecords(file: lab.file).all.first?.used == used)
  }

  /// A file from before this plan still reads. One the owner deletes is gone at once, and one that can't be read isn't lost.
  @Test func theFileIsTheOwners() throws {
    let lab = Lab()
    defer { lab.clean() }
    let folder = URL(filePath: "/w/Tide/")
    let notes = lab.file.deletingLastPathComponent()
    try ProjectFolder.make(notes)
    let old = #"[{"name":"Tide","folder":"file:///w/Tide/","session":"\#(UUID().uuidString)"}]"#
    try Data(old.utf8).write(to: lab.file)
    let records = HandedRecords(file: lab.file)
    #expect(records.all.first?.work.agent == .original && records.all.first?.isMade == false)
    records.change(folder) { $0.isOver = true }
    #expect(records.all.first?.isOver == true)
    try FileManager.default.removeItem(at: lab.file)
    #expect(records.all.isEmpty)
    try Data("[{ oh".utf8).write(to: lab.file)
    records.keep(HandedRecord(name: "New", HandedWork(agent: .codex, folder: folder, session: ConversationNumber())))
    #expect(records.all.map(\.name) == ["New"])
    let files = try FileManager.default.contentsOfDirectory(at: notes, includingPropertiesForKeys: nil)
    #expect(files.contains { (try? String(contentsOf: $0, encoding: .utf8)) == "[{ oh" })
  }
}
