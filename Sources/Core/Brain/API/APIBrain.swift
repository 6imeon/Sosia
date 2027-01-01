import Foundation
import os

/// A generic type can't hold it.
private let log = Logger(subsystem: "app.sosia", category: "brain-api")

/// A model reached over HTTPS with the owner's key (SPEC §7.1, §7.4; plans 09 and 49). Sosia keeps the conversation.
/// Every tool call, a maker's own computer actions included, goes to the `ToolHost`, so the gate, rules, confirm row,
/// Stop and action log apply to all of them. What differs between makers is in `Format`. "Research" below is
/// docs/research/claude-api-brain.md, unless another is named.
actor APIBrain<Format: APIFormat>: Brain {
  /// Reads the API key from the Keychain, for one request. Nil when none is saved. Called off the actor.
  typealias KeySource = @Sendable () -> String?

  nonisolated let maker: String

  /// The conversation and how it is written.
  private var format: Format
  private let host: any ToolHost
  private let key: KeySource
  private let transport: any APITransport
  private let limits: APILimits
  private let spoken: APISpoken
  /// The model has answered this brain once: a refusal from now on is not about the request's parts.
  private var answered = false
  /// The conversation was let go: the next turn brings the recap.
  private var lostConversation = false

  private let sends = SendOrder()

  /// Answers to tool calls the last turn still owes, sent first in the next user message (research §5).
  private var owed: [JSONValue] = []

  private struct Turn {
    let sequence: Int
    let continuation: AsyncStream<BrainEvent>.Continuation
    var task: Task<Void, Never>?
  }

  private var turn: Turn?
  /// The user's words while the turn works, for the next request (plan 17).
  private var steers: [TurnInput] = []
  /// The turn's last words didn't end in a space, so the next response's first words need one.
  private var wordsNeedSpace = false
  /// The turn has waited for the user (plan 26), so it may take `waitingRounds`.
  private var waited = false

  /// The tool calls of the response being answered, and the results so far, so an interrupt can answer the rest.
  private struct Batch {
    let uses: [ToolUse]
    var results: [JSONValue?]
    /// The call running now.
    var running: String?
  }

  private var batch: Batch?

  /// Calls of the reply still arriving that run already (plan 98), in order, one after another.
  private var early: [Early] = []
  /// The one of them running now.
  private var earlyRunning: String?
  /// The reply has a call that must wait, so no more of it starts early.
  private var earlyClosed = false
  /// What ran early in a reply that was lost: the model is told at the next turn.
  private var ranBefore: String?

  private struct Early {
    let use: ToolUse
    let task: Task<ToolResult, Never>
    var result: ToolResult?
  }

  init(format: Format, host: any ToolHost, key: @escaping KeySource, transport: any APITransport) {
    maker = format.maker
    limits = format.limits
    spoken = format.spoken
    self.format = format
    self.host = host
    self.key = key
    self.transport = transport
  }

  // MARK: - Brain

  /// Nothing to start: each turn is one HTTPS request.
  func prepare() async throws {
    guard !sends.isClosed else { throw BrainFailure(spoken.closed) }
  }

  nonisolated func send(_ input: TurnInput) -> AsyncStream<BrainEvent> {
    let (stream, continuation) = AsyncStream<BrainEvent>.makeStream()
    let sequence = sends.next()
    // Holds the brain until `.done`, as on Path A; the stream drops this closure when it ends.
    continuation.onTermination = { reason in
      guard case .cancelled = reason else { return }
      self.sends.abandon(sequence)
      Task { await self.stopIfRunning(sequence) }
    }
    Task { await self.begin(input, sequence: sequence, continuation: continuation) }
    return stream
  }

  /// Queued for the next request: after the tool results if the model is acting, or as the next user message if it
  /// has just finished (plan 17).
  func steer(_ input: TurnInput) async -> Bool {
    guard !sends.isClosed, turn != nil else { return false }
    steers.append(input)
    log.info("steer")
    return true
  }

  func interrupt() async {
    sends.stopAll()
    stopCurrentTurn()
  }

  func shutdown() async {
    sends.close()
    stopCurrentTurn()
  }

  // MARK: - Turns

  private func begin(_ input: TurnInput, sequence: Int, continuation: AsyncStream<BrainEvent>.Continuation) {
    guard sends.isWanted(sequence) else { return sends.end(sequence, continuation, .interrupted) }
    stopCurrentTurn()
    turn = Turn(sequence: sequence, continuation: continuation)
    turn?.task = Task { await self.run(input, sequence: sequence) }
  }

  private func stopIfRunning(_ sequence: Int) {
    if turn?.sequence == sequence { stopCurrentTurn() }
  }

  /// Stops the running turn at once: its request and tools are cancelled, and the calls it owes are answered in
  /// the next turn. Nothing waits for the model (SPEC §11).
  private func stopCurrentTurn() {
    guard let current = turn else { return }
    log.info("interrupt")
    current.task?.cancel()
    if let batch {
      // One that ran early may be done though its answer isn't taken yet.
      let running = earlyRunning ?? batch.running.flatMap { result(ofEarly: $0) == nil ? $0 : nil }
      for (index, use) in batch.uses.enumerated() {
        // The running call may already have acted, so the model is told to look before doing it again.
        let words = use.id == running ? APINotes.interruptedWhileRunning : APINotes.interrupted
        owed.append(
          batch.results[index] ?? result(ofEarly: use.id).map { format.answer(use, $0) } ?? format.notRun(use, words))
      }
      if let running, running != earlyRunning {
        current.continuation.yield(.toolFinished(id: running, ok: false))
      }
      self.batch = nil
    } else {
      noteEarly()
    }
    endTurn(.interrupted)
  }

  private func isCurrent(_ sequence: Int) -> Bool {
    turn?.sequence == sequence && !Task.isCancelled
  }

  private func emit(_ event: BrainEvent) {
    turn?.continuation.yield(event)
  }

  private func endTurn(_ end: TurnEnd) {
    guard let current = turn else { return }
    letGoOfEarly()
    turn = nil
    batch = nil
    // Steers still queued here go with the turn: it ended on Stop, a refusal, a failure or the step limit, and the
    // user hears which.
    steers = []
    sends.end(current.sequence, current.continuation, end)
  }

  // MARK: - One turn

  private func run(_ input: TurnInput, sequence: Int) async {
    // Stopped before it began: the stop has ended it, and its words mustn't reach the history.
    guard isCurrent(sequence) else { return }
    if let problem = format.modelProblem {
      log.error("the model setting is not a full model id")
      return endTurn(.failed(problem))
    }
    var input = input
    if lostConversation { input.addRecap() }
    lostConversation = false
    if let ranBefore { input.note = [ranBefore, input.note].compactMap { $0 }.joined(separator: "\n") }
    ranBefore = nil
    format.add(answers: owed, inputs: [input])
    owed = []
    wordsNeedSpace = false
    var rounds = 0
    waited = false
    var limit: Int { waited ? max(limits.rounds, limits.waitingRounds) : limits.rounds }
    while isCurrent(sequence) {
      rounds += 1
      let outcome = await respond(sequence: sequence)
      guard isCurrent(sequence) else { return }
      let reply: APIReply
      switch outcome {
      case .failed(let words): return endTurn(.failed(words))
      case .refused:
        if format.dropsWhatWasRefused { startAfresh() }
        return endTurn(.refused)
      case .reply(let finished): reply = finished
      }
      switch reply.stop {
      case .refused:
        // The partial isn't kept. For Claude the turn's user message stays last, and the next turn joins it
        // (research §5).
        log.info("refused")
        noteEarly(withInputs: false)
        if format.dropsWhatWasRefused { startAfresh() }
        return endTurn(.refused)
      case .calls where !reply.calls.isEmpty:
        format.add(reply: reply.content)
        guard rounds < limit else {
          guard let answers = await unrun(reply.calls, APINotes.notRunLimit, sequence: sequence) else { return }
          owed = answers
          return endTurn(.failed(APINotes.tooManySteps))
        }
        let answers = await runBatch(reply.calls, invalid: reply.invalid, sequence: sequence)
        guard isCurrent(sequence), let answers else { return }
        // What the user said meanwhile goes after the results, so the model reads it before its next step.
        format.add(answers: answers, inputs: takeSteers())
      case .paused:
        format.add(reply: reply.content)
        guard rounds < limit else { return endTurn(.failed(APINotes.tooManySteps)) }
      case .finished, .calls, .cutShort:
        // Finished, or cut off. A tool call cut short is answered next turn.
        format.add(reply: reply.content)
        guard let cut = await unrun(reply.calls, APINotes.notRunCut, sequence: sequence) else { return }
        // The user spoke as the model finished: their words are its next message, in the same turn, even at the step
        // limit, so they are never dropped unread. Only the user's speech adds a round this way, so it can't run on.
        guard !steers.isEmpty else {
          owed = cut
          return endTurn(reply.stop == .cutShort && cut.isEmpty ? .failed(APINotes.cutShort) : .completed)
        }
        format.add(answers: cut, inputs: takeSteers())
      }
    }
  }

  /// The queued steers, oldest first; the queue is left empty.
  private func takeSteers() -> [TurnInput] {
    defer { steers = [] }
    return steers
  }

  /// Lets the conversation go. The next turn brings the recap.
  private func startAfresh() {
    log.info("the next turn starts afresh")
    format.forget()
    owed = []
    lostConversation = true
    // Now, not at the next send: that turn's note is made before it.
    host.conversationLost()
  }

  private enum Outcome {
    case reply(APIReply)
    case refused
    case failed(String)
  }

  /// One model request, retried while nothing has been said (research §8).
  private func respond(sequence: Int) async -> Outcome {
    var retries = 0
    // A step down holds only if a request at the lower step succeeds here: a failure that wasn't about the request's
    // parts must not leave the brain on a lesser request.
    let startFit = format.fit
    defer { if !answered, format.fit != startFit { format.fit = startFit } }
    while true {
      // Read for each request, off this actor: a Keychain prompt would otherwise hold up Stop (research §9).
      let source = self.key
      guard let key = await Task.detached(operation: { source() }).value, !key.isEmpty else {
        log.error("no API key")
        return .failed(spoken.noKey)
      }
      guard isCurrent(sequence) else { return .failed(APINotes.interrupted) }
      letGoOfEarly()
      let sentFit = format.fit
      let body = format.body()
      var reader = format.reader(wordsNeedSpace: wordsNeedSpace)
      var retryAfter: Duration?
      var round = ModelRound()
      let verdict: APIVerdict<Format.Fit>
      do {
        let reply = try await transport.post(body, key: key)
        guard isCurrent(sequence) else { return .failed(APINotes.interrupted) }
        if (200..<300).contains(reply.status) {
          var parser = ServerSentEventParser()
          for try await line in reply.lines {
            guard let event = parser.add(line) else { continue }
            if round.began == nil { round.began = .now }
            try readEvent(event, into: &reader, sequence: sequence)
            if round.acted == nil, reader.acted { round.acted = .now }
          }
          if let event = parser.finish() { try readEvent(event, into: &reader, sequence: sequence) }
          guard isCurrent(sequence) else { return .failed(APINotes.interrupted) }
          if reader.finished {
            if !answered {
              answered = true
              format.remember(sentFit)
            }
            let (usage, reply) = (reader.usage, reader.reply())
            log.info(
              "response \(String(describing: reply.stop), privacy: .public): in \(usage.input) cached \(usage.cacheRead) written \(usage.cacheWrite) out \(usage.output)"
            )
            round.ended = .now
            round.input = usage.input + usage.cacheRead + usage.cacheWrite
            (round.cached, round.output, round.calls) = (usage.cacheRead, usage.output, reply.calls.count)
            emit(.round(round))
            return .reply(reply)
          }
          log.error("the stream ended early")
          verdict = .retry(spoken.lost)
        } else {
          let error = await Self.body(reply.lines).flatMap(format.error(in:))
          log.error("HTTP \(reply.status) \(error?.nameForLog ?? "unknown", privacy: .public)")
          retryAfter = reply.retryAfter
          let given = format.verdict(status: reply.status, error, fit: sentFit, answered: answered)
          // The API can say that trying again won't help.
          if case .retry(let words) = given, reply.shouldRetry == false {
            verdict = .fail(words)
          } else {
            verdict = given
          }
        }
      } catch let error as APIErrorType {
        log.error("stream error \(error.nameForLog, privacy: .public)")
        verdict = format.verdict(inReply: error)
      } catch {
        if !isCurrent(sequence) { return .failed(APINotes.interrupted) }
        log.error("network: \(String(describing: type(of: error)), privacy: .public)")
        verdict = .retry(spoken.lost)
      }
      guard isCurrent(sequence) else { return .failed(APINotes.interrupted) }
      // Some of it was done already: asking again would do it twice.
      let acted = !early.isEmpty
      if case .refused = verdict { noteEarly(withInputs: false) } else { noteEarly() }
      letGoOfEarly()
      let failure: String
      switch verdict {
      case .stepDown where acted: return .failed(spoken.lost)
      case .stepDown(let next):
        // The model may not take one of the request's parts (plan 42): ask again at once with less, from the step
        // this request went at.
        log.info("stepping down to \(String(describing: next), privacy: .public)")
        if format.fit == sentFit { format.fit = next }
        continue
      case .fail(let words): return .failed(words)
      case .refused: return .refused
      case .startAfresh(let words):
        startAfresh()
        return .failed(words)
      case .retry(let words): failure = words
      }
      // Never retried once words were said: the reply would start again.
      guard !reader.spoke, !acted, retries < limits.retryDelays.count else { return .failed(failure) }
      // A long wait would leave the user in silence: better to say so now.
      if let retryAfter, retryAfter > longestWait { return .failed(failure) }
      let wait = retryAfter ?? limits.retryDelays[retries]
      retries += 1
      emit(.retrying(attempt: retries))
      try? await Task.sleep(for: wait)
      guard isCurrent(sequence) else { return .failed(APINotes.interrupted) }
    }
  }

  private func readEvent(_ event: ServerSentEvent, into reader: inout Format.Reader, sequence: Int) throws {
    try Task.checkCancellation()
    for words in try reader.read(event) where isCurrent(sequence) {
      wordsNeedSpace = !(words.last?.isWhitespace ?? true)
      emit(.words(words))
    }
    startEarly(reader, sequence: sequence)
  }

  /// The longest `retry-after` Sosia waits for in a turn.
  private var longestWait: Duration { .seconds(20) }

  /// A failed reply's body.
  private static func body(_ lines: AsyncThrowingStream<String, any Error>) async -> JSONValue? {
    var text = ""
    do {
      for try await line in lines {
        text += line
        if text.utf8.count > 65_536 { break }
      }
    } catch {
      return nil
    }
    return JSONValue.parse(text)
  }

  // MARK: - Tools

  /// Runs a response's tool calls in order (research §4.2). Returns their results, or nil if the turn was stopped
  /// meanwhile (the interrupt has answered them).
  private func runBatch(_ uses: [ToolUse], invalid: Set<String>, sequence: Int) async -> [JSONValue]? {
    batch = Batch(uses: uses, results: Array(repeating: nil, count: uses.count))
    // Another model may have taken over part-way through the reply: what the first one began ends before anything runs.
    for stray in early where !uses.contains(where: { $0.id == stray.use.id }) { _ = await stray.task.value }
    guard isCurrent(sequence) else { return nil }
    var failed = false
    var acted = false
    let ahead = ReplyAhead(calls: uses.map { ($0.id, $0.name) })
    for (index, use) in uses.enumerated() {
      let result: JSONValue
      if failed {
        result = format.skipped(use)
      } else if invalid.contains(use.id) {
        result = format.answer(use, .error(APINotes.invalidInput))
        failed = true
      } else if !use.isComputer, !format.toolNames.contains(use.name) {
        result = format.answer(use, .error("There is no tool called \(use.name)."))
        failed = true
      } else {
        batch?.running = use.id
        let outcome: ToolResult
        if let begun = early.first(where: { $0.use.id == use.id }) {
          outcome = await begun.task.value
          guard isCurrent(sequence) else { return nil }
        } else {
          let call = use.call
          emit(.toolStarted(call, summary: host.summary(for: call)))
          outcome = await ReplyAhead.$place.withValue(ahead.place(use.id)) { await runTool(call) }
          guard isCurrent(sequence) else { return nil }
          emit(.toolFinished(id: use.id, ok: !outcome.endsBatch))
        }
        batch?.running = nil
        if outcome.endsBatch { failed = true }
        // A wait that ran, not one refused, earns the turn its longer limit.
        if limits.waitTools.contains(use.name), !outcome.endsBatch { waited = true }
        if use.isComputer, !["screenshot", "zoom"].contains(use.name) { acted = true }
        result = format.answer(use, outcome)
      }
      batch?.results[index] = result
    }
    guard var results = batch?.results.compactMap({ $0 }), results.count == uses.count else { return nil }
    // The model sees where its actions left the screen without asking again (research §4.2), unless the last
    // result already holds a picture: a look, or an acting tool whose snapshot was thin.
    if acted, let last = uses.last, let answer = results.last, format.answer(answer, showing: .text("")) != nil {
      let shot = await runTool(
        ToolCall(id: "\(last.id)-after", name: "screenshot", arguments: [:], toolset: ToolCall.computerToolset))
      guard isCurrent(sequence) else { return nil }
      if !shot.isError, let shown = format.answer(answer, showing: shot) { results[results.count - 1] = shown }
    }
    batch = nil
    letGoOfEarly()
    return results
  }

  // MARK: - Calls run while the reply arrives (plan 98)

  /// Starts the calls that are now whole, while every one from the reply's first may start early.
  private func startEarly(_ reader: Format.Reader, sequence: Int) {
    guard !earlyClosed, reader.wholeCalls > early.count, isCurrent(sequence) else { return }
    let reply = reader.reply()
    let whole = reply.calls.prefix(reader.wholeCalls)
    guard whole.count >= early.count, zip(whole, early).allSatisfy({ $0.id == $1.use.id }) else {
      return earlyClosed = true
    }
    for use in whole.dropFirst(early.count) {
      guard limits.earlyTools.contains(use.name), !use.isComputer, format.toolNames.contains(use.name),
        !reply.invalid.contains(use.id), !early.contains(where: { $0.use.id == use.id })
      else { return earlyClosed = true }
      let previous = early.last?.task
      early.append(Early(use: use, task: Task { await self.runEarly(use, after: previous, sequence: sequence) }))
    }
  }

  private func runEarly(_ use: ToolUse, after previous: Task<ToolResult, Never>?, sequence: Int) async -> ToolResult {
    if let previous, await previous.value.endsBatch { return .skipped }
    guard isCurrent(sequence) else { return .skipped }
    emit(.toolStarted(use.call, summary: host.summary(for: use.call)))
    earlyRunning = use.id
    let outcome = await runTool(use.call)
    // Let go of meanwhile: its end is said already.
    guard isCurrent(sequence), earlyRunning == use.id else { return outcome }
    earlyRunning = nil
    if let place = early.firstIndex(where: { $0.use.id == use.id }) { early[place].result = outcome }
    emit(.toolFinished(id: use.id, ok: !outcome.endsBatch))
    return outcome
  }

  private func result(ofEarly id: String) -> ToolResult? { early.first { $0.use.id == id }?.result }

  /// The answers to calls that won't run now: those that did already say what came of them. Nil if the turn was stopped
  /// meanwhile (the interrupt has answered them).
  private func unrun(_ uses: [ToolUse], _ words: String, sequence: Int) async -> [JSONValue]? {
    guard !uses.isEmpty else { return [] }
    batch = Batch(uses: uses, results: uses.map { format.notRun($0, words) })
    for (index, use) in uses.enumerated() {
      guard let begun = early.first(where: { $0.use.id == use.id }) else { continue }
      batch?.results[index] = nil
      let outcome = await begun.task.value
      guard isCurrent(sequence) else { return nil }
      batch?.results[index] = format.answer(use, outcome)
    }
    defer { batch = nil }
    return batch?.results.compactMap { $0 }
  }

  /// The reply is lost, and these calls of it ran: kept for the next turn. A maker that declined them isn't sent them
  /// again.
  private func noteEarly(withInputs: Bool = true) {
    let ran = early.filter { $0.result != nil || $0.use.id == earlyRunning }
    guard !ran.isEmpty else { return }
    let lines = ran.map { call in
      let end = call.result.map { $0.endsBatch ? "failed" : "done" } ?? "stopped part-way, so look"
      return "- \(call.use.name)" + (withInputs ? " \(call.use.input.line.prefix(4_000))" : "") + ": \(end)"
    }
    ranBefore = ([APINotes.ranBefore] + lines).joined(separator: "\n")
  }

  private func letGoOfEarly() {
    for call in early { call.task.cancel() }
    if let running = earlyRunning { emit(.toolFinished(id: running, ok: false)) }
    early = []
    earlyRunning = nil
    earlyClosed = false
  }

  /// Runs one call off this actor, so a slow tool doesn't hold the brain, and cancels it with the turn.
  private func runTool(_ call: ToolCall) async -> ToolResult {
    let host = self.host
    let task = Task.detached { await host.call(call) }
    return await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      task.cancel()
    }
  }
}
