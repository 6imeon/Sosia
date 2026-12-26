import Brain
import Foundation
import Hands
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// Jobs in a repository of the owner's own (plan 90), with real Git and a pretend agent.
@Suite(.timeLimit(.minutes(1)))
struct OwnersRepositoryTests {
  /// "Pebble", with one file committed as "Mine".
  @MainActor private final class Bench {
    let lab = HandoverTests.Lab()
    var folder: URL { lab.home.appending(path: "Pebble") }

    init() async throws {
      try ProjectFolder.make(folder)
      for words in [["init", "--quiet"], ["config", "user.name", "Me"], ["config", "user.email", "me@localhost"]] {
        try await git(words)
      }
      try write("a.swift", "1")
      try await git(["add", "."])
      try await git(["commit", "--quiet", "-m", "Mine"])
    }

    @discardableResult func git(_ words: [String], in place: URL? = nil) async throws -> String {
      try await ChildRun.run(
        "/usr/bin/git", ["-C", (place ?? folder).path] + words, limit: .seconds(10), isStopped: { false }
      ).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func write(_ name: String, _ words: String, in place: URL? = nil) throws {
      try Data(words.utf8).write(to: (place ?? folder).appending(path: name))
    }

    /// Asks for a job, does it, and gives what the question showed, what the tool said and how it ended.
    func run(
      agent: String = "Codex", commit: Bool = false, uncommitted: String? = nil,
      _ change: (URL) async throws -> Void = { _ in }
    ) async throws -> (facts: [String: String], said: String, tell: String?) {
      let runner = JobRunner(handovers: lab.handovers) { _, _ in throw BrainFailure("none") }
      let rig = HostRig(answer: .confirmed, jobs: lab.desk, runner: runner, projects: ProjectHome(lab.home.path))
      var args: [String: JSONValue] = [
        "action": "carry_on", "name": .string(folder.path), "job": "Make it green, please!", "agent": .string(agent),
        "commit": .bool(commit), "because": "user",
      ]
      if let uncommitted { args["uncommitted"] = .string(uncommitted) }
      let said = await rig.call("hand_over", .object(args)).firstText ?? ""
      let asked = rig.asked.list.withLock { $0.first?.facts ?? [] }
      let facts = Dictionary(asked.map { ($0.label, $0.text) }) { $1 }
      guard said.hasPrefix("ok:"), let start = lab.starts.withLock({ $0.last }) else { return (facts, said, nil) }
      lab.work?.tell(.began(ConversationNumber()))
      try await change(start.folder)
      lab.work?.tell(.ended(.finished("Done.")))
      try await eventually { lab.desk.current.jobs.last?.state == .done }
      return (facts, said, lab.desk.current.jobs.last?.tell)
    }

    /// The note of how the folder was left comes a moment after the end.
    func isNoted(_ standing: Bool) async throws {
      try await eventually {
        HandedRecords(file: lab.file).all.contains { $0.left != nil && ($0.standing != nil) == standing }
      }
    }
  }

  /// Codex says when and under which words, as it goes. Sosia only runs Git for it.
  @MainActor @Test func theAgentsOwnCommits() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    let told = { (count: Int) in
      try await eventually { bench.lab.work?.all.filter { $0.hasPrefix("committed") }.count == count }
      return bench.lab.work?.all.last ?? ""
    }
    let done = try await bench.run(commit: true) { folder in
      try bench.write("a.swift", "22", in: folder)
      bench.lab.work?.tell(.commits(id: "1", "Make the water green\n\nIt was hard to see."))
      #expect(try await told(1) == "committed 1 Committed.")
      try bench.write("b.swift", "2", in: folder)
      bench.lab.work?.tell(.commits(id: "2", "Add a dark mode"))
      #expect(try await told(2) == "committed 2 Committed.")
      bench.lab.work?.tell(.commits(id: "3", "Again"))
      #expect(try await told(3).hasSuffix("nothing new to commit."))
    }
    #expect(done.facts["Commit"] == "Codex says what changed, and Sosia commits it")
    #expect(bench.lab.starts.withLock { $0.last?.words.hasSuffix(Handovers.commitToo) } == true)
    #expect(done.tell == "Codex says: Done. Codex committed it.")
    #expect(try await bench.git(["log", "--format=%s"]) == "Add a dark mode\nMake the water green\nMine")
    // What it left is committed too, and the next time begins from there.
    try await bench.isNoted(true)
    let more = try await bench.run(commit: true) { folder in
      try bench.write("a.swift", "333", in: folder)
      bench.lab.work?.tell(.commits(id: "1", "Make it blue"))
      #expect(try await told(1) == "committed 1 Committed.")
      try bench.write("c.swift", "3", in: folder)
    }
    #expect(more.tell == "Codex says: Done. Codex committed it, and Sosia the rest.")
  }

