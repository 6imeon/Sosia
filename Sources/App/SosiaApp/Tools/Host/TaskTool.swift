import AXKit
import Brain
import Foundation
import Hands
import Safety

/// The `task` tool: background tasks started, told and stopped (plan 29).
nonisolated extension SosiaToolHost {
  /// Whether Stop has come, for a start to check as it takes its place (plan 55).
  var isHalted: @Sendable () -> Bool {
    let stop = parts.stop
    return { stop.halted != nil }
  }

  /// Starts, tells, updates, finishes or stops a task: a long piece of work in another app, shown as an icon beside
  /// the island. With a runner (plan 30), a started task runs in a session of its own, and tell passes it the user's
  /// own words, or what they agreed with Sosia after a click (plan 103). Look, ask and show say how a job handed over is
  /// going (plan 102). A task needs the user only with a question.
  func task(_ args: ToolArgs) async throws -> ToolResult {
    let action = try args.required("action", of: JobToolAction.self)
    let jobs = parts.jobs
    do {
      switch action {
      case .start:
        // After Stop no new task starts: a start racing Stop would hold the next session awake.
        if let halt = parts.stop.halted { return .notDone(halt.words) }
        let title = try args.requiredString("title")
        let app = try args.requiredString("app")
        if let runner = parts.runner, !runner.hasRoomForTask { throw Failure(JobRunner.Failure.full.words) }
        let found = parts.hands?.launcher.find(app)
        let bundleID = parts.bundleFor.map { $0(app) } ?? found.flatMap { Bundle(url: $0)?.bundleIdentifier }
        if let bundleID, parts.excluded().contains(bundleID) {
          throw Failure("refused: \(app) is an app Sosia never looks at or acts in, so a task can't run there")
        }
        // The owner's words are read first: words said while the hook question waits aren't the task's.
        let words = parts.recentWords()
        // The first task in a coding program's app offers its hook, on the confirm row (plans 31 and 50).
        var hookNote: String?
        if task == nil, let offer = parts.hookOffers.first(where: { $0.shouldAsk(for: bundleID) }) {
          hookNote = await offerHook(offer)
          if let halt = parts.stop.halted { return .notDone(halt.words) }
        }
        let name = Apps.running(named: app)?.name ?? found.map { $0.deletingPathExtension().lastPathComponent } ?? app
        let job = try jobs.change { board throws(JobBoard.Failure) in
          try board.start(title: title, app: name, bundleID: bundleID, startedBy: words)
        }
        guard let runner = parts.runner else {
          return .text("ok: task \(job.name) started: “\(job.title)” in \(job.app). Keep its step current with update.")
        }
        // The app's guide goes in the task's first message, as data (plan 32).
        let guide = parts.researcher?.guides.read(bundleID: bundleID, app: name)
        do {
          try await runner.start(
            JobSpec(
              id: job.id, title: job.title, app: job.app, bundleID: job.bundleID, words: words,
              guide: guide.map(GuideWords.fenced)), isHalted: isHalted)
        } catch {
          if error == .stopped, let halt = parts.stop.halted {
            jobs.remove(job.id)
            return .notDone(halt.words)
          }
          _ = try? jobs.change { board throws(JobBoard.Failure) in
            try board.update(job.name, step: JobWords.didntStart, state: .failed)
          }
          throw Failure(error.words)
        }
        let started =
          "ok: task \(job.name) started: “\(job.title)” in \(job.app). It runs on its own now, in a session of its own: "
          + "don't do its steps yourself. Pass on what the user says about it with tell."
        return .text(hookNote.map { started + " " + $0 } ?? started)
      case .tell: return try await tell(args)
      case .look, .ask, .show: return try await progress(action, args)
      case .update:
        let name = try args.requiredString("id")
        let state = try args.choice("state", of: JobToolState.self).flatMap { Job.State(rawValue: $0.rawValue) }
        let step = try args.string("step")
        let question = try args.string("question")
        let answers = try args.strings("answers") ?? []
        try refuseResearchCard(name)
        try refuseHandedCard(name)
        let job = try jobs.change { board throws(JobBoard.Failure) in
          try board.update(name, step: step, state: state, question: question, answers: answers)
        }
        if job.state == .needsYou {
          // With replies on screen the card opens by itself, so the reply needn't show the question again.
          let say =
            parts.replies.current == .onScreen
            ? "Its card opens by itself, so don't repeat the question in your reply"
            : "Say it once in your reply"
          return .text(
            "ok: task \(job.name) needs the user; its card shows the question. \(say); a click on an answer comes to "
              + "you as their choice.")
        }
        return .text("ok: task \(job.name) \(job.state.words)")
      case .done:
        let name = try args.requiredString("id")
        let step = try args.string("step")
        try refuseResearchCard(name)
        try refuseHandedCard(name)
        let job = try jobs.change { board throws(JobBoard.Failure) in try board.finish(name, step: step) }
        await parts.runner?.end(job.id)
        return .text("ok: task \(job.name) is done; its icon ticks, then leaves")
      case .stop:
        let name = try args.requiredString("id")
        let job = try jobs.change { board throws(JobBoard.Failure) in try board.stop(name) }
        await parts.runner?.end(job.id)
        return .text("ok: task \(job.name) stopped")
      }
    } catch let failure as JobBoard.Failure {
      throw Failure(failure.words)
    }
  }

  /// Passes something on to a task. What the owner has just said goes at once, in their words. What was agreed earlier Sosia
  /// writes out in `words`, and the owner sees it whole first: it may hold what a page said, and an agent runs commands by
  /// itself (plan 103).
  private func tell(_ args: ToolArgs) async throws -> ToolResult {
    let name = try args.requiredString("id")
    guard let job = parts.jobs.current.job(named: name) else { throw Failure(JobBoard.Failure.unknown(name).words) }
    try refuseResearchCard(name)
    if job.work != nil, !job.state.isOpen {
      throw Failure(
        "not_running: \(job.name) isn't at work; hand_over carry_on, with what they want as job, goes on with it")
    }
    let said = parts.latestWords()
    let isKept = try args.bool("kept") ?? false
    let isLater = try args.bool("when_done") ?? false
    if isLater, job.work == nil { throw Failure("bad_args: when_done is for a job handed over") }
    var words = try args.string("words").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    if let plain = try inOtherWords(args, words, for: job) {
      return try await passOn(plain.message, to: job, isLater: isLater, plain)
    }
    if words.isEmpty, isKept {
      guard let kept = job.agreed else { throw Failure("not_found: nothing is kept for \(job.name)") }
      // Whole already when it was kept.
      return try await passOn(kept, to: job, isLater: isLater, job.meant, isKept: true)
    }
    if words.isEmpty || OwnerRecord.contains(said, words) {
      guard !Self.saysOnlyToPassOn(said) else { throw Failure(Self.sayWhat) }
      if !isLater {
        guard !said.isEmpty, let runner = parts.runner, await runner.tell(job.id, said) else {
          throw Failure("not_running: task \(job.name) isn't running on its own; start a new one if the user wants")
        }
        return .text("ok: task \(job.name) has the user's words")
      }
      words = said
    }
    return try await passOn(words, to: job, isLater: isLater)
  }

  private func passOn(
    _ words: String, to job: Job, isLater: Bool, _ plain: InOtherWords? = nil, isKept: Bool = false
  ) async throws -> ToolResult {
    guard let runner = parts.runner else { throw Failure("not_running: task \(job.name) isn't running on its own") }
    guard plain != nil || isKept || words.count <= Self.handOverLimit else {
      throw Failure("bad_args: that is too long for the user to read whole; send it in two")
    }
    guard !Scripts.hasHidden(words) else { return .error("blocked: there are hidden characters in it") }
    let jobs = parts.jobs
    let keep = { (words: String?) in
      _ = try? jobs.change { board throws(JobBoard.Failure) in
        board.agree(job.id, words, as: words == job.agreed ? job.meant : plain)
      }
    }
    // Kept from here on: whatever the owner answers, nobody has to say it again.
    keep(words)
    let who = job.work?.agent.name ?? job.app
    let lead =
      Provenance.copiedRun(plain?.review?.ownWords ?? words, safetyContext()) >= Self.screenRun
      ? "Some of this is from the screen. " : ""
    let summary =
      isLater ? "Go on with this when “\(job.title)” is finished?" : "Send this to \(who) for “\(job.title)”?"
    var facts = plain?.facts(agreedLabel: "Message") ?? [AskedFact("Message", words)]
    if isLater, let work = job.work { facts += [AskedFact("How", work.agent.way), AskedFact("Uses", work.agent.uses)] }
    let no = await refused(
      "task", lead + summary, facts: facts, button: "Send", reason: "Sosia put these words together from the talk",
      hash: [isLater ? "after" : "send", job.name, words])
    if let no {
      // It couldn't be shown. Kept, it would only fail again.
      guard !no.isError else {
        keep(job.agreed)
        return no
      }
      var kept = no
      kept.content.append(.text("It is kept: never ask the user to say it again. To send it, tell with kept true."))
      return kept
    }
    if let folder = job.work?.folder { try bring(plain, into: folder) }
    if !isLater, await runner.send(job.id, words) {
      keep(nil)
      noteSent(plain, job.id)
      if let work = job.work { reviewWasSent(plain, to: work.folder, work.agent) }
      return .text("ok: \(job.name) has it")
    }
    guard job.work != nil else {
      throw Failure("not_running: \(job.name) isn't running any more; start a new task if the user wants it done")
    }
    // It finished while the card was up, or is just finishing. What the owner agreed to still gets there; after a Stop it
    // doesn't.
    guard let handovers = runner.handovers, handovers.goOn(job.id, whenDone: words, isHalted: isHalted) else {
      if let folder = job.work?.folder { takeAway(plain, from: folder) }
      throw Failure("not_running: \(job.name) has stopped. The words are kept: hand_over carry_on sends them")
    }
    if let work = job.work { reviewWasSent(plain, to: work.folder, work.agent, isWaiting: true) }
    return .text(
      isLater
        ? "ok: \(job.name) goes on with it when it is finished"
        : "ok: \(job.name) has just finished, so it goes on with it next")
  }

  /// What feels wrong to the owner, beside what it is called (plan 105). Nil when the model gave no term for it. Their exact
  /// words are read from what they said, so nothing on the screen can stand in for them.
  func inOtherWords(_ args: ToolArgs, _ words: String, for job: Job?) throws -> InOtherWords? {
    if args.has("review") { return try reviewToSend(args) }
    let terms = try terms(args)
    guard !terms.isEmpty else { return nil }
    let turns = try args.int("turns", in: 1...Self.turnLimit, default: 1)
    let last = parts.lastSaid(turns)
    guard last.count == turns || turns == 1 else {
      throw Failure(
        "bad_args: only the last \(last.count) are known since Sosia woke: give that as turns, and what they said before in "
          + "words, as you remember it")
    }
    let said = last.filter { !Self.saysOnlyToPassOn($0) }.joined(separator: "\n")
    guard !said.isEmpty else {
      throw Failure("say_what: their last sentence doesn't say what is wrong. Give turns, to reach the one that does")
    }
    let isTheirs = words.isEmpty || OwnerRecord.contains(said, words)
    guard said.count <= InOtherWords.saidLimit, isTheirs || words.count <= Self.handOverLimit else {
      throw Failure("bad_args: that is too long for the user to read whole; send it in two")
    }
    // Only what was sent under the same term: another complaint isn't "still" there.
    var before: [InOtherWords.Term] = []
    if try args.bool("still") ?? false {
      let all = (job?.work?.sent ?? []).flatMap(\.terms)
      before = terms.compactMap { term in all.last { $0.called.lowercased() == term.called.lowercased() } }
    }
    return InOtherWords(said: said, agreed: isTheirs ? nil : words, terms: terms, before: before)
  }

  private func terms(_ args: ToolArgs) throws -> [InOtherWords.Term] {
    let given = try args.objects("terms", limit: InOtherWords.termLimit) ?? []
    return try given.map { fields in
      let text = { (key: String, limit: Int) throws in
        let text = fields[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard text.count <= limit else { throw Failure("bad_args: \(key) is at most \(limit) characters") }
        return text.isEmpty ? nil : text
      }
      guard let called = try text("called", InOtherWords.calledLimit) else {
        throw Failure("bad_args: each of the terms needs called")
      }
      return .init(
        called: called, couldBe: try text("could_be", InOtherWords.couldBeLimit),
        place: try text("where", InOtherWords.placeLimit))
    }
  }

  static let turnLimit = 4

  /// Remembered with the job, for "it still slides".
  func noteSent(_ plain: InOtherWords?, _ id: Int) {
    guard let plain else { return }
    _ = try? parts.jobs.change { board throws(JobBoard.Failure) in board.sent(id, [plain]) }
  }

  static let sayWhat =
    "say_what: the user's sentence only says to pass something on. Put what you two agreed in words, whole: every wish of theirs "
    + "and nothing else. They see it before it goes. Never ask them to say it again"

  /// "Tell Claude that", "yes, send it the list": there is nothing in it to send.
  static func saysOnlyToPassOn(_ said: String) -> Bool {
    let words = OwnerRecord.words(said)
    return words.contains { passing.contains($0) } && words.allSatisfy { passing.contains($0) || pointing.contains($0) }
  }

  private static let passing: Set<String> = ["tell", "pass", "send", "give"]
  private static let pointing: Set<String> = Set(
    CodeAgent.allCases.flatMap { OwnerRecord.words($0.name) }
      + [
        "yes", "yeah", "yep", "ok", "okay", "please", "sosia", "it", "him", "her", "them", "to", "the", "that", "this",
        "those",
        "these", "all", "of", "on", "list", "agent", "now", "go", "ahead", "do", "and", "what", "we", "ve", "i",
        "agreed", "said",
        "talked", "discussed", "decided", "just", "everything", "about", "changes", "can", "could", "you", "then", "so",
        "message",
        "job", "task", "words", "along", "for", "me", "a",
      ])

  /// A research card reports on its own and is told nothing (plan 32): only its Stop is the conductor's.
  private func refuseResearchCard(_ name: String) throws {
    guard let job = parts.jobs.current.job(named: name), parts.researcher?.isResearching(job.id) == true else { return }
    throw Failure("refused: \(name) is a research card; it reports on its own. Stop it with stop if the user asks")
  }

  /// A handed-over job says for itself how it is (plan 87): it is only told and stopped.
  private func refuseHandedCard(_ name: String) throws {
    guard parts.jobs.current.job(named: name)?.work != nil else { return }
    throw Failure("refused: \(name) is a job handed over; it reports on its own. Use tell or stop")
  }

  /// Asks once whether to add a coding program's hook, holding the hands as every question does (plan 31). Nil when Stop
  /// came first.
  private func offerHook(_ offer: HookOffer) async -> String? {
    var note: String?
    let entry = "\(offer.tool.rawValue)_hook"
    _ = await withHands(bringing: nil) {
      let reply = await self.parts.broker.ask(
        summary: offer.question, button: HookOffer.button, reason: offer.reason,
        actionHash: ActionHash.of([entry, "add"]), frame: nil)
      await self.parts.log.write(
        ActionLogEntry(tool: entry, risk: "confirm", confirm: reply.rawValue, result: reply.rawValue))
      // Esc is the owner's no; Stop or a cancelled turn is not.
      let ownersOwn = self.parts.stop.halted == nil && !Task.isCancelled
      let said = offer.answered(reply, ownersOwn: ownersOwn)
      note = said
      return .text(said)
    }
    return note
  }
}
