import AXKit
import Brain
import Foundation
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
  /// own words. A task needs the user only with a question.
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
      case .tell:
        let name = try args.requiredString("id")
        guard let job = jobs.current.job(named: name) else {
          throw Failure(JobBoard.Failure.unknown(name).words)
        }
        try refuseResearchCard(name)
        if job.work != nil, !job.state.isOpen {
          throw Failure(
            "not_running: \(job.name) isn't at work; hand_over carry_on, with their words as job, goes on with it")
        }
        let words = parts.latestWords()
        guard !words.isEmpty, let runner = parts.runner, await runner.tell(job.id, words) else {
          throw Failure("not_running: task \(job.name) isn't running on its own; start a new one if the user wants")
        }
        return .text("ok: task \(job.name) has the user's words")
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
