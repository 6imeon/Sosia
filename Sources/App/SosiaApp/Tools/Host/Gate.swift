import AXKit
import AppKit
import Brain
import Carbon
import Foundation
import Hands
import Safety

/// The gate every acting tool goes through: the risk rules, the owner's yes, then the hands, then the log (SPEC §11).
nonisolated extension SosiaToolHost {
  /// This many words in a row that are on the screen and not the owner's mark a line as from the screen.
  static let screenRun = 4

  /// The context for a step, with what names the things it touches when the owner has said "never" about any (plan 68).
  private func safetyContext(for step: Step) async -> SafetyContext {
    var context = safetyContext()
    guard !context.never.isEmpty else { return context }
    if case .open(let app, _) = step.kind {
      // Opened by its bundle id, an app has a name too.
      let place = app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
      context.around = place.map { [FileManager.default.displayName(atPath: $0.path)] } ?? []
    } else if let hands = parts.hands {
      let around = await hands.surroundings(
        of: step.id, at: [step.aim, step.drop].compactMap { $0 } + step.touches, in: step.app)
      (context.around, context.aroundCut) = (around.texts, around.isCut)
    }
    return context
  }

  /// The hands first, when they are shared (plan 30), then the gate. The conductor goes ahead of any waiting task. A
  /// task waits until the owner has been idle a while and the conductor has no turn under way; a pause from the
  /// owner's input is then lifted. Its app comes forward for the step, and the owner's app goes back after.
  func perform(_ step: Step, approved: Bool) async -> ToolResult {
    // A task acts only in its own app: a point that lands in another app is refused.
    if let task, let app = step.app, !Self.isOwnApp(app, of: task) {
      return .error("outside: that is in \(app.name), not \(task.app); a task acts only in its own app")
    }
    let asked = ContinuousClock.now
    // Its app may be in front for a moment, on its way back from the last step.
    if let app = step.app, state.withLock({ $0.keeper }) != nil {
      for _ in 0..<10 where !isBehind(app) { try? await Task.sleep(for: .milliseconds(20)) }
    }
    var result = Self.needsFront
    var place = await whyInFront(step, approved: approved)
    if place == nil {
      result = await behind(step, asked)
      place = "went to the front"
    }
    if result == Self.needsFront {
      result = await withHands(bringing: step.app) { [place] in
        var step = await self.fresh(step)
        if self.task != nil { (step.waited, step.place) = (.now - asked, place) }
        return await self.gate(step, approved: approved)
      }
    }
    let keyed: Bool
    if case .key(let chord) = step.kind { keyed = chord.typesCharacter } else { keyed = false }
    state.withLock { state in
      state.typedLast = step.typed != nil && !result.endsBatch
      state.keyedLast = keyed && !result.endsBatch
      switch step.kind {
      case .key, .keys: break
      default: state.lastKey = nil
      }
    }
    return result
  }

  static let needsFront = ToolResult.notDone("needs_front")

  /// A task's step with its control read again, now that its turn has come: while it waited, the button may have become
  /// another, or the keyboard gone to a password field. The rules judge what is there now.
  private func fresh(_ step: Step) async -> Step {
    guard task != nil, ["ui_act", "type"].contains(step.tool), let hands = parts.hands, let app = step.app else {
      return step
    }
    var step = step
    if let id = step.id {
      guard let now = try? await hands.facts(of: id) else { return step }
      (step.facts, step.frame) = (now.facts, now.frame)
    } else if step.tool == "type" {
      step.facts = await hands.focusedFacts(in: app)
    }
    return step
  }

  /// Why a step can't be done behind the owner's app, in a word or two for the log; nil when it can (plan 76). Only a step
  /// nobody need be asked about: a question would take the keyboard from under the owner's hands.
  private func whyInFront(_ step: Step, approved: Bool) async -> String? {
    guard task != nil, parts.sharing != nil else { return "not a task" }
    guard step.behind != nil, let app = step.app ?? step.opens.map(Self.opened) else { return "no other way" }
    guard !approved, step.unbacked == nil,
      case .allow = RiskRules.evaluate(step.proposed, await safetyContext(for: step))
    else { return "it asks" }
    let (isHolding, isOnlyInFront) = state.withLock { ($0.holdingHands, $0.onlyInFront.contains(app.pid)) }
    if isHolding { return "within a step" }
    if isOnlyInFront { return "it did nothing behind" }
    return isBehind(app) ? nil : "in front already"
  }

  /// Does a task's step in its app where it is, while the owner works in theirs (plan 76), or says that it needs the front.
  private func behind(_ step: Step, _ asked: ContinuousClock.Instant) async -> ToolResult {
    guard let task, let app = step.app ?? step.opens.map(Self.opened), let act = step.behind,
      let sharing = parts.sharing
    else { return Self.needsFront }
    var step = step
    step.isBehind = true
    let stop = parts.stop
    let keeper = FrontKeeper(
      front: sharing.front, giveBack: task.giveBack, idle: sharing.idle,
      isOver: {
        let holder = sharing.lock.holder
        return stop.halted == .stopped || holder != nil && holder != .task(task.job)
      })
    let inFront: @Sendable () -> Void = { self.state.withLock { _ = $0.onlyInFront.insert(app.pid) } }
    let isPress = step.tool == "ui_act"
    let mayComeForward = step.tool != "type"
    step.run = { () throws(HandsError) in
      // A press or an open may bring its app forward by itself. Typing never does: there the owner came to it.
      if mayComeForward, let owners = sharing.front(), owners.pid != app.pid {
        // An app that only came forward as it opened can still be worked behind.
        let watch = Task { await keeper.keep(owners, over: app) { if isPress { inFront() } } }
        self.state.withLock { state in
          state.keeper?.cancel()
          state.keeper = watch
        }
      }
      do throws(HandsError) {
        let looked = self.state.withLock { $0.latest }.flatMap {
          $0.app.pid == app.pid ? Self.contents($0.render()) : nil
        }
        let done = try await act()
        // Many apps say nothing when they change: what the window shows decides. Typing reads its own field.
        if done.changed == false {
          let now = isPress ? (try? await self.look(app)).map { Self.contents($0.render()) } : looked
          if looked == nil || now == nil || now == looked { inFront() }
        }
        return done
      } catch {
        // The field can't be had while it is behind, and nothing was typed.
        if case .notFound = error { inFront() }
        throw error
      }
    }
    return await withHands(behind: app) { [step] in
      guard let front = sharing.front(), front.pid != app.pid else { return Self.needsFront }
      var fresh = await self.fresh(step)
      (fresh.waited, fresh.place) = (.now - asked, "behind")
      let result = await self.gate(fresh, approved: false)
      if result.isError, self.state.withLock({ $0.onlyInFront.contains(app.pid) }) { return Self.needsFront }
      if let watch = self.state.withLock({ $0.keeper }) {
        Task {
          try? await Task.sleep(for: FrontKeeper.longest)
          watch.cancel()
        }
      }
      return result
    }
  }

  /// The app an `open` step opens, as it runs now; one not yet running has no number.
  static func opened(_ app: (bundleID: String, name: String)) -> AppInfo {
    Apps.running(named: app.bundleID) ?? AppInfo(pid: 0, bundleID: app.bundleID, name: app.name)
  }

  /// Another app than this one is in front.
  private func isBehind(_ app: AppInfo) -> Bool { parts.sharing?.front().map { $0.pid != app.pid } ?? false }

  /// What a window shows, to compare two looks: without the first line, which has the time the look took, and without the
  /// controls' ids, which are new at each.
  static func contents(_ rendered: String) -> String {
    rendered.split(separator: "\n").dropFirst().map { $0.replacing(#/^\s*e\d+\s/#, with: "") }.joined(separator: "\n")
  }

  /// Holds the hands for a step behind the owner's app. It needn't wait for them to stop, nor for the conductor to be done
  /// hearing or speaking, as the noise of keys counts as hearing: only for a step of the conductor's to end.
  func withHands(behind app: AppInfo, _ body: () async -> ToolResult) async -> ToolResult {
    guard let sharing = parts.sharing, let task else { return Self.needsFront }
    let stop = parts.stop
    let granted = await sharing.lock.take(
      .task(task.job), ready: { true }, stillWanted: { stop.halted != .stopped })
    guard granted else { return .notDone(StopController.Halt.stopped.words) }
    state.withLock { $0.holdingHands = true }
    stop.behind(true)
    stop.liftTakeover()
    let result = await body()
    stop.behind(false)
    state.withLock { $0.holdingHands = false }
    sharing.lock.release(.task(task.job))
    return result
  }

  /// Runs `body` holding the hands, when they are shared. A task's `app` comes forward first, and the owner's goes
  /// back after unless their own input paused the step: then they are working where they are. A host that holds
  /// the hands already (a confirmed `ask_confirm` runs its step inside) runs the body as it is.
  func withHands(bringing app: AppInfo?, _ body: () async -> ToolResult) async -> ToolResult {
    guard let sharing = parts.sharing, !state.withLock({ $0.holdingHands }) else { return await body() }
    let holder: HandsHolder = task.map { .task($0.job) } ?? .conductor
    let stop = parts.stop
    let job = task?.job
    let granted = await sharing.lock.take(
      holder,
      ready: {
        guard sharing.idle.idle(for: sharing.quiet), !sharing.foreground.conductorBusy else { return false }
        // A step that brings the task's app forward waits until nobody works in front (plan 34). With no running
        // app, the step opens it, which brings it forward too.
        guard let job, let front = sharing.front(), front.pid != app?.pid else { return true }
        return sharing.foreground.mayBringForward(job, over: front)
      },
      stillWanted: { stop.halted != .stopped })
    guard granted else { return .notDone(StopController.Halt.stopped.words) }
    state.withLock { $0.holdingHands = true }
    var ownersApp: AppInfo?
    if let task {
      // From here the owner's input pauses the step, even while its app comes forward.
      stop.liftTakeover()
      if let front = Apps.front(), front.pid != app?.pid {
        ownersApp = front
        if let app {
          state.withLock { $0.keeper?.cancel() }
          await task.bringForward(app)
        }
      }
    }
    let result = await body()
    if let ownersApp, let task, stop.halted != .userTookOver, Apps.front()?.pid != ownersApp.pid {
      await task.bringForward(ownersApp)
    }
    state.withLock { $0.holdingHands = false }
    sharing.lock.release(holder)
    return result
  }

  /// The confirm row's words: a background task's question names its app, so the owner knows which one asks.
  func confirmSummary(_ summary: String) -> String {
    guard let task else { return summary }
    return "\(task.app) task: \(summary)"
  }

  /// Rules, then the confirm gate, then Hands, then the log. `approved`: the user already pressed Return for this
  /// exact step (ask_confirm with an action), so a confirm verdict doesn't ask again; a block still blocks.
  private func gate(_ step: Step, approved: Bool) async -> ToolResult {
    let action = step.proposed
    let context = await safetyContext(for: step)
    let verdict = Self.askingOwner(RiskRules.evaluate(action, context), step.unbacked, action)
    // It would ask after all: that is done in front, when the owner is idle.
    if step.isBehind {
      guard case .allow = verdict else { return Self.needsFront }
    }
    // Stopped, or the user took over: nothing more until their next turn.
    if let halt = parts.stop.halted {
      await log(step, verdict, confirm: nil, result: halt == .stopped ? "stopped" : "pause_by_user")
      return .notDone(halt.words)
    }
    // A step off the screen the owner limited Sosia to is refused before anything moves (plan 28).
    if let refusal = await fenceRefusal(step) {
      await log(step, verdict, confirm: nil, result: "fenced")
      return .error(refusal)
    }
    // Nor one out of the places of a presentation (plan 111).
    if let refusal = await stageRefusal(step) {
      await log(step, verdict, confirm: nil, result: "off_stage")
      return .error(refusal)
    }
    if task == nil, parts.present?.now?.isRunning == false { await parts.showWays.acting() }
    // The log says when only the owner's settings let a step through, so a step that went without asking can be
    // traced to them.
    var confirm: String? = RiskRules.allowedOnlyBySettings(action, verdict, context) ? Self.bySettings : nil
    // A message is sent only into the chat it was meant for, as the owner or Sosia last saw it (plan 80).
    let sends = RiskRules.sendsMessage(action)
    var chat = !sends ? nil : approved ? step.chat : chatWrittenOn(in: step.app)
    // Stop or a takeover while the pointer moves or the question waits ends the step, even if a new turn or wake
    // has lifted the halt by then.
    let mark = parts.stop.mark()
    switch verdict {
    case .block(let reason):
      await log(step, verdict, confirm: nil, result: "blocked")
      return .error("blocked: \(reason)")
    case .confirm, .allow:
      break
    }
    // A finished review's list would be on top of the page, with the keyboard (plan 110). What only plays or stops music needs no
    // room.
    if !step.isBehind, step.tool != "media", await parts.screen.makeRoom(),
      let halt = await halted(since: mark, step, verdict, confirm: nil)
    {
      return halt
    }
    // The ghost pointer goes first, so the user sees where the step will land, and before any question about it.
    // Behind the owner's app there is nothing to point at.
    if let aim = step.aim, !step.isBehind {
      await parts.screen.movePointer(aim)
      if let halt = await halted(since: mark, step, verdict, confirm: nil) { return halt }
    }
    switch verdict {
    case .block, .allow:
      break
    case .confirm(let summary, let button, let reason):
      if approved {
        confirm = ConfirmAnswer.confirmed.rawValue
      } else {
        var question = summary
        if sends { (question, chat) = await self.question(for: step, summary, since: chat) }
        let answer = await parts.broker.ask(
          summary: confirmSummary(question), button: button, reason: reason,
          actionHash: ActionHash.of(step.hashParts), frame: step.frame)
        confirm = answer.rawValue
        guard answer == .confirmed else {
          await log(step, verdict, confirm: confirm, result: answer.rawValue)
          record(step, isDeclined: true)
          if sends { forgetChat() }
          return .notDone(Self.declined(answer))
        }
        if let halt = await halted(since: mark, step, verdict, confirm: confirm) { return halt }
      }
      // The window may have been dragged to another screen while the question waited (plan 28).
      if let refusal = await fenceRefusalAfterWait(step) {
        await log(step, verdict, confirm: confirm, result: "fenced")
        return .error(refusal)
      }
      if let refusal = await stageRefusal(step) {
        await log(step, verdict, confirm: confirm, result: "off_stage")
        return .error(refusal)
      }
    }
    // The owner may have opened the field to type to Sosia since this step was let through (plan 69): it waits until they
    // are done, and what they sent may have ended its turn.
    let heard = parts.userWords()
    await parts.typingEnds()
    if let halt = await halted(since: mark, step, verdict, confirm: confirm) { return halt }
    guard !Task.isCancelled, parts.userWords() == heard else {
      await log(step, verdict, confirm: confirm, result: "superseded")
      return .notDone(Self.wroteWords)
    }
    if let chat {
      let (refusal, answered) = await lookAgain(step, verdict, chat, since: mark, heard: heard)
      if let refusal { return refusal }
      if let answered { confirm = answered.rawValue }
    }
    if RiskRules.writesMessage(action), !sends { await willWrite(step) }
    let held = await holdBefore(step)
    let tabs = await tabsBefore(step)
    let opening = await opensFirstWindow(step)
    let before = await parts.capture.before()
    let start = ContinuousClock.now
    let result: StepResult
    let end: ContinuousClock.Instant
    do {
      parts.willAct()
      if step.aim != nil, step.presses, !step.isBehind { await parts.screen.click() }
      result = try await step.run()
      end = ContinuousClock.now
    } catch {
      let ms = (ContinuousClock.now - start).wholeMilliseconds
      await cutShort(step, held, job: state.withLock { $0.job })
      if case .halted(let halt) = error {
        state.withLock { $0.wasOpening = opening }
        await log(step, verdict, confirm: confirm, result: halt == .stopped ? "stopped" : "pause_by_user", ms: ms)
        return .notDone(halt.words)
      }
      await log(step, verdict, confirm: confirm, result: "failed", ms: ms)
      return await withSnapshotAfterError(error.words, app: step.app)
    }
    await log(
      step, verdict, confirm: confirm, result: "ok", via: result.via.rawValue, ms: result.elapsed.wholeMilliseconds)
    if sends { forgetChat() }
    record(step)
    made(step, held, job: state.withLock { $0.job })
    findTab(tabs, after: step, isAsked: confirm != nil)
    // A player's state is the whole answer: no snapshot of the app is needed.
    if step.tool == "media" { return .text(result.words) }
    if step.isFollowed { return .text(result.words) }
    let done = DoneStep(step: step, before: before, end: end, events: result.via == .events)
    if state.withLock({ $0.listing }) {
      if task == nil {
        state.withLock { $0.lastDone = done }
      } else {
        // Its app goes back behind the owner's after each step, so what the step did is waited for while it is in
        // front.
        let (after, settled) = await settle(after: done, always: true)
        logAfter(step, after, settled: settled, look: nil, frame: nil)
      }
      return .text(result.words)
    }
    let (after, settled) = await settle(after: done, always: false)
    // What a task opened isn't in front to be looked at.
    let app = step.app ?? (task == nil ? nil : step.opens.flatMap { Apps.running(named: $0.bundleID) })
    let isFollowed = step.tool != "scroll" ? await isFollowedByLook() : false
    let (reported, look, frame) = await timedReport(result.words, app: app, after: after, isFollowed: isFollowed)
    logAfter(step, after, settled: settled, look: look, frame: frame)
    return reported
  }

  /// What the log's `confirm` says when the owner's settings let a step through.
  static let bySettings = "allowed_by_settings"

  /// The `risk` values `ask_confirm` takes, with the kind of step each names (plan 23). The rest always ask. The
  /// tool's schema lists them from here.
  nonisolated static let confirmRisks: KeyValuePairs<String, ApprovalKind?> = [
    "send": .messages, "post": .posting, "submit": .posting, "delete": .deleting, "agree": .agreeing,
    "quit": .closing, "command": .terminal, "pay": nil, "install": nil, "settings": nil, "other": nil,
  ]

  /// The model's own confirm (research §7.3). With an action, Return runs exactly that action and nothing else.
  /// No row shows only when the owner's settings let the named kind through and the rules, judging the real step,
  /// see a risk that the settings alone let through (plan 23). Without an action, it always asks: the model's own
  /// label can't be checked.
  func askConfirm(_ args: ToolArgs) async throws -> ToolResult {
    let summary = try args.requiredString("summary")
    let risk = try args.choice("risk", from: Set(Self.confirmRisks.map(\.key))) ?? "other"
    let kind = Self.confirmRisks.first { $0.key == risk }?.value ?? nil
    var button = risk == "other" ? "Go ahead" : risk == "command" ? "Run" : risk.capitalized
    var shown = String(summary.prefix(120))
    var reason = "the model asked first"
    var step: Step?
    var context = safetyContext()
    let labelLetThrough = kind.map { !context.asks($0) } ?? false
    if let action = try args.object("action") {
      let (tool, arguments) = try Self.confirmable(action)
      guard let names = ToolSchemas.argumentNames[tool] else { throw Failure("bad_args: unknown action.tool") }
      let inner = try await self.step(tool, try ToolArgs(arguments, known: names))
      context = await safetyContext(for: inner)
      // A step the rules block is never offered.
      let verdict = Self.askingOwner(RiskRules.evaluate(inner.proposed, context), inner.unbacked, inner.proposed)
      if case .block(let reason) = verdict {
        await log(inner, verdict, confirm: nil, result: "blocked")
        return .error("blocked: \(reason)")
      }
      // The settings let this kind through, and the rules see the real step as a kind they let through too. The
      // step's own log line says the settings allowed it.
      if labelLetThrough, RiskRules.allowedOnlyBySettings(inner.proposed, verdict, context) {
        return withNotes(await perform(inner, approved: false))
      }
      if case .confirm(_, let ruleButton, let ruleReason) = verdict {
        button = ruleButton
        if inner.unbacked != nil { reason = ruleReason }
      }
      // The row says what Return will really do, not what the model says it will.
      shown = RiskRules.describe(inner.proposed)
      if inner.unbacked != nil { shown = Self.withText(shown, inner.proposed) }
      step = inner
    }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    if let sending = step, RiskRules.sendsMessage(sending.proposed) {
      let (question, chat) = await question(for: sending, shown, since: chatWrittenOn(in: sending.app))
      shown = question
      step?.chat = chat
    }
    let answer = await parts.broker.ask(
      summary: confirmSummary(shown), button: button, reason: reason,
      actionHash: ActionHash.of(["ask_confirm", summary] + (step?.hashParts ?? [])), frame: step?.frame)
    let asked = RiskVerdict.confirm(summary: shown, button: button, reason: risk)
    guard answer == .confirmed else {
      if let step {
        await log(step, asked, confirm: answer.rawValue, result: answer.rawValue)
      } else {
        await parts.log.write(
          ActionLogEntry(
            kind: "cancelled", tool: "ask_confirm", risk: asked.name, confirm: answer.rawValue,
            result: answer.rawValue))
      }
      return .notDone(Self.declined(answer))
    }
    if step == nil {
      await parts.log.write(
        ActionLogEntry(tool: "ask_confirm", risk: asked.name, confirm: answer.rawValue, result: answer.rawValue))
    }
    // What it asked about leaves a page worth keeping.
    if step == nil {
      parts.openedTabs.change(.owners) { [job = task?.job] tab in tab.job == job && tab.purpose == .look }
    }
    guard let step else { return .text("confirmed: the user pressed Return; go ahead with exactly what you described") }
    return withNotes(await perform(step, approved: true))
  }

  /// The tool and arguments an `ask_confirm` action names. On Path B, `computer` carries one computer action, its
  /// member in `args.action`, translated as when the model calls it directly.
  nonisolated static func confirmable(_ action: JSONValue) throws -> (String, JSONValue) {
    let tool = action["tool"]?.string
    let arguments = action["args"] ?? [:]
    if let tool, ["ui_act", "click", "key", "type"].contains(tool) { return (tool, arguments) }
    guard tool == ComputerToolset.name, case .object(var input) = arguments, let member = input["action"]?.string
    else { throw Failure("bad_args: action.tool must be ui_act, click, key, type or computer") }
    input["action"] = nil
    let call = ToolCall(id: "confirm", name: member, arguments: .object(input), toolset: ComputerToolset.name)
    switch ComputerToolset.translate(call) {
    case .call(let sosia) where ["click", "key", "type"].contains(sosia.name): return (sosia.name, sosia.arguments)
    case .refuse(let words): throw Failure(words)
    default: throw Failure("bad_args: a confirmed computer action is a click, drag, type or key")
    }
  }

  private func withSnapshotAfterError(_ words: String, app: AppInfo?) async -> ToolResult {
    var result = await report(words, app: app)
    result.isError = true
    return result
  }

  func safetyContext() -> SafetyContext {
    SafetyContext(
      secureInputOn: IsSecureEventInputEnabled(), excluded: parts.excluded(), userWords: parts.userWords(),
      screenText: state.withLock { $0.routineText + "\n" + $0.screenText } + "\n" + parts.jobs.current.agentsWords,
      turnConfirmed: true,
      approvals: parts.approvals.current,
      recentWords: parts.recentWords(), otherAI: task != nil, typedJustBefore: state.withLock { $0.typedLast },
      never: parts.notebook?.nevers ?? [])
  }

  func log(
    _ step: Step, _ verdict: RiskVerdict, confirm: String?, result: String, via: String? = nil, ms: Int? = nil
  ) async {
    let frame = step.frame.map { [Int($0.minX), Int($0.minY), Int($0.width), Int($0.height)] }
    let target = ActionLogEntry.Target(
      role: step.facts.role, id: step.id?.description, frame: frame, secure: step.facts.isSecure)
    let kind =
      switch result {
      case "blocked", "stopped", "pause_by_user": result
      case ConfirmAnswer.cancelled.rawValue, ConfirmAnswer.timedOut.rawValue: "cancelled"
      default: "tool"
      }
    await parts.log.write(
      ActionLogEntry(
        kind: kind, tool: step.tool, action: step.action, app: step.facts.bundleID ?? step.app?.bundleID,
        target: target, typed: step.typed, copied: step.typed.map { Provenance.copiedRun($0, safetyContext()) },
        via: via, because: step.because.rawValue, risk: verdict.name,
        confirm: confirm, result: result, ms: ms, waitedMs: step.waited?.wholeMilliseconds, place: step.place))
  }
}
