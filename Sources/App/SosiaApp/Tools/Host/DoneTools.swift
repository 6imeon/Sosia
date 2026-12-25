import Brain
import Eyes
import Foundation
import Safety

/// Done means checked: `finish`, `history` and what was done (plan 70).
nonisolated extension SosiaToolHost {
  // MARK: - Done means checked (plan 70)

  /// Adds a step to the job's record: what it did, never what it typed.
  func record(_ step: Step, isDeclined: Bool = false) {
    guard step.tool != "scroll" else { return }
    let one = JobRecord.Step(
      words: RiskRules.summary(step.proposed), app: step.facts.appName ?? step.app?.name, isDeclined: isDeclined)
    state.withLock { state in
      state.job = parts.diary.add(one, to: state.job)
      state.isCheckedDone = false
      if !isDeclined { state.jobApp = step.tool == "open" ? nil : step.app ?? state.jobApp }
    }
  }

  /// Something done without the gate, for the job's record (plan 73).
  func did(_ words: String, in app: String?) {
    state.withLock { state in
      state.job = parts.diary.add(JobRecord.Step(words: words, app: app), to: state.job)
      state.isCheckedDone = false
    }
  }

  /// The job under way, for what it changes.
  var jobNow: Int? { state.withLock { $0.job } }

  func isDeclined(_ service: String) -> Bool { state.withLock { $0.declined.contains(service) } }
  func decline(_ service: String) { state.withLock { _ = $0.declined.insert(service) } }

  /// For the tests, which have no hands: as if a job had just been checked and shown to be done.
  func checkedJob() { state.withLock { $0.isCheckedDone = true } }

  /// The job's steps are over: the next one begins another.
  func closeJob() {
    let job = state.withLock { state in
      defer { (state.job, state.askedToCheck, state.jobApp) = (nil, false, nil) }
      return state.job
    }
    parts.diary.close(job)
  }

  /// The `finish` tool: what was done, and what must be true if it was. Code looks, and says what it found.
  func finish(_ args: ToolArgs) async throws -> ToolResult {
    let (did, checks) = try Self.finishing(args)
    if parts.stop.halted == .stopped { return .notDone(StopController.Halt.stopped.words) }
    return .text(await check(did, checks))
  }

  static func finishing(_ args: ToolArgs) throws -> (did: String, checks: [DoneCheck]) {
    let did = Notebook.oneLine(try args.string("did") ?? "")
    guard !did.isEmpty, did.count <= JobDiary.didLimit else {
      throw Failure("bad_args: did says what was done, in \(JobDiary.didLimit) characters at most")
    }
    guard let listed = try args.objects("checks", limit: DoneCheck.limit), !listed.isEmpty else {
      throw Failure("bad_args: checks needs at least one thing that must be true")
    }
    return (did, try listed.map { try DoneCheck(ToolArgs($0, known: DoneCheck.names)) })
  }

  /// Looks afresh until everything holds, for up to 3 s: an app may take a moment to show what was done.
  /// `isQuiet`: the checks' own words aren't repeated.
  func check(_ did: String, _ checks: [DoneCheck], isQuiet: Bool = false) async -> String {
    let end = ContinuousClock.now + StepRunner.patience
    var found: [Checked] = []
    repeat {
      if !found.isEmpty { try? await Task.sleep(for: StepRunner.pause) }
      var looks: [UISnapshot?] = []
      if checks.contains(where: \.isOnScreen) {
        // The one in front last, so that its look is the one the model's next step goes by.
        let front = try? frontApp()
        let worked = state.withLock { $0.jobApp }.flatMap { $0.pid == front?.pid ? nil : $0 }
        for app in [worked, front].compactMap({ $0 }) { looks.append(try? await look(app)) }
      }
      found = checks.map { Checked(check: $0, held: $0.isOnScreen ? $0.held(in: looks) : $0.heldOnDisk()) }
    } while found.contains { $0.held != .yes } && ContinuousClock.now < end && parts.stop.halted == nil
      && !Task.isCancelled
    let job = state.withLock { $0.job }
    parts.diary.check(job, did: did, found)
    if let record = parts.diary.job(job) {
      let isShown = task == nil && (!record.isShownDone || record.doneCount >= JobDiary.worthALine)
      if isShown { await parts.screen.receipt(record) }
      if record.isShownDone { closeJob() }
      state.withLock { $0.isCheckedDone = record.isShownDone }
    } else if found.contains(where: { $0.held != .yes }) {
      state.withLock { $0.isCheckedDone = false }
    }
    if isQuiet { return "checked: \(found.count { $0.held == .yes }) of \(found.count) hold" }
    return Checked.words(found)
  }

  /// The `history` tool: what Sosia did, from its own records.
  func history(_ args: ToolArgs) throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: a task can't read what Sosia did") }
    let day: String?
    do {
      day = try args.string("day").map { said throws(JobDiary.BadDay) in try parts.diary.dayName(said) }
    } catch is JobDiary.BadDay { throw Failure("bad_args: day is today, yesterday, a weekday or YYYY-MM-DD") }
    let told = parts.diary.told(day: day, words: try args.string("words"))
    // The names in it came from the screen, so an address or an amount there still asks.
    pasted(told)
    return .text(told)
  }
}
