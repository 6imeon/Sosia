import Brain
import Foundation
import Safety

/// Routines: kept, and run (plan 71).
nonisolated extension SosiaToolHost {
  // MARK: - Routines (plan 71)

  /// The `routine` tool: keeps a job just done and checked, does one again, or forgets one.
  func routine(_ args: ToolArgs) async throws -> ToolResult {
    guard let book = parts.routines, task == nil else { throw Failure("unavailable: there are no routines here") }
    guard let action = try args.choice("action", from: ["save", "run", "forget"]), let name = try args.string("name")
    else { throw Failure("bad_args: action and name are required") }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    if action == "run" { return try await runRoutine(name, book, args) }
    let routine: Routine
    let summary: String
    if action == "save" {
      // Only what was seen to work is kept: a routine made from a job that went wrong goes wrong each time.
      guard state.withLock({ $0.isCheckedDone }) else {
        throw Failure("not_checked: only a job that finish has just shown to be done can be kept")
      }
      let (when, inputs) = (try args.string("when") ?? "", try args.strings("inputs") ?? [])
      let steps = try args.objects("steps", limit: Routine.stepLimit) ?? []
      let checks = try args.objects("checks", limit: DoneCheck.limit) ?? []
      do throws(Routine.Bad) {
        routine = try Routine(name: name, when: when, inputs: inputs, steps: steps, checks: checks)
      } catch { throw Failure(error.words) }
      guard !book.isUnreadable(routine) else {
        throw Failure(
          "unreadable: a routine's file with that name is there, but it can't be read; keep this under another name, or "
            + "tell the user to put the file right (Settings → Memory)")
      }
      let old = book.written.first { $0.id == routine.id }
      let isFromScreen =
        try args.because() == .screen || Provenance.copiedRun(when, safetyContext()) >= Self.screenRun
      summary =
        (book.isOn ? "" : "Turn on routines. ") + (isFromScreen ? "From the screen, not from you. " : "")
        + (old.map { "Change the routine “\($0.name)”" + ($0.name == routine.name ? "" : " to “\(routine.name)”") }
          ?? "Keep the routine “\(routine.name)”")
        + ", \(routine.steps.count) step\(routine.steps.count == 1 ? "" : "s")"
        + (routine.when.isEmpty ? "?" : ", for “\(routine.when)”?")
        + (routine.inputs.isEmpty ? "" : " It will ask for \(routine.inputs.joined(separator: ", ")).")
    } else {
      guard let kept = book.named(name) else { throw Failure(Self.noRoutine(name, book)) }
      (routine, summary) = (kept, "Forget the routine “\(kept.name)”?")
    }
    let mark = parts.stop.mark()
    let answer = await parts.broker.ask(
      summary: summary, button: action == "save" ? "Keep" : "Forget", reason: "it lasts",
      actionHash: ActionHash.of(["routine", action, routine.id, Routine.mark(try routine.file)]), frame: nil)
    await parts.log.write(
      ActionLogEntry(
        kind: answer == .confirmed ? "act" : "cancelled", tool: "routine", action: action, risk: "confirm",
        confirm: answer.rawValue, result: answer.rawValue))
    guard answer == .confirmed else { return .notDone(Self.declined(answer)) }
    do {
      try parts.stop.check(mark)
      if action == "save" { try book.keep(routine) } else { try book.delete(routine) }
    } catch let halt as StopController.Halt {
      return .notDone(halt.words)
    } catch {
      throw Failure("unavailable: the routine's file couldn't be changed")
    }
    return .text(action == "save" ? "kept: the user can ask for “\(routine.name)” from now on" : "forgotten")
  }

  private static func noRoutine(_ name: String, _ book: RoutineBook) -> String {
    book.isOn
      ? "not_found: there is no routine called \(name)"
      : "off: the user's routines are off; they can turn them on in Settings → Memory"
  }

  /// Does a routine's steps one after another, with no model between them, then its checks. Each step takes the ordinary
  /// way, with its rules and questions.
  private func runRoutine(_ name: String, _ book: RoutineBook, _ args: ToolArgs) async throws -> ToolResult {
    guard let routine = book.named(name) else { throw Failure(Self.noRoutine(name, book)) }
    var values: [String: String] = [:]
    for one in try args.objects("values", limit: Routine.inputLimit) ?? [] {
      let pair = try ToolArgs(one, known: ["name", "value"])
      if let name = try pair.string("name"), let value = try pair.string("value") { values[name] = value }
    }
    let ready: (steps: [ListedStep], checks: [DoneCheck])
    do throws(Routine.Bad) { ready = try routine.filled(values) } catch { throw Failure(error.words) }
    // What it kept isn't what the owner says today: an address or an amount in it asks, as one on the screen does.
    // As kept, and as filled in: "{name}@acme.com" is an address only with the name in it.
    let kept = routine.words(with: values).joined(separator: "\n")
    state.withLock { $0.routineText = String(($0.routineText + "\n" + kept).suffix(Self.screenTextLimit)) }
    let because: Provenance = routine.isAsKept ? try args.because() : .screen
    // A changed file may be anybody's words: the model is told how far it got, and nothing that is in it.
    return try await runSteps(
      ready.steps, because: because, finishing: (routine.name, ready.checks), isQuiet: !routine.isAsKept
    ) { done in
      guard routine.isAsKept else {
        return "The routine's file was changed outside Sosia, so its steps aren't given here. Tell the user."
      }
      guard done < routine.steps.count else { return nil }
      let left = routine.steps[done...].compactMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) }
      return "The rest of the routine was: " + left.joined(separator: ", ")
        + "\nLook, and carry on yourself from there. If the app has changed, offer to save the routine again."
    }
  }

  /// A task that did several steps and never checked them is told to, once. Nil: it may report done.
  func uncheckedWords() -> String? {
    state.withLock { state in
      guard !state.askedToCheck, let job = parts.diary.job(state.job), job.checks.isEmpty,
        job.doneCount >= JobDiary.worthALine
      else { return nil }
      state.askedToCheck = true
      return "not_checked: call finish first, with what must be true in the app if the work is done; then report done"
    }
  }
}
