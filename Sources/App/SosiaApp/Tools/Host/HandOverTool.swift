import Brain
import Foundation
import Hands
import Safety
import WidgetFacts

/// What the `hand_over` tool does.
nonisolated enum HandOverAction: String, Sendable, CaseIterable {
  case start
  case carryOn = "carry_on"
  case projects
}

/// Where a job works when something of the owner's in the project isn't committed (plan 90).
nonisolated enum UncommittedChoice: String, Sendable, CaseIterable {
  case newBranch = "new_branch"
  case sameFolder = "same_folder"
}

/// Handing a project to the owner's coding agent, new (plan 87) or from before (plan 89).
nonisolated extension SosiaToolHost {
  /// About what the question has room for; one that still doesn't fit is refused there.
  static let handOverLimit = 1_200

  /// Asks the owner with everything that will be done, then starts it. Return or a click: it uses their plan and makes
  /// files. The job is on the board from then on, so telling it something and stopping it are the `task` tool's.
  func handOver(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: a task can't hand over jobs") }
    guard let handovers = parts.runner?.handovers else { throw Failure("unavailable: handing over isn't set up") }
    let action = try args.required("action", of: HandOverAction.self)
    if action == .projects { return projects(handovers.projects(in: parts.projects.current)) }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    switch action {
    case .start:
      guard !args.has("review") else { throw Failure("bad_args: a review goes to a project there is: use carry_on") }
      let given = try args.requiredString("name")
      guard let name = ProjectFolder.name(given) else {
        throw Failure("bad_args: name needs letters or digits, such as Tide")
      }
      let asked = try args.requiredString("job")
      let plain = try inOtherWords(args, asked, for: nil)
      let words = plain?.message ?? asked
      let folder = ProjectFolder.place(name, in: parts.projects.current)
      if let no = handovers.refusal(.init(title: name, folder: folder)) { throw Failure(no.words) }
      let (agent, trouble) = await CodeAgent.ready(try named(args), trouble: handovers.trouble)
      if let no = try await notReady(args, agent, trouble, words, "start “\(name)”") { return no }
      guard !Scripts.hasHidden(words) else { return .error("blocked: there are hidden characters in it") }
      let no = await refused(
        "hand_over", try lead(words, args) + "Start “\(name)” with \(agent.name)?",
        facts: jobFacts(words, plain) + [
          AskedFact("New folder", ProjectFolder.shown(folder)), AskedFact("How", agent.way),
          AskedFact("Uses", agent.uses),
        ] + alsoAtWork(handovers, agent), button: "Start", reason: Self.handOverReason,
        hash: ["start", agent.rawValue, name, folder.path, words])
      if let no { return no }
      let job: Job
      do {
        job = try await handovers.start(
          name, words: words, work: HandedWork(agent: agent, folder: folder, session: ConversationNumber()),
          isHalted: isHalted)
      } catch { throw Failure(error.words) }
      noteSent(plain, job.id)
      return .text(
        "ok: \(job.name) “\(name)” is with \(agent.name), in \(ProjectFolder.shown(folder)). It works by itself and "
          + "uses none of the screen. Its card is beside the island, and Sosia says when it is done or asks something. Pass "
          + "on what the user says about it with task tell.")
    case .carryOn:
      guard let name = try args.string("id") else {
        if args.has("review"), !args.has("name") { return try await sendReview(args, handovers) }
        return try await goBack(args, handovers)
      }
      guard let job = parts.jobs.current.job(named: name), let work = job.work else {
        throw Failure(Handovers.Failure.gone.words)
      }
      guard !job.state.isOpen else { throw Failure("bad_args: \(job.name) is at work; use task tell") }
      if let no = handovers.refusal(.init(job, work)) {
        throw Failure(no.words)
      }
      guard handovers.isMade(work) else {
        let all = handovers.projects(in: parts.projects.current)
        guard let project = all.first(where: { $0.isIn(work.folder) }) else {
          throw Failure(Handovers.Failure.gone.words)
        }
        return try await goBack(args, handovers, to: project)
      }
      let asked = try args.string("job")
      let plain = try inOtherWords(args, asked ?? "", for: job) ?? (asked == nil ? job.meant : nil)
      let words = plain?.message ?? asked ?? job.agreed ?? Handovers.carryOn
      let trouble = await handovers.trouble(work.agent)
      if let no = try await notReady(args, work.agent, trouble, words, "carry on with \(job.name) “\(job.title)”") {
        return no
      }
      guard !Scripts.hasHidden(words) else { return .error("blocked: there are hidden characters in it") }
      let no = await refused(
        "hand_over",
        try lead(plain?.review?.ownWords ?? words, args) + "Carry on with “\(job.title)” in \(work.agent.name)?",
        facts: jobFacts(words, plain) + [
          AskedFact("Folder", ProjectFolder.shown(work.folder)), AskedFact("How", work.agent.way),
          AskedFact("Conversation", work.hasBegun ? "The one it had" : "A new one"),
          AskedFact("Uses", work.agent.uses),
        ] + alsoAtWork(handovers, work.agent),
        button: "Carry on", reason: Self.handOverReason, hash: ["carry on", work.folder.path, words])
      if let no { return no }
      try bring(plain, into: work.folder)
      do { try await handovers.carryOn(job.id, words: words, isHalted: isHalted) } catch {
        takeAway(plain, from: work.folder)
        throw Failure(error.words)
      }
      noteSent(plain, job.id)
      reviewWasSent(plain, to: work.folder, work.agent)
      return .text("ok: \(job.name) “\(job.title)” carries on")
    case .projects: throw Failure("unavailable")
    }
  }

  /// Nil when it can take the job. When it can't and the owner can do something about that, a card offers it, and later to go
  /// on. Not for a job that came from the screen: its "Start" would make it look like their own words.
  private func notReady(
    _ args: ToolArgs, _ agent: CodeAgent, _ trouble: JobTrouble?, _ words: String, _ wish: String
  ) async throws -> ToolResult? {
    guard let trouble else {
      await parts.screen.isSetUp(agent)
      return nil
    }
    let plain = ToolResult.error("unavailable: \(trouble.words)")
    let isReview = args.has("review")
    guard let need = trouble.need, try isReview || !isFromScreen(words, args), !Scripts.hasHidden(words),
      await parts.screen.setUp(agent, need, isReview ? "\(wish), and send it the review" : "\(wish): \(words)")
    else { return plain }
    return .error(
      "not_ready: \(agent.name): \(agent.setupTitle(need)). A card on the screen offers to put that right, by the user's "
        + "own click, and to start this job when that's done. Say so in one short sentence. Don't do it for them or call "
        + "this again")
  }

  /// A project by its name, from before (plan 89). One whose card is still there goes on as that.
  private func goBack(_ args: ToolArgs, _ handovers: Handovers) async throws -> ToolResult {
    guard let name = try args.string("name") else {
      throw Failure("bad_args: give the job's id, or the project's name")
    }
    let all = handovers.projects(in: parts.projects.current)
    let found = PastProject.named(name, in: all)
    guard let project = found.first else {
      return projects(all, note: "\nNone of them is called “\(name)”: ask the user which they mean.", failed: true)
    }
    guard found.count == 1 else {
      return projects(
        found, note: "\nThese could be meant: ask the user which, then give its whole path as name.", failed: true)
    }
    return try await goBack(args, handovers, to: project)
  }

  private func goBack(_ args: ToolArgs, _ handovers: Handovers, to project: PastProject) async throws -> ToolResult {
    if let no = handovers.refusal(.init(title: project.name, folder: project.folder)) { throw Failure(no.words) }
    // Its card on the board, named or not: what was sent before is there.
    let board = parts.jobs.current
    let card =
      try args.string("id").flatMap { board.job(named: $0) }
      ?? board.jobs.last { $0.work.map { project.isIn($0.folder) } == true }
    let asked = try args.string("job")
    let plain = try inOtherWords(args, asked ?? "", for: card) ?? (asked == nil ? card?.meant : nil)
    let given = plain?.message ?? asked ?? card?.agreed
    // With its card still up, "carry on" is enough.
    let words = try given ?? (args.string("id") == nil ? args.requiredString("job") : Handovers.carryOn)
    guard !Scripts.hasHidden(words) else { return .error("blocked: there are hidden characters in it") }
    let named = try named(args)
    // Its own agent, unless the user named another. One with no note goes to whichever can take it.
    let (agent, trouble) = await CodeAgent.ready(named ?? project.last?.agent, trouble: handovers.trouble)
    // With the choices made already. The name may be a whole path, where two projects have the same one.
    var wish = "go back to “\(try args.string("name") ?? project.name)”"
    if let choice = try args.string("uncommitted") { wish += ", with uncommitted \(choice)" }
    if try args.bool("commit") == true { wish += ", with commit true" }
    if let no = try await notReady(args, agent, trouble, words, wish) { return no }

    let own = project.isMade ? nil : await handovers.ownersWork(in: project.folder)
    let choice = try args.has("uncommitted") ? args.required("uncommitted", of: UncommittedChoice.self) : nil
    if own == .uncommitted, choice == nil { throw Failure(Self.askWhere) }
    var branch: Repository.Branch?
    if choice == .newBranch, !project.isMade {
      branch = await Repository.proposed(
        for: plain?.review.map { "review \($0.subject)" } ?? words, in: project.folder, home: parts.projects.current)
      guard branch != nil else {
        throw Failure(
          own == .nothingCommitted
            ? "unavailable: nothing is committed there, so there is nothing to branch from"
            : "unavailable: Sosia can't read a repository in that folder itself, so it can't make a branch")
      }
    }
    let commits = try args.bool("commit") ?? false
    // An agent that can't commit needs a clean start, so what is there goes first, in a version of its own.
    let first =
      commits && !agent.commitsItself && branch == nil && own != nil && own?.head == nil
      ? await handovers.waiting(in: project.folder) : nil
    let isSame = branch == nil && project.session(for: agent) != nil
    let now = Date.now
    var facts = jobFacts(words, plain)
    facts += [
      AskedFact("Folder", ProjectFolder.shown(branch?.folder ?? project.folder)), AskedFact("How", agent.way),
      AskedFact(
        "Conversation",
        isSame
          ? "The one it had" + (project.used.map { ", \(AgentFace.length(now.timeIntervalSince($0))) ago" } ?? "")
          : "A new one: it reads the project first"),
      AskedFact("Uses", agent.uses),
    ]
    facts += alsoAtWork(handovers, agent)
    if let own { facts += Self.own(own, agent, branch, commits: commits, first: first, from: project.folder) }
    let no = await refused(
      "hand_over",
      try lead(plain?.review?.ownWords ?? words, args) + "Go back to “\(project.name)” with \(agent.name)?",
      facts: facts,
      button: "Carry on", reason: Self.handOverReason,
      hash: [
        "go back", agent.rawValue, project.folder.path, words, branch?.name ?? "", "\(commits)",
        first?.fingerprint ?? "",
      ])
    if let no { return no }
    if branch == nil { try bring(plain, into: project.folder) }
    let job: Job
    do {
      job =
        if let branch {
          try await handovers.goBack(
            to: project, on: branch, with: agent, words: words, bring: { try plain?.review?.bring(into: $0) },
            isHalted: isHalted)
        } else {
          try await handovers.goBack(
            to: project, with: agent, words: words, commits: commits, first: first, isHalted: isHalted)
        }
    } catch {
      takeAway(plain, from: branch?.folder ?? project.folder)
      throw Failure(error.words)
    }
    if let card, card.id != job.id {
      for one in card.work?.sent ?? [] { noteSent(one, job.id) }
    }
    noteSent(plain, job.id)
    reviewWasSent(plain, to: branch?.folder ?? project.folder, agent)
    return .text(
      "ok: \(job.name) “\(job.title)” goes on with \(agent.name), in \(ProjectFolder.shown(branch?.folder ?? project.folder))"
        + (branch.map { ", on the new branch \($0.name)" } ?? "")
        + (!isSame
          ? ", in a new conversation" : job.work?.session != project.session(for: agent) ? ". \(Handovers.isAnew)" : "")
        + ". Its card is beside the island.")
  }

  /// The review, to the project it is about (plan 107).
  private func sendReview(_ args: ToolArgs, _ handovers: Handovers) async throws -> ToolResult {
    let all = handovers.projects(in: parts.projects.current)
    guard let review = parts.review?.desk.latest?.review else { throw Failure("not_found: there is no review yet") }
    guard let project = Self.project(of: review, in: all) else {
      return projects(
        all, note: "\nIt isn't clear which of them the review is about: ask the user, then give its name.", failed: true
      )
    }
    // It may be at work there: then the review goes to that job.
    if let job = parts.jobs.current.jobs.last(where: { job in
      job.state.isOpen && job.work.map { project.isIn($0.folder) } == true
    }) {
      throw Failure(
        "busy: \(job.name) is at work in that project: send it with task tell, id \(job.name) and the same review")
    }
    return try await goBack(args, handovers, to: project)
  }

  /// Where it was sent before, else where what was looked at is made. One Sosia has no note of is the repository that folder
  /// is in: the owner sees which on the card.
  static func project(of review: Review, in all: [PastProject]) -> PastProject? {
    let places = [review.sent?.last?.project, review.folder].compactMap { $0.map { URL(filePath: $0) } }
    for place in places {
      if let found = ReviewSource.innermost(place, of: all, at: \.folder) { return found }
    }
    return places.lazy.compactMap { ReviewSource.repository(round: $0) }.first.map { folder in
      PastProject(
        name: DataWords.plain(folder.lastPathComponent, JobBoard.titleLimit), folder: folder, isMade: false)
    }
  }

  private func jobFacts(_ words: String, _ plain: InOtherWords?) -> [AskedFact] {
    plain?.facts(agreedLabel: "Job") ?? [AskedFact("Job", words)]
  }

  static let askWhere =
    "ask_first: the user has work in that project that isn't committed. Ask them, in a sentence: a new branch in a copy of "
    + "its own, which leaves their work alone but doesn't have it; or the same folder, beside their work. Then call this again "
    + "with uncommitted"

  /// What the click also says yes to, in a project that isn't Sosia's.
  private static func own(
    _ own: Handovers.OwnersWork, _ agent: CodeAgent, _ branch: Repository.Branch?, commits: Bool,
    first: Repository.Look?, from folder: URL
  ) -> [AskedFact] {
    var facts = [AskedFact("Note", "Sosia has no note of making this folder. \(agent.name) will trust what is in it")]
    if let branch {
      facts.append(
        AskedFact(
          "Branch", "\(branch.name), new, in a copy of its own. \(ProjectFolder.shown(folder)) stays as it is"))
      return facts
    }
    // With that committed first, everything can be taken back.
    switch first == nil ? own : .settled(nil) {
    case .unknown:
      facts.append(
        AskedFact("Undo", "Sosia can’t read a repository in this folder itself, so it can’t tell what is committed"))
    case .nothingCommitted:
      facts.append(AskedFact("Undo", "Nothing there is committed, so Git can’t take a change back"))
    case .uncommitted: facts.append(AskedFact("Your work", "Something there isn’t committed. It works beside that"))
    case .settled: break
    }
    if commits {
      facts.append(
        AskedFact(
          "Commit",
          agent.commitsItself
            ? "\(agent.name) commits what it changed"
            : own.head != nil
              ? "\(agent.name) says what changed, and Sosia commits it"
              : first != nil
                ? "Sosia commits what is there first, then what \(agent.name) changes, each by itself"
                : "Sosia can’t: it is on no branch, or its repository can’t be read"))
      if let first { facts.append(AskedFact("Goes first", listed(first.files))) }
    }
    return facts
  }

  /// The first few, and how many more. Names are other people's words.
  private static func listed(_ files: [String]) -> String {
    let some = files.prefix(6).map { DataWords.plain($0, 80) }.joined(separator: ", ")
    return some + (files.count > 6 ? " and \(files.count - 6) more" : "")
  }

  private func named(_ args: ToolArgs) throws -> CodeAgent? {
    guard let wanted = try args.string("agent") else { return nil }
    guard let agent = CodeAgent.allCases.first(where: { $0.name == wanted }) else {
      throw Failure("bad_args: agent is one of \(Self.agentNames)")
    }
    return agent
  }

  /// The names of folders are other people's words.
  private func projects(_ all: [PastProject], note: String = "", failed: Bool = false) -> ToolResult {
    guard !all.isEmpty else { return .text("done. There are no projects yet" + note) }
    let noted = all.filter { $0.last != nil }
    let others = all.filter { $0.last == nil }
    let now = Date.now
    var parts: [String] = []
    if !noted.isEmpty {
      parts.append("Built through Sosia:\n" + noted.map { $0.line(now: now) }.joined(separator: "\n"))
    }
    if !others.isEmpty {
      parts.append(
        "Other folders where new projects go:\n"
          + others.map { ProjectFolder.shown($0.folder) }.joined(separator: "\n"))
    }
    return came(
      parts.joined(separator: "\n\n"), from: "the user's projects folder", failed: failed, note: note)
  }

  static let agentNames = CodeAgent.allCases.map(\.name).joined(separator: ", ")

  private static let handOverReason = "it uses the user's plan, or a model they chose, and makes files"

  /// Two on one plan use it up sooner, and one's tests can upset the other's: the owner sees it before they say yes.
  private func alsoAtWork(_ handovers: Handovers, _ agent: CodeAgent) -> [AskedFact] {
    let others = handovers.others(than: agent)
    return others.isEmpty ? [] : [AskedFact("Also at work", others.joined(separator: "; "))]
  }

  private func lead(_ words: String, _ args: ToolArgs) throws -> String {
    try isFromScreen(words, args) ? "From the screen, not from you. " : ""
  }
}
