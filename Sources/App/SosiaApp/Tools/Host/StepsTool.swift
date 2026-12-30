import Brain
import Eyes
import Safety

/// Several steps in one go: the `do` tool (plan 67).
nonisolated extension SosiaToolHost {
  /// The `do` tool: a short list of steps, each found on a fresh look and sent through the same gate as any other.
  func doSteps(_ args: ToolArgs) async throws -> ToolResult {
    let because = try args.because()
    guard let listed = try args.objects("steps", limit: ListedStep.limit), !listed.isEmpty else {
      throw Failure("bad_args: steps is required")
    }
    // Every step is read before the first is done: a list with a mistake in it does nothing.
    let steps = try listed.map { try ListedStep(ToolArgs($0, known: ListedStep.names)) }
    let finishing = try args.object("finish").map { try Self.finishing(ToolArgs($0, known: ["did", "checks"])) }
    return try await runSteps(steps, because: because, finishing: finishing)
  }

  /// Does a list, then what `finish` does if it ends the job. `more`: what to tell the model when it stops early.
  func runSteps(
    _ steps: [ListedStep], because: Provenance, finishing: (did: String, checks: [DoneCheck])?,
    isQuiet: Bool = false, rest: (_ from: Int) -> String? = { _ in nil }, ended: (StepRunner.End) -> Void = { _ in }
  ) async throws -> ToolResult {
    state.withLock { ($0.listing, $0.lastDone, $0.finishedPlan) = (true, nil, false) }
    defer { state.withLock { ($0.listing, $0.lastDone) = (false, nil) } }
    var last: (step: Step, after: AfterStep)?
    // The owner's words since end the list where it is: they may change what comes next.
    let heard = parts.userWords()
    var spoke = false
    var answers: [String] = []
    let settleLast = {
      guard
        let done = self.state.withLock({ state in
          defer { state.lastDone = nil }
          return state.lastDone
        })
      else { return }
      let (after, settled) = await self.settle(after: done, always: true)
      self.logAfter(done.step, after, settled: settled, look: nil, frame: nil)
      last = (done.step, after)
    }
    let runner = StepRunner(
      hooks: StepRunner.Hooks(
        look: { try await self.look(self.frontApp(), isWhole: true) }, settle: settleLast,
        act: { tool, arguments in
          do {
            guard let names = ToolSchemas.argumentNames[tool] else { return .error("unknown_tool: \(tool)") }
            let step = try await self.step(tool, ToolArgs(arguments, known: names))
            let answer = Self.pausedWords(await self.perform(step, approved: false))
            if !answer.endsBatch, case .text(let words)? = answer.content.first { answers.append(words) }
            return answer
          } catch {
            return .error(Failure.words(error))
          }
        },
        goesOn: {
          // The owner's input pauses a task only while its step acts; its next step waits until they are idle.
          let halt = self.parts.stop.halted
          guard !Task.isCancelled, halt == nil || (self.task != nil && halt == .userTookOver) else { return false }
          guard self.parts.userWords() == heard else {
            spoke = true
            return false
          }
          return await self.parts.turnConfirmed()
        }, tick: { await self.tick($0) }))
    let end = await runner.run(steps, because: because.rawValue)
    ended(end)
    // What each step's own result said, such as that nothing changed.
    var words =
      StepRunner.words(end, steps, isQuiet: isQuiet)
      + (answers.isEmpty || isQuiet ? "" : "\nTheir results: " + answers.joined(separator: "; "))
    let halt = task != nil && parts.stop.halted == .userTookOver ? nil : parts.stop.halted
    if parts.userWords() != heard { spoke = true }
    // What is left is for a step that didn't fit, or the owner's words between two: never after a no or Stop.
    if halt == nil, spoke || Self.didntFit(end), let left = rest(end.doneCount(of: steps.count)) {
      words += "\n" + left
    }
    let isOver = if case .halted = end { true } else { halt != nil }
    if isOver, !spoke || halt != nil { return .notDone(haltWords() + "\n" + words) }
    if spoke { return .notDone(Self.spokeWords + "\n" + words) }
    var said: [ToolContent] = [.text(words)]
    var failed = false
    if case .stopped(_, _, let answer?) = end {
      said += answer.content
      failed = answer.isError
      // A failed step's answer has its look already; Stop and a takeover want none.
      if answer.content.count > 1 {
        return ToolResult(content: said, isError: answer.isError, endsBatch: true)
      }
    }
    await settleLast()
    // A task's own app: the owner's is in front again by now (plan 34).
    let look = await report("now:", app: task.flatMap(Self.runningApp) ?? last?.step.app, after: last?.after)
    if let finishing {
      let words =
        end == .done
        ? await check(finishing.did, finishing.checks, isQuiet: isQuiet) : "finish wasn't run, as the list stopped"
      said.append(.text(words))
    } else if end == .done, state.withLock({ $0.finishedPlan }), let words = toCheckWords() {
      said.append(.text(words))
    }
    return ToolResult(content: said + look.content, isError: failed, endsBatch: end != .done)
  }

  /// The list ended because a step didn't match the app as it is, not because of a rule or the owner.
  private static func didntFit(_ end: StepRunner.End) -> Bool {
    switch end {
    case .done, .halted: return false
    case .unexpected: return true
    case .stopped(_, _, let answer):
      guard let answer else { return true }
      guard answer.isError, case .text(let words)? = answer.content.first else { return false }
      return !["blocked", "fenced", "outside"].contains { words.hasPrefix($0) }
    }
  }

  static let wroteWords =
    "superseded: the user wrote to you first, so this wasn't done; their words come next. If they change nothing, look "
    + "and do it again"

  static let spokeWords =
    "the user spoke, so the list ended here; their words come next. If they change nothing, look and carry on"

  /// A step of a list finished this item of the checklist.
  private func tick(_ item: Int) async {
    state.withLock { state in
      guard var plan = state.plan, (try? plan.apply([.done(item)])) != nil else { return }
      state.plan = plan.isFinished ? nil : plan
      state.finishedPlan = plan.isFinished
      state.planCarried = false
    }
    await showPlan()
  }

  /// The action log's line for what a done step's result waited for: the tool, the action and the times; no app,
  /// control or text (plan 33).
  static func afterEntry(
    tool: String, action: String?, settled: Duration?, how: SettleRule.Outcome? = nil, look: Duration?,
    frame: Duration?
  ) -> ActionLogEntry {
    ActionLogEntry(
      kind: "after", tool: tool, action: action, result: "ok",
      after: ActionLogEntry.After(
        settleMs: settled?.wholeMilliseconds, settle: how?.rawValue, lookMs: look?.wholeMilliseconds,
        frameMs: frame?.wholeMilliseconds))
  }

  /// The halt since `mark`, logged, as the model's tool result; nil if the step may go on.
  func halted(
    since mark: StopController.Ticket, _ step: Step, _ verdict: RiskVerdict, confirm: String?
  ) async -> ToolResult? {
    do {
      try parts.stop.check(mark)
      return nil
    } catch {
      await log(step, verdict, confirm: confirm, result: error == .stopped ? "stopped" : "pause_by_user")
      return .notDone(error.words)
    }
  }
}
