import Brain
import Foundation
import Hands
import Overlay
import Synchronization

/// The jobs handed over to coding agents (plan 87), on the board beside Sosia's own tasks: as many at once as the owner
/// allows, and one in each project (plan 104). An agent works by itself, in the background and in its own folder: it has no part of the screen, the mouse or Sosia's tools. Stop ends it
/// here, at once. What it says is its own words: data, and never logged.
nonisolated final class Handovers: Sendable {
  struct Failure: Error, Equatable {
    var words: String
    static func full(_ most: Int) -> Failure {
      Failure(
        words: "busy: \(most == 1 ? "a job is" : "\(most) jobs are") at work, the most at once in Settings, Model: "
          + "wait for one, stop one, or allow more there")
    }
    static func inUse(_ agent: String) -> Failure {
      Failure(
        words:
          "busy: \(agent) is at work in that project, and there can be one at a time in each: wait for it, or stop it")
    }
    static let notBrought = Failure(words: "failed: the review's pictures couldn't be copied into the project")
    static let stopped = Failure(words: "stopped: the user pressed Stop")
    static let gone = Failure(words: "not_found: there is no such job to carry on with")
    static let open = Failure(
      words:
        "busy: its conversation is open in a window of the user's; two at once would lose messages, so close it there first"
    )

    static func unsure(_ name: String) -> Failure {
      Failure(
        words:
          "ask_first: something there isn't committed, and Sosia can't tell whose it is. Say “go back to \(name)” and "
          + "it asks where to work")
    }

    /// For the owner, on its card: without the model's own word in front.
    var shown: String {
      let said = words.split(separator: ": ", maxSplits: 1).last.map(String.init) ?? words
      return (said.prefix(1).uppercased() + said.dropFirst() + ".").replacing("the user", with: "you").replacing(
        "you's", with: "yours")
    }
  }

  typealias Make = @Sendable (HandedStart) async throws -> any AgentWork

  /// Something it waits to hear from the owner.
  fileprivate enum Ask: Equatable {
    case questions(id: String, [AgentQuestion], answers: [String: String])
    case step(id: String, String)

    var id: String {
      switch self {
      case .questions(let id, _, _), .step(let id, _): id
      }
    }

    /// The first question without an answer.
    var next: AgentQuestion? {
      guard case .questions(_, let all, let answers) = self else { return nil }
      return all.first { answers[$0.words] == nil }
    }

    /// What the card asks, and the answers it offers.
    var shown: (question: String, answers: [String]) {
      switch self {
      case .step(_, let what): (Handovers.question(what), [Handovers.allow, Handovers.refuse])
      case .questions: (next?.words ?? "", Handovers.labels(next?.choices ?? []))
      }
    }
  }

  /// The project a job works in.
  struct Place: Sendable {
    let title: String
    /// Compared as macOS does: links followed, large and small letters alike.
    private let key: String

    init(title: String, folder: URL) {
      self.title = title
      // A copy on a branch of its own is still the project it was made from (plan 90).
      let root = Repository.original(of: folder) ?? folder
      key = root.standardizedFileURL.resolvingSymlinksInPath().path.lowercased() + "/"
    }

    init(_ job: Job, _ work: HandedWork) { self.init(title: job.title, folder: work.folder) }

    /// Whether two are one project: the same folder, or one inside the other.
    func isSame(as other: Place) -> Bool { key.hasPrefix(other.key) || other.key.hasPrefix(key) }
  }

  private struct Run {
    let place: Place
    let agent: CodeAgent
    /// Which run this is: what an older one still says isn't listened to.
    let token = UUID()
    var session: ConversationNumber
    /// What it was started with.
    var start: HandedStart?
    /// Nil while it is being made.
    var work: (any AgentWork)?
    var making: Task<any AgentWork, any Error>?
    /// The first is on the card.
    var asks: [Ask] = []
  }

  static let allow = "Allow"
  static let refuse = "Don’t allow"
  static let carryOn = "Carry on from where you stopped."
  /// The same, to one that wasn't there.
  static let finish = "Look at how far the project in this folder is, and finish what isn't done."
  /// Its own conversation is the only one that can: it must hear it, whatever else the words say.
  static let commitToo = "When it is done, commit what you changed, and only that."
  static let looksAgain = "Shall we look?"
  static let isAnew = "Its old conversation has gone, so it starts a new one"

  /// By the job's id.
  private let runs = Mutex<[Int: Run]>([:])
  /// The conversations that ended before the agent was done, and when.
  private let cutOff = Mutex<[ConversationNumber: Date]>([:])
  /// Held while a card is brought up to date with its run, so an older look at it can't be shown over a newer.
  private let showing = Mutex<Void>(())
  let desk: JobDesk
  let records: HandedRecords
  /// Why the agent can't take a job now, in words to say; nil when it can.
  let trouble: @Sendable (CodeAgent) async -> JobTrouble?
  /// Whether another program is at this conversation.
  private let isOpen: @Sendable (CodeAgent, ConversationNumber) async -> Bool
  /// How many may be at work at once, as the owner set it (plan 104).
  private let most: @Sendable () -> Int
  private let prepare: @Sendable (URL) async throws -> Void
  /// Keeps a version of what is in the folder, under these words. False when it couldn't.
  let keep: @Sendable (URL, String) async -> Bool
  private let make: Make
  private let usage: @Sendable (CodeAgent, PlanUsage) -> Void
  /// Told when a run ends, and whether by itself rather than by Stop.
  private let left: @Sendable (_ id: Int, _ byItself: Bool) -> Void

  init(
    desk: JobDesk, records: HandedRecords, trouble: @escaping @Sendable (CodeAgent) async -> JobTrouble? = { _ in nil },
    isOpen: @escaping @Sendable (CodeAgent, ConversationNumber) async -> Bool = { _, _ in false },
    most: @escaping @Sendable () -> Int = { JobsAtOnce.standard },
    prepare: @escaping @Sendable (URL) async throws -> Void,
    keep: @escaping @Sendable (URL, String) async -> Bool = { _, _ in true },
    usage: @escaping @Sendable (CodeAgent, PlanUsage) -> Void = { _, _ in },
    left: @escaping @Sendable (_ id: Int, _ byItself: Bool) -> Void = { _, _ in }, make: @escaping Make
  ) {
    (self.desk, self.records, self.trouble, self.isOpen, self.prepare) = (desk, records, trouble, isOpen, prepare)
    (self.keep, self.usage, self.left, self.make, self.most) = (keep, usage, left, make, most)
  }

  /// The jobs at work, or being started.
  var ids: Set<Int> { runs.withLock { Set($0.keys) } }

  /// Why a job can't work there now, or nil.
  func refusal(_ place: Place) -> Failure? { runs.withLock { refusal(place, $0) } }

  private func refusal(_ place: Place, _ runs: [Int: Run]) -> Failure? {
    // This first: more at once wouldn't help it.
    if let there = runs.values.first(where: { $0.place.isSame(as: place) }) { return .inUse(there.agent.name) }
    let most = most()
    return runs.count >= most ? .full(most) : nil
  }

  /// What is at work now, for the question about another: "Claude Code on “Tide”, on the same plan".
  func others(than agent: CodeAgent) -> [String] {
    runs.withLock { $0.sorted { $0.key < $1.key }.map(\.value) }.map { run in
      "\(run.agent.name) on “\(run.place.title)”" + (run.agent.maker == agent.maker ? ", on the same plan" : "")
    }
  }

  /// Changes a run that is still this one. Nil when it has ended.
  @discardableResult
  private func change<T: Sendable>(_ id: Int, _ token: UUID, _ body: (inout Run) -> T) -> T? {
    runs.withLock { runs in
      guard var run = runs[id], run.token == token else { return nil }
      defer { runs[id] = run }
      return body(&run)
    }
  }

  /// Whether a session is a job's at work, so its notices and its row aren't shown a second time. One that is over may be
  /// open in the owner's own window: that is theirs.
  func owns(_ session: String) -> Bool {
    runs.withLock { $0.values.contains { $0.session.isWritten(session) } }
  }

  /// The same for the lists. One that was cut off is left out too: an agent that lists saved conversations never learns that
  /// its turn is over. One the owner has used since is theirs.
  func isOwn(_ session: AgentSession) -> Bool {
    if owns(session.id) { return true }
    guard let used = session.used, let number = ConversationNumber(session.id), let at = cutOff.withLock({ $0[number] })
    else { return false }
    return used <= at.addingTimeInterval(Self.settling)
  }

  /// How long a program may go on writing after its end.
  private static let settling: TimeInterval = 10

  // MARK: The owner's asking

  /// Starts a new project. The owner has said yes to all of it. `isHalted` is read with the run locked, so a start racing
  /// Stop is refused here or ended there.
  func start(
    _ name: String, words: String, work: HandedWork, isHalted: @Sendable () -> Bool = { false }
  ) async throws(Failure) -> Job {
    let place = Place(title: name, folder: work.folder)
    if let no = refusal(place) { throw no }
    let job: Job
    do {
      job = try desk.change { board throws(JobBoard.Failure) in
        try board.start(title: name, app: work.agent.name, bundleID: nil, startedBy: words, work: work)
      }
    } catch { throw Failure(words: error.words) }
    let token: UUID
    do { token = try take(job.id, place, work, isHalted) } catch {
      desk.remove(job.id)
      throw error
    }
    try await prepare(work.folder, job.id, token)
    try await launch(
      job.id, token,
      HandedStart(
        agent: work.agent, session: work.session, name: name, words: words, folder: work.folder, isResumed: false))
    return desk.current.job(id: job.id) ?? job
  }

  /// Goes on with one that stopped, failed or is done, in the same conversation: with the owner's new words, or from where it
  /// was. One stopped before the agent had begun starts again. When it can't, its card says why.
  /// `commits` is what the owner said now of a commit; nil from the card's button, where what they said before holds.
  func carryOn(
    _ id: Int, words: String = carryOn, commits: Bool? = nil, first: Repository.Look? = nil, held: UUID? = nil,
    isHalted: @Sendable () -> Bool = { false }
  ) async throws(Failure) {
    do throws(Failure) {
      guard let job = desk.current.job(id: id), let work = job.work, !job.state.isOpen else {
        if let held { drop(id, held) }
        throw .gone
      }
      // Its place first: what is looked at next takes a moment, and Stop must see the job meanwhile.
      let token = if let held { held } else { try take(id, Place(job, work), work, isHalted) }
      do { try await resume(job, work, token, words, commits, first, isHalted) } catch {
        drop(id, token)
        throw error
      }
    } catch {
      mark(id) { $0.note = error.shown }
      throw error
    }
  }

  /// Goes back to a project from before, on a card of its own: in the conversation it had, or a new one when there is none
  /// or another agent is to do it (plan 89). The owner has said yes to all of it.
  func goBack(
    to project: PastProject, with agent: CodeAgent, words: String, commits: Bool = false,
    first: Repository.Look? = nil, branch: String? = nil,
    isHalted: @Sendable () -> Bool = { false }
  ) async throws(Failure) -> Job {
    if let no = refusal(Place(title: project.name, folder: project.folder)) { throw no }
    let session = project.session(for: agent)
    // Its card is still there, with its steps.
    let card = desk.current.jobs.first { job in
      job.work.map { project.isIn($0.folder) && $0.agent == agent && $0.hasBegun } == true
    }
    if let card {
      try await carryOn(card.id, words: words, commits: commits, first: first, isHalted: isHalted)
      return desk.current.job(id: card.id) ?? card
    }
    let work = HandedWork(
      agent: agent, folder: project.folder, session: session ?? ConversationNumber(), began: nil,
      tokens: session == nil ? 0 : project.last?.tokens ?? 0, hasBegun: session != nil,
      isMade: project.isMade, hasEarlierWork: session == nil,
      branch: branch ?? project.branch)
    let job: Job
    do {
      job = try desk.change { board throws(JobBoard.Failure) in
        for old in board.jobs where !old.state.isOpen && old.work.map({ project.isIn($0.folder) }) == true {
          board.remove(old.id)
        }
        return try board.putBack(project.name, app: agent.name, startedBy: words, work: work)
      }
    } catch { throw Failure(words: error.words) }
    try await carryOn(
      job.id, words: session == nil ? Self.carryOn : words, commits: commits, first: first,
      isHalted: isHalted)
    return desk.current.job(id: job.id) ?? job
  }

  /// Every project it can go back to: those noted or on a card, the last used first, then the other folders where new ones
  /// go.
  func projects(in home: URL) -> [PastProject] {
    let noted = records.all
    let cards = desk.current.jobs.compactMap { job in
      job.work.flatMap { $0.hasBegun ? HandedRecord(name: job.title, $0, used: $0.ended) : nil }
    }.filter { card in !noted.contains { PastProject.isSame($0.folder, card.folder) } }
    return PastProject.all(noted + cards, home: home)
  }

  /// Goes back to a project on a branch of its own, in a folder of its own (plan 90). The owner has said yes to both.
  func goBack(
    to project: PastProject, on branch: Repository.Branch, with agent: CodeAgent, words: String,
    bring: @Sendable (URL) throws -> Void = { _ in },
    isHalted: @escaping @Sendable () -> Bool = { false }
  ) async throws(Failure) -> Job {
    // Not beside one that is at work in the project itself, either.
    if let no = refusal(Place(title: project.name, folder: project.folder)) { throw no }
    guard !isHalted(), await Repository.make(branch, from: project.folder, isStopped: isHalted) else {
      throw isHalted() ? .stopped : Failure(words: "failed: Git couldn't make the branch \(branch.name)")
    }
    do { try bring(branch.folder) } catch { throw .notBrought }
    let copy = PastProject(name: project.name, folder: branch.folder, isMade: true)
    return try await goBack(to: copy, with: agent, words: words, branch: branch.name, isHalted: isHalted)
  }

  /// Whether the folder is still the one Sosia made, and not another in its place.
  func isMade(_ work: HandedWork) -> Bool {
    work.isMade
      && (!work.hasBegun || records.all.contains { PastProject.isSame($0.folder, work.folder) && $0.isMade })
  }

  private func resume(
    _ job: Job, _ work: HandedWork, _ token: UUID, _ words: String, _ commits: Bool?, _ first: Repository.Look?,
    _ isHalted: @Sendable () -> Bool
  ) async throws(Failure) {
    let id = job.id
    var work = work
    let isThere = FileManager.default.fileExists(atPath: work.folder.path)
    var words = words
    guard isThere || !(work.hasBegun || work.hasEarlierWork) else {
      throw Failure(words: "not_found: its folder has gone")
    }
    if work.hasBegun {
      if await isOpen(work.agent, work.session) { throw .open }
    } else {
      // A new number: the old one may be half made.
      work.session = ConversationNumber()
      let first = work.unsaid ?? job.startedBy
      words = words == Self.carryOn ? first : first + "\n\n" + words
    }
    work.isMade = isMade(work)
    let own = work.isMade ? nil : await ownersWork(in: work.folder)
    // The card's button asks nothing, so it can't settle this.
    if commits == nil, own == .uncommitted { throw .unsure(job.title) }
    if let commits { work.wantsCommit = commits && !work.agent.commitsItself }
    if commits == true, !work.isMade { words += "\n\n" + Self.commitToo }
    work.standing = own?.head
    if let first, work.commitsForOwner, !isHalted(), isCurrent(id, token) {
      work.standing = try await commitFirst(first, work)
    }
    // All of the last job's are done: this one has its own.
    if work.steps.allSatisfy({ $0.state == .done }) { work.steps = [] }
    let session = work.session
    let isStill: Void? = change(id, token) { $0.session = session }
    guard isStill != nil, !isHalted() else { throw .stopped }
    // It was cleared meanwhile.
    guard desk.current.job(id: id)?.state.isOpen == false else { throw .gone }
    _ = try? desk.change { [work, words] board throws(JobBoard.Failure) in
      board.handed(id, reopens: true) { now in
        (now.session, now.began, now.ended, now.note) = (work.session, .now, nil, nil)
        now.forgetsRun()
        now.steps = work.steps
        (now.isMade, now.wantsCommit, now.standing) = (work.isMade, work.wantsCommit, work.standing)
        if !work.hasBegun { now.unsaid = words }
      }
    }
    if work.hasBegun {
      records.keep(HandedRecord(name: job.title, work))
    } else if !isThere {
      try await prepare(work.folder, id, token)
    }
    try await launch(
      id, token,
      HandedStart(
        agent: work.agent, session: work.session, name: job.title, words: words, folder: work.folder,
        isResumed: work.hasBegun, origin: work.origin,
        steps: work.steps, tokens: work.tokens))
    // Only now: until it has begun, what was agreed is still to be sent.
    _ = try? desk.change { [words] board throws(JobBoard.Failure) in board.delivered(id, words) }
  }

  private func prepare(_ folder: URL, _ id: Int, _ token: UUID) async throws(Failure) {
    do { try await prepare(folder) } catch {
      let why = (error as? ProjectFolder.Failure)?.words ?? "its folder couldn't be made"
      fail(id, token, "It didn’t start: \(why).")
      throw Failure(words: "failed: \(why)")
    }
  }

  private func drop(_ id: Int, _ token: UUID) {
    runs.withLock { runs in if runs[id]?.token == token { runs[id] = nil } }
  }

  /// The owner's words for the job at work. They answer a question it asked, but never let a step through: that takes a
  /// click. False when it isn't at work.
  func tell(_ id: Int, _ words: String) -> Bool {
    let (work, asks) = runs.withLock { ($0[id]?.work, $0[id]?.asks ?? []) }
    guard let work else { return false }
    if case .questions? = asks.first { answer(id, words, to: nil) } else { work.say(words) }
    return true
  }

  /// Words the owner said yes to on a card, for the job at work (plan 103). They are a message of their own: a question it
  /// has open stays open. False when it isn't at work.
  func send(_ id: Int, _ words: String) -> Bool {
    guard let work = runs.withLock({ $0[id]?.work }) else { return false }
    work.say(words)
    return true
  }

  /// Asks the job at work something on the side: it works on (plan 102). Nil when it isn't at work or doesn't answer.
  func ask(_ id: Int, _ question: String) async -> String? {
    guard let work = runs.withLock({ $0[id]?.work }) else { return nil }
    return await work.ask(question)
  }

  static let goesOn = "It goes on with what you agreed now."

  /// The owner said yes to `words` for when the job is finished, or it can't take them this moment: it goes on with them
  /// then, at once if it has finished already (plan 103). False when it was stopped or failed.
  func goOn(_ id: Int, whenDone words: String, isHalted: @escaping @Sendable () -> Bool = { false }) -> Bool {
    let isApproved = try? desk.change { board throws(JobBoard.Failure) in board.approve(id, next: words) }
    guard isApproved == true else { return false }
    goOnAfter(id, isHalted: isHalted)
    return true
  }

  /// When it can't, its card says why, and the words wait for the owner again.
  /// `held` is the run that has just finished, kept so that there is no moment in which Stop doesn't see the job.
  private func goOnAfter(_ id: Int, held: UUID? = nil, isHalted: @escaping @Sendable () -> Bool = { false }) {
    let next = try? desk.change { board throws(JobBoard.Failure) in board.takeNext(id) }
    guard let words = next ?? nil, let job = desk.current.job(id: id), let work = job.work else {
      if let held { drop(id, held) }
      return
    }
    let isOver = { @Sendable in isHalted() || self.desk.current.job(id: id)?.work?.isGoing == nil }
    do {
      let token = if let held { held } else { try take(id, Place(job, work), work, isOver) }
      Task {
        do { try await carryOn(id, words: words, held: token, isHalted: isOver) } catch { takeBack(id) }
      }
    } catch {
      mark(id) { $0.note = error.shown }
      takeBack(id)
    }
  }

  private func takeBack(_ id: Int) {
    _ = try? desk.change { board throws(JobBoard.Failure) in board.takeBack(id) }
  }

  /// The owner clicked an answer on the card, under this question. One that has gone since isn't answered, and nor is the one
  /// in its place.
  func answer(_ id: Int, _ choice: String, to question: String) { answer(id, choice, to: Optional(question)) }

  /// What goes back to the agent.
  private enum Reply {
    case answers(String, [String: String])
    case allow(String)
    case refuse(String)
  }

  private func answer(_ id: Int, _ given: String, to question: String?) {
    let done = runs.withLock { runs -> (work: any AgentWork, reply: Reply?)? in
      guard var run = runs[id], let work = run.work, let first = run.asks.first else { return nil }
      defer { runs[id] = run }
      if let question {
        guard JobBoard.cut(first.shown.question, JobBoard.stepLimit) == question else { return nil }
      }
      switch first {
      case .step(let step, _):
        // Words never let a step through.
        guard question != nil, [Self.allow, Self.refuse].contains(given) else { return nil }
        run.asks.removeFirst()
        return (work, given == Self.allow ? .allow(step) : .refuse(step))
      case .questions(let ask, let all, var answers):
        guard let next = first.next else { return nil }
        // The card's words may be cut short; what goes back is whole.
        let whole = zip(Self.labels(next.choices), next.choices).first { $0.0 == given }?.1
        answers[next.words] = whole ?? given
        let new = Ask.questions(id: ask, all, answers: answers)
        if new.next != nil {
          run.asks[0] = new
          return (work, nil)
        }
        run.asks.removeFirst()
        return (work, .answers(ask, answers))
      }
    }
    guard let (work, reply) = done else { return }
    switch reply {
    case .answers(let ask, let answers): work.answer(ask, answers)
    case .allow(let step): work.allow(step)
    case .refuse(let step):
      work.refuse(step, because: "The owner said no to this. Do it another way, or leave it out and say so.")
    case nil: break
    }
    showAsk(id)
  }

  /// The card's Stop: the program and all it started end now.
  func halt(_ id: Int) {
    guard let ended = runs.withLock({ $0.removeValue(forKey: id) }) else { return }
    ended.making?.cancel()
    ended.work?.stop()
    cutOff.withLock { $0[ended.session] = .now }
    mark(id) { $0.ended = .now }
    takeBack(id)
    if let work = desk.current.job(id: id)?.work { records.change(work.folder) { $0.used = .now } }
    noteTokens(id)
    keepVersion(id)
    if let work = desk.current.job(id: id)?.work { Task { await noteHowItIs(work) } }
    left(id, false)
  }

  /// The owner's yes after Esc twice or Stop, Sosia quitting, or a sleep that ends everything.
  func haltAll() {
    // One that has just finished may be about to go on. That first: a run it then still begins is one to halt.
    for job in desk.current.jobs { takeBack(job.id) }
    for id in ids { halt(id) }
  }

  /// The owner cleared its card. What it made stays where it is, and they can go back to it.
  func cleared(_ job: Job) { if let work = job.work { records.change(work.folder) { $0.isOver = true } } }

  /// The jobs Sosia was quit in the middle of, or that were stopped and not cleared: back on the board, stopped.
  func restore() {
    for record in records.all where record.isOver != true {
      _ = try? desk.change { board throws(JobBoard.Failure) in
        try board.putBack(record.name, app: record.work.agent.name, work: record.work)
      }
      cutOff.withLock { $0[record.session] = .now }
    }
  }

  // MARK: The run

  /// Asked again with the runs locked: two that start together can't both have the last place, or one project.
  private func take(
    _ id: Int, _ place: Place, _ work: HandedWork, _ isHalted: @Sendable () -> Bool
  ) throws(Failure) -> UUID {
    try runs.withLock { runs throws(Failure) in
      guard !isHalted() else { throw .stopped }
      if let no = refusal(place, runs) { throw no }
      let new = Run(place: place, agent: work.agent, session: work.session)
      runs[id] = new
      return new.token
    }
  }

  private func launch(_ id: Int, _ token: UUID, _ start: HandedStart) async throws(Failure) {
    guard isCurrent(id, token) else { throw .stopped }
    // In a task of its own, so that Stop can end it before it is at work.
    let making = Task { [make] in try await make(start) }
    let isStill: Void? = change(id, token) { ($0.making, $0.start) = (making, start) }
    guard isStill != nil else {
      making.cancel()
      throw .stopped
    }
    let work: any AgentWork
    do { work = try await making.value } catch {
      guard isCurrent(id, token) else { throw .stopped }
      if start.isResumed, error is ConversationGone { return try await launch(id, token, anew(start, id, token)) }
      let why = (error as? BrainFailure)?.words ?? "Its program didn’t start."
      fail(id, token, why)
      throw Failure(words: "unavailable: \(why)")
    }
    // A Stop that came while it was being made wins.
    let isWanted: Void? = change(id, token) { ($0.work, $0.making) = (work, nil) }
    guard isWanted != nil else {
      work.stop()
      throw .stopped
    }
    Task { [weak self] in
      for await event in work.events { self?.heard(event, id, token, work) }
    }
  }

  /// The same words for a new conversation in the same folder: the old one isn't there any more. The card says so.
  private func anew(_ old: HandedStart, _ id: Int, _ token: UUID) -> HandedStart {
    var start = old
    (start.session, start.isResumed, start.steps, start.tokens) = (ConversationNumber(), false, [], 0)
    if start.words.hasPrefix(Self.carryOn) { start.words.replace(Self.carryOn, with: Self.finish, maxReplacements: 1) }
    if start.origin == .new { start.origin = .earlier }
    let isStill: Void? = change(id, token) { [start] in ($0.session, $0.work) = (start.session, nil) }
    guard isStill != nil else { return start }
    mark(id) { [start] work in
      (work.session, work.hasBegun, work.hasEarlierWork) = (start.session, false, true)
      (work.steps, work.tokens, work.unsaid) = ([], 0, start.words)
    }
    update(id, step: Self.isAnew)
    return start
  }

  private func isCurrent(_ id: Int, _ token: UUID) -> Bool { runs.withLock { $0[id]?.token == token } }

  private func heard(_ event: AgentWorkEvent, _ id: Int, _ token: UUID, _ work: any AgentWork) {
    guard isCurrent(id, token) else { return }
    switch event {
    case .began(let number):
      if let number { change(id, token) { $0.session = number } }
      mark(id) { work in
        (work.hasBegun, work.hasEarlierWork, work.unsaid) = (true, false, nil)
        if let number { work.session = number }
      }
      if let job = desk.current.job(id: id), let work = job.work { records.keep(HandedRecord(name: job.title, work)) }
    case .steps(let steps):
      let before = desk.current.job(id: id)?.work?.doing
      mark(id) { $0.steps = steps }
      let doing = desk.current.job(id: id)?.work?.doing
      if let doing, doing != before { update(id, step: doing) }
      noteTokens(id)
    case .says(let words):
      let said = JobBoard.cut(Self.plain(words), AgentNote.limit)
      mark(id) { $0.says(said) }
    case .does(let one, let act): mark(id) { $0.acts.does(one, act) }
    case .did(let one, let isDone): mark(id) { $0.acts.did(one, isDone: isDone) }
    case .asks(let ask, let questions):
      guard !questions.isEmpty else { return work.answer(ask, [:]) }
      add(.questions(id: ask, questions, answers: [:]), id, token)
    case .wants(let ask, let what):
      // The owner must see all of what they allow.
      guard Self.canBeShown(what) else {
        return work.refuse(
          ask,
          because: "The owner can't see all of this on a small card. Do it in shorter steps, without hidden characters."
        )
      }
      add(.step(id: ask, what), id, token)
    case .commits(let one, let message):
      Task { work.committed(one, await commit(id, message) { !self.isCurrent(id, token) }) }
    case .withdrew(let ask):
      change(id, token) { $0.asks.removeAll { $0.id == ask } }
      showAsk(id)
    case .usage(let new): if let agent = desk.current.job(id: id)?.work?.agent { usage(agent, new) }
    case .tokens(let count): mark(id) { $0.tokens = count }
    case .ended(let end): ended(end, id, token)
    }
  }

  private func add(_ ask: Ask, _ id: Int, _ token: UUID) {
    change(id, token) { $0.asks.append(ask) }
    showAsk(id)
  }

  /// What the buttons say. Two answers that begin alike are told apart by how they end; when that doesn't do it there are no
  /// buttons, and the owner says it.
  static func labels(_ choices: [String]) -> [String] {
    let starts = choices.map { JobBoard.cut($0, JobBoard.answerLength) }
    guard Set(starts).count < starts.count else { return starts }
    let ends = zip(starts, choices).map { start, whole in
      start.hasSuffix("…") ? "…" + whole.suffix(JobBoard.answerLength - 1).trimmingCharacters(in: .whitespaces) : start
    }
    return Set(ends).count < ends.count ? [] : ends
  }

  static func question(_ step: String) -> String { "Let it run this? \(step)" }

  /// Whether the card shows all of a step, to its last character.
  static func canBeShown(_ step: String) -> Bool {
    let question = question(step)
    return question.count <= JobBoard.stepLimit && !Scripts.hasHidden(step) && JobCard.showsWhole(question)
  }

  /// The card shows the first thing it waits for, or that it is at work again.
  private func showAsk(_ id: Int) {
    showing.withLock { _ in
      let (isRunning, first) = runs.withLock { ($0[id] != nil, $0[id]?.asks.first) }
      guard isRunning else { return }
      if let shown = first?.shown {
        update(id, state: .needsYou, question: shown.question, answers: shown.answers)
      } else if desk.current.job(id: id)?.state == .needsYou {
        mark(id) { $0.acts.goesOn() }
        update(id, state: .working)
      }
    }
  }

  private func update(
    _ id: Int, step: String? = nil, state: Job.State? = nil, question: String? = nil, answers: [String] = [],
    tell: String? = nil
  ) {
    _ = try? desk.change(telling: true) { board throws(JobBoard.Failure) in
      try board.update(
        Job.name(id: id), step: step, state: state, question: question, answers: answers, tell: tell)
    }
  }

  private func mark(_ id: Int, _ change: (inout HandedWork) -> Void) {
    _ = try? desk.change { board throws(JobBoard.Failure) in board.handed(id, change) }
  }

  /// So that the count goes on after Sosia quits. At each step and at the end: the count itself changes every few seconds.
  private func noteTokens(_ id: Int) {
    // Until it has begun, the note is still the conversation's before it, perhaps another agent's.
    guard let work = desk.current.job(id: id)?.work, work.hasBegun else { return }
    records.change(work.folder) { $0.tokens = work.tokens }
  }

  private func fail(_ id: Int, _ token: UUID, _ why: String) { ended(.failed(why), id, token) }

  private func ended(_ end: AgentWorkEnd, _ id: Int, _ token: UUID) {
    if end == .gone, let start = runs.withLock({ $0[id]?.token == token ? $0[id]?.start : nil }), start.isResumed {
      let again = anew(start, id, token)
      Task { try? await launch(id, token, again) }
      return
    }
    let job = desk.current.job(id: id)
    let isFinished = if case .finished = end { true } else { false }
    // Sosia has a part of its own to do then. The run is held until that is done, so Stop reaches it.
    let hasMore = isFinished && job?.work.map { !$0.isMade || $0.branch != nil } == true
    // And so is one that goes on at once with what was agreed.
    let goesOn = isFinished && !hasMore && job?.work?.goesNext != nil
    let ended = runs.withLock { runs -> Run? in
      guard let ended = runs[id], ended.token == token else { return nil }
      runs[id] = nil
      if hasMore || goesOn {
        var rest = ended
        (rest.work, rest.asks) = (nil, [])
        runs[id] = rest
      }
      return ended
    }
    guard let ended else { return }
    mark(id) { $0.ended = .now }
    noteTokens(id)
    let folder = job?.work?.folder
    switch end {
    case .finished(let words):
      if let folder { records.change(folder) { ($0.used, $0.isOver) = (.now, true) } }
      _ = cutOff.withLock { $0.removeValue(forKey: ended.session) }
      // Its words, as its words: Sosia hasn't looked.
      let who = job?.work?.agent.name ?? ""
      let said = Self.plain(words)
      let end = said.isEmpty ? "\(who) says it’s done." : "\(who) says: \(said)"
      // What it wrote of a review it was sent, for this run and no older one (plan 107).
      let tally = job?.work.flatMap { work in
        HandedReview.tally(
          work.sent.compactMap(\.review).map {
            ($0, HandedReview.results($0.name, in: work.folder, since: work.began ?? .distantFuture))
          })
      }
      let whole = tally.map { Self.with("\($0) \(Self.looksAgain)", end) } ?? end
      let tell = desk.current.job(id: id)?.work?.goesNext != nil ? Self.with(Self.goesOn, whole) : whole
      if hasMore, let job, let work = job.work {
        Task {
          let own = await wrapUp(job, work, words) { !self.isCurrent(id, token) }
          await noteHowItIs(work, hasCommitted: own.hasCommitted)
          guard isCurrent(id, token) else { return }
          let goesOn = desk.current.job(id: id)?.work?.goesNext != nil
          if !goesOn { drop(id, token) }
          update(id, state: .done, tell: Self.with(own.words, tell))
          left(id, true)
          goOnAfter(id, held: goesOn ? token : nil)
        }
        return
      }
      update(id, state: .done, tell: tell)
    case .failed(let why):
      if let folder { records.change(folder) { $0.used = .now } }
      cutOff.withLock { $0[ended.session] = .now }
      // It may have stopped for a reason that lasts: the owner decides again.
      takeBack(id)
      update(id, state: .failed, tell: Self.with(job?.work.map(Self.unfinished) ?? "", why))
    case .gone: update(id, state: .failed, tell: "Its conversation has gone.")
    }
    if case .finished(let words) = end { keepVersion(id, words) } else { keepVersion(id) }
    if let work = job?.work { Task { await noteHowItIs(work) } }
    left(id, true)
    goOnAfter(id, held: goesOn ? token : nil)
  }

  /// Sosia's own words after others. They are never the ones cut off.
  private static func with(_ own: String, _ words: String) -> String {
    own.isEmpty ? words : JobBoard.cut(words, JobBoard.stepLimit - own.count - 1) + " " + own
  }

  /// The agent's last words on one line, without the marks of Markdown: they are read aloud too.
  static func plain(_ words: String) -> String {
    let lines = words.split(separator: "\n").map { line in
      line.replacing(#/^\s*(#+|[-*+>])\s+/#, with: "").replacing(#/\[([^\]]+)\]\([^)]*\)/#) { $0.output.1 }
    }
    return Notebook.oneLine(lines.joined(separator: "\n")).replacing("**", with: "").replacing("`", with: "")
  }
}
