import AXKit
import Brain
import Eyes
import Safety

/// The chat a message goes into: looked at again before it is sent (plan 80).
nonisolated extension SosiaToolHost {
  // MARK: - The chat a message goes into (plan 80)

  /// The chat a message's step sends into, as it is now; nil when its window can't be read.
  private func readChat(for step: Step) async -> ChatView? {
    await window(of: step.app).map { ChatView($0, target: step.facts, at: step.frame) }
  }

  func window(of app: AppInfo?) async -> UISnapshot? {
    if let peek = parts.peek { return await peek(app) }
    guard let app else { return nil }
    return await parts.snapshotter.peek(at: app)
  }

  /// How long what Sosia looked at is still held against a message.
  static let keptChatLife: Duration = .seconds(300)

  /// The chat as it was when the message in its field was written, or else as the model last saw it.
  func chatWrittenOn(in app: AppInfo?) -> ChatView? {
    state.withLock { state in
      [state.writtenOn, state.lookedAt].compactMap { $0 }
        .first { $0.pid == app?.pid && .now - $0.at < Self.keptChatLife }?.chat
    }
  }

  /// Keeps the chat the model has just been shown. Not called for the looks Sosia takes for itself, such as those between
  /// the steps of a list: the model doesn't see those.
  func keepLookedAt(_ snapshot: UISnapshot) async {
    // Only where there is a chat to keep: a second look costs a few hundredths of a second.
    let facts = TargetFacts(bundleID: snapshot.app.bundleID)
    guard snapshot.scope == .window, ChatView(snapshot, target: facts).isChat,
      var chat = await window(of: snapshot.app).map({ ChatView($0, target: facts) })
    else { return }
    // What is in the field may be half written.
    chat.draft = nil
    state.withLock { $0.lookedAt = KeptChat(pid: snapshot.app.pid, chat: chat) }
  }

  /// Before Sosia writes in a chat: what the model last saw is what it answers. More words after those in the field don't
  /// move that on, so what came between them is still news.
  func willWrite(_ step: Step) async {
    guard var now = await readChat(for: step) else { return }
    let isMore = if case .type = step.kind { now.draft != nil } else { false }
    now.draft = nil
    let pid = step.app?.pid
    state.withLock { state in
      if isMore, let written = state.writtenOn, written.pid == pid { return }
      let looked = state.lookedAt.flatMap { $0.pid == pid ? $0 : nil }
      state.writtenOn = looked ?? KeptChat(pid: pid, chat: now)
    }
  }

  /// The message went, or the owner said no: the next one is written on a look of its own.
  func forgetChat() {
    state.withLock { ($0.writtenOn, $0.lookedAt) = (nil, nil) }
  }

  /// The question before a message is sent, and the chat it was asked about. `since`: the chat Sosia wrote it for, so what
  /// came meanwhile is in the first question already.
  func question(for step: Step, _ plain: String, since: ChatView?) async -> (String, ChatView?) {
    let app = step.app?.name ?? step.facts.appName
    let isPlainSend = RiskRules.isPlainSend(step.proposed)
    guard let now = await readChat(for: step) else {
      return (ChatView(unreadable: step.facts).question(plain, app: app, isPlainSend: isPlainSend), nil)
    }
    let words = now.question(plain, app: app, isPlainSend: isPlainSend, after: since?.change(to: now))
    return (words, now)
  }

  /// How many times one message is asked about again, in a chat that never rests.
  static let sendQuestions = 5

  /// The last look before a message goes: anything the owner hasn't seen is shown, and asked about, before it is sent.
  /// Gives what to tell the model when it isn't sent after all, and the owner's answer when they were asked.
  func lookAgain(
    _ step: Step, _ verdict: RiskVerdict, _ chat: ChatView, since mark: StopController.Ticket, heard: String
  ) async -> (refusal: ToolResult?, answered: ConfirmAnswer?) {
    var seen = chat
    var answered: ConfirmAnswer?
    let button = if case .confirm(_, let button, _) = verdict { button } else { "Send" }
    let plain = RiskRules.describe(step.proposed)
    for turn in 0...Self.sendQuestions {
      let now = await readChat(for: step)
      let change = now.map { seen.change(to: $0) } ?? ChatView.Change(isLost: true)
      if change.isNothing { return (nil, answered) }
      // A question takes the keyboard, so the app comes to the front for it.
      if step.isBehind { return (Self.needsFront, nil) }
      if turn == Self.sendQuestions { break }
      let words = (now ?? seen).question(
        plain, app: step.app?.name ?? step.facts.appName, isPlainSend: RiskRules.isPlainSend(step.proposed),
        after: change)
      let answer = await parts.broker.ask(
        summary: confirmSummary(words), button: button, reason: "the chat changed",
        actionHash: ActionHash.of(step.hashParts + ["again"]), frame: step.frame)
      answered = answer
      guard answer == .confirmed else {
        await log(step, verdict, confirm: answer.rawValue, result: answer.rawValue)
        record(step, isDeclined: true)
        forgetChat()
        return (.notDone(Self.declined(answer) + tellNew(change)), answer)
      }
      // The window may have been dragged to another screen while the question waited (plan 28).
      if let refusal = await fenceRefusalAfterWait(step) {
        await log(step, verdict, confirm: answer.rawValue, result: "fenced")
        return (.error(refusal), answer)
      }
      await parts.typingEnds()
      if let halt = await halted(since: mark, step, verdict, confirm: answer.rawValue) { return (halt, answer) }
      guard !Task.isCancelled, parts.userWords() == heard else {
        await log(step, verdict, confirm: answer.rawValue, result: "superseded")
        return (.notDone(Self.wroteWords), answer)
      }
      // They were told it can't be read, and said yes.
      guard let now else { return (nil, answer) }
      seen = now
    }
    await log(step, verdict, confirm: answered?.rawValue, result: "chat_changing")
    return (.notDone(Self.chatNeverRests), answered)
  }

  static let chatNeverRests =
    "chat_changing: new messages kept coming in, so nothing was sent. The message is still in its field: tell the user, "
    + "and let them send it"

  /// What is new in the chat, for the model. It is screen text, so the provenance rule knows it too.
  func tellNew(_ change: ChatView.Change) -> String {
    guard !change.new.isEmpty else { return "" }
    let words = ChatView.quote(change.new)
    pasted(words)
    return ". The chat changed while they decided; new in it: \(words)"
  }

  /// Waits for the screen after a step that shows its result late: an app that opens, or events, or with `always` any.
  func settle(after done: DoneStep, always: Bool) async -> (after: AfterStep, settled: Duration?) {
    let (step, before, end) = (done.step, done.before, done.end)
    var after = AfterStep(end: end, events: done.events && step.tool != "type")
    var settled: Duration?
    if step.tool == "open" || done.events || always {
      // Let the app catch up before looking again: an app needs time to launch, and events take effect only when
      // the app draws, so wait until the screen settles (plan 16).
      if step.tool == "open" { try? await Task.sleep(for: .milliseconds(400)) }
      let shown = step.aim.flatMap { aim in Displays.current().first { $0.frame.contains(aim) } } ?? (try? display(0))
      if let shown {
        // A step's result shows in its own app. An app that is slow to open isn't in front yet, so for one the whole
        // display is watched until it is.
        let app =
          step.isBehind
          ? step.app ?? step.opens.map(Self.opened)
          : step.tool == "open" ? Apps.front().flatMap { $0.pid == before.front ? nil : $0 } : step.app ?? Apps.front()
        after.settle = await parts.capture.settle(
          after: end, on: shown, app: app?.pid, since: before,
          rule: SettleRule(cap: parts.pace.current.settleCap))
        // From the step's end: an open's 400 ms wait is part of it.
        settled = ContinuousClock.now - end
      }
    }
    return (after, settled)
  }

  /// On a line of their own, so `scripts/timings.py` can say where a step's result waited (plan 33). Not waited for:
  /// the result goes back to the model at once.
  func logAfter(_ step: Step, _ after: AfterStep, settled: Duration?, look: Duration?, frame: Duration?) {
    let entry = Self.afterEntry(
      tool: step.tool, action: step.action, settled: settled, how: after.settle, look: look, frame: frame)
    Task { [log = parts.log] in await log.write(entry) }
  }
}