  /// The owner's folder: nothing is committed there without their word.
  @MainActor @Test func aCommitTheyNeverAskedForIsntMade() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    _ = try await bench.run { folder in
      try bench.write("a.swift", "22", in: folder)
      bench.lab.work?.tell(.commits(id: "1", "Make it green"))
      try await eventually { bench.lab.work?.all.last?.contains("the owner hasn't asked") == true }
    }
    #expect(try await bench.git(["log", "--format=%s"]) == "Mine")
  }

  /// One that made no commit is quoted: what changed, not the steps it took.
  @Test func aCommitSaysWhatChanged() {
    var work = HandedWork(agent: .codex, folder: URL(filePath: "/x"), session: ConversationNumber())
    work.steps = [AgentStep(id: "1", name: "Inspect project", state: .done)]
    let message = { Handovers.message("Pebble", work, $0) }
    #expect(message("The water is **green** now. The app builds.") == "The water is green now\n\nThe app builds.")
    #expect(message("Version 1.2 has a dark mode") == "Version 1.2 has a dark mode")
    #expect(message("Done.") == "Pebble\n\n- Inspect project" && message("") == message("Done."))
    let long = message(String(repeating: "green ", count: 20) + "it is. Yes.").split(separator: "\n")
    #expect(long.count == 2 && long[0].count <= 72 && long[1].hasSuffix("it is. Yes."))
  }

  /// Codex may make no commit itself, as in a conversation from before it could: Sosia does, at the owner's word.
  @MainActor @Test func aCommitAtTheirWord() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    let done = try await bench.run(commit: true) { folder in
      for name in ["a.swift", "b.swift", ".env"] { try bench.write(name, "22", in: folder) }
    }
    #expect(done.facts["Commit"]?.hasSuffix("Sosia commits it") == true && done.facts["Note"] != nil)
    #expect(done.tell == "Codex says: Done. Sosia committed it.")
    #expect(try await bench.git(["log", "--format=%s"]) == "Pebble\nMine")
    // What may hold a key is left where it is.
    #expect(try await bench.git(["status", "--porcelain"]) == "?? .env")
  }

  /// First the change, then "commit that": all that isn't committed is the agent's, so it needs no asking.
  @MainActor @Test func aCommitAfterwards() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    let first = try await bench.run { try bench.write("b.swift", "2", in: $0) }
    #expect(first.facts["Commit"] == nil && first.tell == "Codex says: Done.")
    #expect(try await bench.git(["log", "--format=%s"]) == "Mine")
    try await bench.isNoted(true)
    #expect(try await bench.run(commit: true).tell?.hasSuffix("Sosia committed it.") == true)
    #expect(try await bench.git(["log", "--format=%s"]) == "Pebble\nMine")
  }

  @MainActor @Test func uncommittedWorkIsAskedAbout() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try bench.write("a.swift", "half done")
    for agent in CodeAgent.allCases {
      let asked = try await bench.run(agent: agent.name)
      #expect(asked.said.hasPrefix("ask_first") && asked.facts.isEmpty)
    }
    // Asked for a commit beside their work, Sosia shows what is there and commits that first, as a version of its own.
    let beside = try await bench.run(commit: true, uncommitted: "same_folder") { try bench.write("b", "2", in: $0) }
    #expect(beside.facts["Your work"] == nil && beside.facts["Goes first"] == "a.swift")
    #expect(beside.tell?.hasSuffix("Sosia committed it.") == true)
    #expect(try await bench.git(["log", "--format=%s"]) == "Pebble\nWhat was there before Codex\nMine")
    #expect(try await bench.git(["show", "--format=", "--name-only", "HEAD~1"]) == "a.swift")
    try await bench.isNoted(true)
    try bench.write("a.swift", "theirs")
    // Without a commit it only works beside theirs. They have said so, and nothing has changed since. Then something does.
    #expect(try await bench.run(uncommitted: "same_folder").facts["Your work"] != nil)
    try await bench.isNoted(false)
    #expect(try await bench.run().said.hasPrefix("ok:"))
    try await bench.isNoted(false)
    try bench.write("a.swift", "more of theirs")
    let third = try await bench.run().said
    #expect(third.hasPrefix("ask_first"), "\(third)")
  }

  /// The branch has a copy of its own, without the owner's work and without touching it.
  @MainActor @Test func aNewBranchLeavesTheirWorkAlone() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try bench.write("a.swift", "half done")
    let copy = bench.lab.home.appending(path: "Pebble make-it-green-please")
    let done = try await bench.run(uncommitted: "new_branch") { folder in
      #expect(folder.lastPathComponent == copy.lastPathComponent)
      #expect(try String(contentsOf: folder.appending(path: "a.swift"), encoding: .utf8) == "1")
      try bench.write("b.swift", "2", in: folder)
    }
    #expect(done.facts["Branch"]?.hasPrefix("sosia/make-it-green-please, new") == true)
    #expect(done.tell == "Codex says: Done. It’s on the branch sosia/make-it-green-please.")
    #expect(try String(contentsOf: bench.folder.appending(path: "a.swift"), encoding: .utf8) == "half done")
    #expect(try await bench.git(["status", "--porcelain"]) == "M a.swift")
    #expect(try await bench.git(["log", "--format=%s"]) == "Mine")
    // The copy is Sosia's, so it keeps versions there, on that branch only.
    #expect(bench.lab.kept.withLock { $0 } == ["Pebble"])
    #expect(await Repository.keep(copy, "Green"))
    #expect(try await bench.git(["log", "--format=%s", "sosia/make-it-green-please"]) == "Green\nMine")
    // The next of that name is another.
    #expect(
      await Repository.proposed(for: "make it green please", in: bench.folder, home: bench.lab.home)?.name
        == "sosia/make-it-green-please-2")
  }

  /// The owner went to another branch, or committed, while it worked.
  @MainActor @Test func aCommitNeedsTheSameStanding() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    let head = try #require(await Repository.look(bench.folder)?.head)
    try await bench.git(["checkout", "--quiet", "-b", "other"])
    try bench.write("a.swift", "2")
    #expect(await Repository.commit(bench.folder, "Codex", since: head) == .failed)
    #expect(try await bench.git(["status", "--porcelain"]) == "M a.swift")
  }

  @MainActor @Test func aCommitOfNothingIsNotSaidToBeOne() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    #expect(try await bench.run(commit: true).tell == "Codex says: Done. There was nothing to commit.")
    #expect(try await bench.git(["log", "--format=%s"]) == "Mine")
  }

  /// One that can commit is told to, and its card's question says so.
  @MainActor @Test func anAgentThatCommitsHearsThatItShould() async throws {
    for agent in [CodeAgent.claudeCode, .grok] {
      let bench = try await Bench()
      defer { bench.lab.clean() }
      let done = try await bench.run(agent: agent.name, commit: true)
      #expect(done.facts["Commit"] == "\(agent.name) commits what it changed")
      #expect(bench.lab.starts.withLock { $0.last?.words.hasSuffix(Handovers.commitToo) } == true)
      #expect(done.tell == "\(agent.name) says: Done.")
    }
  }

  /// In the middle of a rebase, say: work there is still the owner's, and a branch can still be made from it.
  @MainActor @Test func onNoBranchTheirWorkIsStillAskedAbout() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try await bench.git(["checkout", "--quiet", "--detach"])
    let clean = try await bench.run(commit: true) { try bench.write("b.swift", "2", in: $0) }
    #expect(clean.facts["Undo"] == nil && clean.facts["Commit"]?.hasPrefix("Sosia can’t") == true)
    #expect(clean.tell?.contains("didn’t commit it") == true)
    try await bench.isNoted(false)
    try bench.write("a.swift", "half done")
    #expect(try await bench.run().said.hasPrefix("ask_first"))
    #expect(try await bench.run(uncommitted: "new_branch").facts["Branch"] != nil)
  }

  /// A folder inside a repository says nothing it can't know.
  @MainActor @Test func aFolderInsideARepositoryIsNotCalledUncommitted() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try FileManager.default.removeItem(at: bench.folder.appending(path: ".git"))
    #expect(try await bench.run().facts["Undo"]?.contains("can’t read a repository") == true)
  }

  /// Looking comes before the owner's click, so it runs nothing the project's own settings name.
  @MainActor @Test func lookingRunsNoFilterOfTheProjects() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    let ran = bench.lab.home.appending(path: "ran")
    try await bench.git(["config", "filter.a.b.clean", "touch '\(ran.path)'; cat"])
    try await bench.git(["config", "filter.a.b.required", "true"])
    try bench.write(".gitattributes", "*.swift filter=a.b")
    try bench.write("a.swift", "3")
    #expect(await Repository.look(bench.folder)?.isClean == false)
    #expect(!FileManager.default.fileExists(atPath: ran.path))
    // The test would see it: Git itself runs it.
    try await bench.git(["status"])
    #expect(FileManager.default.fileExists(atPath: ran.path))
    // One that can't be switched off isn't looked past.
    try await bench.git(["config", "filter.a=b.clean", "cat"])
    #expect(await Repository.look(bench.folder) == nil)
  }

  /// The card's button asks nothing, so it doesn't go on beside work it can't place.
  @MainActor @Test func theCardsButtonLeavesTheirNewWorkAlone() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    _ = try await bench.run()
    try await bench.isNoted(true)
    let id = try #require(bench.lab.desk.current.jobs.last?.id)
    try bench.write("a.swift", "half done")
    await #expect(throws: Handovers.Failure.unsure("Pebble")) { try await bench.lab.handovers.carryOn(id) }
    #expect(bench.lab.job(id)?.work?.note?.contains("go back to Pebble") == true)
  }

  @MainActor @Test func whatCouldNotBeCommittedToTheBranchIsSaid() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try bench.write("a.swift", "half done")
    bench.lab.cantKeep.withLock { $0 = true }
    let done = try await bench.run(uncommitted: "new_branch")
    #expect(done.tell?.contains("couldn’t be committed to the branch sosia/make-it-green-please") == true)
    // The branch is still known after Sosia was quit.
    #expect(HandedRecords(file: bench.lab.file).all.contains { $0.work.branch == "sosia/make-it-green-please" })
  }

  /// When its folder can't be made, the branch goes too; stopped before that, there is neither.
  @MainActor @Test func aBranchThatFailsLeavesNothing() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try Data().write(to: bench.lab.home.appending(path: "file"))
    let blocked = Repository.Branch(name: "sosia/x", folder: bench.lab.home.appending(path: "file/x"))
    #expect(await !Repository.make(blocked, from: bench.folder))
    let free = Repository.Branch(name: "sosia/x", folder: bench.lab.home.appending(path: "x"))
    #expect(await !Repository.make(free, from: bench.folder, isStopped: { true }))
    #expect(try await bench.git(["branch", "--list", "sosia/*"]).isEmpty && !ProjectFolder.isTaken(free.folder))
    #expect(await Repository.make(free, from: bench.folder))
  }

  /// As the owner's own Pebble was: another agent had committed the code, and left what macOS and Swift make beside it.
  @MainActor @Test func whatNoVersionKeepsIsNoWorkOfTheirs() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try FileManager.default.createDirectory(
      at: bench.folder.appending(path: ".build/debug"), withIntermediateDirectories: true)
    for name in [".DS_Store", ".build/debug/x.o"] { try bench.write(name, "x") }
    let done = try await bench.run(commit: true) { try bench.write("a.swift", "22", in: $0) }
    #expect(done.facts["Goes first"] == nil && done.tell?.hasSuffix("Sosia committed it.") == true)
    #expect(try await bench.git(["show", "--format=", "--name-only"]) == "a.swift")
  }

  @MainActor @Test func whatIsShownIsWhatGoesFirst() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try await bench.git(["mv", "a.swift", "z.swift"])
    for number in 1...7 { try bench.write("b\(number)", "1") }
    let look = try #require(await Repository.look(bench.folder))
    #expect(look.files.count == 8 && look.files.first == "z.swift")
    try bench.write("late.swift", "1")
    #expect(await Repository.commitWhatIsThere(bench.folder, "x", fingerprint: look.fingerprint) == nil)
    let done = try await bench.run(commit: true, uncommitted: "same_folder")
    #expect(done.facts["Goes first"]?.hasSuffix(" and 3 more") == true)
    // It changed nothing itself.
    #expect(done.tell?.hasSuffix("There was nothing to commit.") == true)
    #expect(try await bench.git(["status", "--porcelain"]).isEmpty)
  }

  @MainActor @Test func nothingCommittedCantBeTakenBack() async throws {
    let bench = try await Bench()
    defer { bench.lab.clean() }
    try FileManager.default.removeItem(at: bench.folder.appending(path: ".git"))
    try await bench.git(["init", "--quiet"])
    #expect(try await bench.run(uncommitted: "new_branch").said.contains("nothing to branch from"))
    #expect(try await bench.run().facts["Undo"]?.hasPrefix("Nothing there is committed") == true)
    // With a commit wanted, what is there becomes the first.
    let done = try await bench.run(commit: true) { try bench.write("b.swift", "2", in: $0) }
    #expect(done.facts["Undo"] == nil && done.facts["Goes first"] == "a.swift")
  }

  @Test func aBranchIsNamedAfterTheJob() {
    #expect(Repository.slug("Add a dark mode, please! And more") == "add-a-dark-mode-please")
    #expect(Repository.slug("Café: --force ../x") == "cafe-force-x")
    #expect(Repository.slug("日本") == "change" && Repository.slug("") == "change")
    #expect(Repository.slug(String(repeating: "a", count: 90)).count == 36)
  }
}
