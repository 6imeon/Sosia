import Foundation
import Synchronization
import os

/// Path B: the Claude Messages API, with Claude's computer toolset beside Sosia's own tools (SPEC §7.1, §7.4;
/// docs/research/claude-api-brain.md). Sosia keeps the conversation. Every tool call, computer actions included,
/// goes to the `ToolHost`, so the gate, rules, confirm row, Stop and action log apply to all of them.
public actor ClaudeAPIBrain: Brain {
  public struct Configuration: Sendable {
    public var model: String
    /// Nil for a model with no effort setting (research model-list.md §2).
    public var effort: String?
    public var fast: Bool
    public var maxTokens: Int
    /// Model requests in one turn, tool rounds included, before Sosia stops and asks.
    public var maxRounds: Int
    /// The limit once a turn has waited for the user (plan 26): a taught task takes a wait, a look and a move a step.
    public var waitingRounds: Int
    /// Tools that wait for the user.
    public var waitTools: Set<String>
    /// The waits before each retry, when the API doesn't say how long. Their count is the number of retries.
    public var retryDelays: [Duration]
    /// Sosia's own tools kept even though the computer toolset stands in for them: a background task's `type`
    /// carries the owner's words, which the toolset's `type` can't (plan 30).
    public var keptTools: Set<String> = []
    /// Claude's computer toolset. Off for a research session, which has no screen (plan 32).
    public var computerUse = true
    /// The API's web search and web fetch server tools, for a research session (plan 32).
    public var webTools = false

    public init(
      model: String = ClaudeCli.standardModel, effort: String? = "low", fast: Bool = false, maxTokens: Int = 16_000,
      maxRounds: Int = 25, waitingRounds: Int = 60, waitTools: Set<String> = ["wait_for_user"],
      retryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]
    ) {
      self.waitingRounds = waitingRounds
      self.waitTools = waitTools
      self.model = model
      self.effort = effort
      self.fast = fast
      self.maxTokens = maxTokens
      self.maxRounds = maxRounds
      self.retryDelays = retryDelays
    }
  }

  /// Reads the API key from the Keychain, for one request. Nil when none is saved. Called off the actor.
  public typealias KeySource = @Sendable () -> String?

  static let log = Logger(subsystem: "app.sosia", category: "brain-api")

  public nonisolated var maker: String { ClaudeCli.maker }

  private let configuration: Configuration
  private let host: any ToolHost
  private let system: String
  private let key: KeySource
  private let transport: any MessagesTransport
  /// What the requests carry for the current fit: built once for each, so they are the same bytes on every request
  /// and stay cached (research §6).
  private struct Parts {
    var tools: [JSONValue]
    /// Sosia's own tools among them.
    var toolNames: Set<String>
    var system: String
  }

  private var parts: Parts
  private var toolNames: Set<String> { parts.toolNames }
  /// How much of the request this model takes (plan 42), stepped down only before its first answer.
  private var fit: RequestFit
  /// The model has answered this brain once: a refusal from now on is not about the request's parts.
  private var answered = false

  // Sends, numbered in `send` itself, as on Path A: only the newest runs.
  private struct Sends {
    var issued = 0
    var abandoned: Set<Int> = []
  }

  private let sends = Mutex(Sends())
  private var stoppedThrough = 0
  private var closed = false

  private var history = History()
  /// Tool results the last turn still owes, sent first in the next user message (research §5).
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

  /// The tool calls of the response being answered, and the results so far, so an interrupt can answer the rest.
  private struct Batch {
    let uses: [ToolUse]
    var results: [JSONValue?]
    /// The call running now.
    var running: String?
  }

  private var batch: Batch?

  public init(
    configuration: Configuration = Configuration(), host: any ToolHost, systemPrompt: String, key: @escaping KeySource,
    transport: any MessagesTransport = URLSessionMessagesTransport()
  ) {
    self.configuration = configuration
    self.host = host
    self.system = systemPrompt
    self.key = key
    self.transport = transport
    fit = RequestFit.start(for: configuration.model)
    parts = Self.parts(configuration: configuration, host: host, system: systemPrompt, fit: fit)
  }

  /// The tools entry, the names of Sosia's own tools in it, and the system prompt. A plain request has no computer
  /// toolset, so Sosia's own tools stand in, and the prompt says so.
  private static func parts(
    configuration: Configuration, host: any ToolHost, system: String, fit: RequestFit
  ) -> Parts {
    let computerUse = configuration.computerUse && !fit.isPlain
    let tools = MessagesRequest.tools(
      host.tools, keeping: configuration.keptTools, computerUse: computerUse, webTools: configuration.webTools)
    let names = Set(host.tools.map(\.name)).subtracting(
      MessagesRequest.replaced(keeping: configuration.keptTools, computerUse: computerUse))
    let withoutToolset = configuration.computerUse && fit.isPlain
    return Parts(tools: tools, toolNames: names, system: withoutToolset ? system + plainNote : system)
  }

  /// Added to the prompt of a plain request, which has no computer toolset (plan 42).
  static let plainNote = """


    With this model Claude's computer tools are not available. Disregard what is said above about them: use \
    Sosia's own screenshot, click, type, key and scroll tools, each with its because field.
    """

  /// Path A's prompt with Path B's addition. `prompt` is the bundled prompt's name: the conductor's `system`, a
  /// background task's `task` (plan 30), which has its own addition: its words aren't spoken, and it types with
  /// Sosia's `type`; or a research session's `research` (plan 32), whose addition names the server's web tools.
  public static func bundledSystemPrompt(named prompt: String = "system") throws -> String {
    let addition =
      switch prompt {
      case "task": "task-api"
      case "research": "research-api"
      default: "system-api"
      }
    guard let url = Bundle.module.url(forResource: addition, withExtension: "md") else {
      throw BrainFailure("The brain's system prompt is missing from the app.")
    }
    return try BrainFolder.bundledPrompt(named: prompt) + "\n" + String(contentsOf: url, encoding: .utf8)
  }

  // MARK: - Brain

  /// Nothing to start: each turn is one HTTPS request.
  public func prepare() async throws {
    guard !closed else { throw BrainFailure(APIWords.closed) }
  }

  public nonisolated func send(_ input: TurnInput) -> AsyncStream<BrainEvent> {
    let (stream, continuation) = AsyncStream<BrainEvent>.makeStream()
    let sequence = sends.withLock { sends in
      sends.issued += 1
      return sends.issued
    }
    // Holds the brain until `.done`, as on Path A; the stream drops this closure when it ends.
    continuation.onTermination = { reason in
      guard case .cancelled = reason else { return }
      self.sends.withLock { _ = $0.abandoned.insert(sequence) }
      Task { await self.stopIfRunning(sequence) }
    }
    Task { await self.begin(input, sequence: sequence, continuation: continuation) }
    return stream
  }

  /// Queued for the next request: after the tool results if the model is acting, or as the next user message if it
  /// has just finished (research §2.3).
  public func steer(_ input: TurnInput) async -> Bool {
    guard !closed, turn != nil else { return false }
    steers.append(input)
    Self.log.info("steer")
    return true
  }

  public func interrupt() async {
    stoppedThrough = sends.withLock { $0.issued }
    stopCurrentTurn()
  }

  public func shutdown() async {
    closed = true
    stoppedThrough = sends.withLock { $0.issued }
    stopCurrentTurn()
  }

  // MARK: - Turns

  private func wanted(_ sequence: Int) -> Bool {
    guard !closed, sequence > stoppedThrough else { return false }
    return sends.withLock { $0.issued == sequence && !$0.abandoned.contains(sequence) }
  }

  private func begin(_ input: TurnInput, sequence: Int, continuation: AsyncStream<BrainEvent>.Continuation) {
    guard wanted(sequence) else {
      continuation.yield(.done(.interrupted))
      continuation.finish()
      sends.withLock { _ = $0.abandoned.remove(sequence) }
      return
    }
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
    Self.log.info("interrupt")
    current.task?.cancel()
    if let batch {
      for (index, use) in batch.uses.enumerated() {
        // The running call may already have acted, so the model is told to look before doing it again.
        let words = use.id == batch.running ? APIWords.interruptedWhileRunning : APIWords.interrupted
        owed.append(batch.results[index] ?? use.notRun(words))
      }
      if let running = batch.running { current.continuation.yield(.toolFinished(id: running, ok: false)) }
      self.batch = nil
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
    turn = nil
    batch = nil
    // Steers still queued here go with the turn: it ended on Stop, a refusal, a failure or the step limit, and the
    // user hears which.
    steers = []
    current.continuation.yield(.done(end))
    current.continuation.finish()
    sends.withLock { _ = $0.abandoned.remove(current.sequence) }
  }

  // MARK: - One turn

  private func run(_ input: TurnInput, sequence: Int) async {
    // Stopped before it began: the stop has ended it, and its words mustn't reach the history.
    guard isCurrent(sequence) else { return }
    guard ClaudeCli.isFullModelID(configuration.model) else {
      Self.log.error("the model setting is not a full model id")
      return endTurn(.failed(PlanWords.notAModelID))
    }
    history.appendUser(History.userTurn(input, owed: owed))
    owed = []
    wordsNeedSpace = false
    var rounds = 0
    waited = false
    var limit: Int { waited ? max(configuration.maxRounds, configuration.waitingRounds) : configuration.maxRounds }
    while isCurrent(sequence) {
      rounds += 1
      let outcome = await respond(sequence: sequence)
      guard isCurrent(sequence) else { return }
      let response: ResponseReader.Response
      switch outcome {
      case .failed(let words): return endTurn(.failed(words))
      case .response(let finished): response = finished
      }
      switch response.stopReason {
      case "refusal":
        // The partial isn't kept: the turn's user message stays last, and the next turn joins it (research §5).
        Self.log.info("refused")
        return endTurn(.refused)
      case "tool_use":
        history.appendAssistant(response.content)
        let uses = ToolUse.all(in: History.echoed(response.content))
        // Nothing to run: asking again would end the request on an assistant message, which the API refuses.
        guard !uses.isEmpty else {
          guard !steers.isEmpty else { return endTurn(.completed) }
          history.appendUser(takeSteers())
          continue
        }
        guard rounds < limit else {
          owed = uses.map { $0.notRun(APIWords.notRunLimit) }
          return endTurn(.failed(APIWords.tooManySteps))
        }
        let results = await runBatch(uses, invalid: response.invalidInputs, sequence: sequence)
        guard isCurrent(sequence), let results else { return }
        // What the user said meanwhile goes after the results, so the model reads it before its next step.
        history.appendUser(results + takeSteers())
      case "pause_turn":
        history.appendAssistant(response.content)
        guard rounds < limit else { return endTurn(.failed(APIWords.tooManySteps)) }
      default:
        // `end_turn`, `max_tokens`, `stop_sequence` and anything new. A tool call cut short is answered next turn.
        history.appendAssistant(response.content)
        let cut = ToolUse.all(in: History.echoed(response.content)).map { $0.notRun(APIWords.notRunCut) }
        // The user spoke as the model finished: their words are its next message, in the same turn, even at the step
        // limit, so they are never dropped unread. Only the user's speech adds a round this way, so it can't run on.
        guard !steers.isEmpty else {
          owed = cut
          return endTurn(.completed)
        }
        history.appendUser(cut + takeSteers())
      }
    }
  }

  /// The queued steers as user content, oldest first; the queue is left empty.
  private func takeSteers() -> [JSONValue] {
    defer { steers = [] }
    return steers.flatMap { History.userTurn($0, owed: []) }
  }

  private enum Outcome {
    case response(ResponseReader.Response)
    case failed(String)
  }

  /// One model request, retried while nothing has been said (research §8).
  private func respond(sequence: Int) async -> Outcome {
    var retries = 0
    // A step down holds only if a request at the lower step succeeds here: a failure that wasn't about the request's
    // parts must not leave the brain on a lesser request.
    let startFit = fit
    defer { if !answered, fit != startFit { setFit(startFit) } }
    while true {
      // Read for each request, off this actor: a Keychain prompt would otherwise hold up Stop (research §9).
      let source = self.key
      guard let key = await Task.detached(operation: { source() }).value, !key.isEmpty else {
        Self.log.error("no API key")
        return .failed(APIWords.noKey)
      }
      guard isCurrent(sequence) else { return .failed(APIWords.interrupted) }
      let sentFit = fit
      let body = Data(
        MessagesRequest.body(
          settings: .init(
            model: configuration.model, effort: configuration.effort, fast: configuration.fast && sentFit.sendsSpeed,
            maxTokens: configuration.maxTokens, plain: sentFit.isPlain),
          system: parts.system, tools: parts.tools, messages: history.messages
        ).line.utf8)
      var reader = ResponseReader(wordsNeedSpace: wordsNeedSpace)
      var retryAfter: Duration?
      var failure: String
      do {
        let reply = try await transport.post(body, key: key)
        guard isCurrent(sequence) else { return .failed(APIWords.interrupted) }
        if (200..<300).contains(reply.status) {
          var parser = ServerSentEventParser()
          for try await line in reply.lines {
            guard let event = parser.add(line) else { continue }
            try readEvent(event, into: &reader, sequence: sequence)
          }
          if let event = parser.finish() { try readEvent(event, into: &reader, sequence: sequence) }
          guard isCurrent(sequence) else { return .failed(APIWords.interrupted) }
          if reader.finished {
            if !answered {
              answered = true
              RequestFit.record(sentFit, for: configuration.model)
            }
            let usage = reader.usage
            Self.log.info(
              "response \(reader.stopReason ?? "none", privacy: .public): in \(usage.input) cached \(usage.cacheRead) written \(usage.cacheWrite) out \(usage.output)"
            )
            return .response(reader.response())
          }
          Self.log.error("the stream ended early")
          failure = APIWords.lost
        } else {
          let type = await Self.errorType(reply.lines)
          Self.log.error("HTTP \(reply.status) \(type ?? "unknown", privacy: .public)")
          // The model may not take one of the request's parts (plan 42): ask again at once with less.
          // Only for the turn that is still current, and from the step this request went at.
          if reply.status == 400, type == "invalid_request_error", !answered, isCurrent(sequence),
            let next = sentFit.next(fast: configuration.fast)
          {
            Self.log.info("stepping down to \(String(describing: next), privacy: .public)")
            if fit == sentFit { setFit(next) }
            continue
          }
          guard Self.retryable(status: reply.status) else { return .failed(APIWords.failure(status: reply.status)) }
          retryAfter = reply.retryAfter
          failure = APIWords.failure(status: reply.status)
        }
      } catch let error as APIErrorType {
        Self.log.error("stream error \(error.type, privacy: .public)")
        guard error.type == "overloaded_error" || error.type == "api_error" else {
          return .failed(APIWords.failure(type: error.type))
        }
        failure = APIWords.busy
      } catch {
        if !isCurrent(sequence) { return .failed(APIWords.interrupted) }
        Self.log.error("network: \(String(describing: type(of: error)), privacy: .public)")
        failure = APIWords.lost
      }
      guard isCurrent(sequence) else { return .failed(APIWords.interrupted) }
      // Never retried once words were said: the reply would start again.
      guard !reader.spoke, retries < configuration.retryDelays.count else { return .failed(failure) }
      // A long wait would leave the user in silence: better to say so now.
      if let retryAfter, retryAfter > Self.longestWait { return .failed(failure) }
      let wait = retryAfter ?? configuration.retryDelays[retries]
      retries += 1
      emit(.retrying(attempt: retries))
      try? await Task.sleep(for: wait)
      guard isCurrent(sequence) else { return .failed(APIWords.interrupted) }
    }
  }

  private func setFit(_ new: RequestFit) {
    fit = new
    parts = Self.parts(configuration: configuration, host: host, system: system, fit: new)
  }

  private func readEvent(_ event: ServerSentEvent, into reader: inout ResponseReader, sequence: Int) throws {
    try Task.checkCancellation()
    for words in try reader.read(event) where isCurrent(sequence) {
      wordsNeedSpace = !(words.last?.isWhitespace ?? true)
      emit(.words(words))
    }
  }

  /// The longest `retry-after` Sosia waits for in a turn.
  static let longestWait = Duration.seconds(20)

  static func retryable(status: Int) -> Bool {
    [408, 429, 500, 502, 503, 504, 529].contains(status)
  }

  /// The `error.type` of an error body. The message is never read: it can quote the request.
  static func errorType(_ lines: AsyncThrowingStream<String, any Error>) async -> String? {
    var text = ""
    do {
      for try await line in lines {
        text += line
        if text.utf8.count > 65_536 { break }
      }
    } catch {
      return nil
    }
    return JSONValue.parse(text)?["error"]?["type"]?.string
  }

  // MARK: - Tools

  /// Runs a response's tool calls in order (research §4.2). Returns their results, or nil if the turn was stopped
  /// meanwhile (the interrupt has answered them).
  /// The turn has waited for the user (plan 26), so it may take `waitingRounds`.
  private var waited = false

  private func runBatch(_ uses: [ToolUse], invalid: Set<String>, sequence: Int) async -> [JSONValue]? {
    batch = Batch(uses: uses, results: Array(repeating: nil, count: uses.count))
    var failed = false
    var acted = false
    for (index, use) in uses.enumerated() {
      let result: JSONValue
      if failed {
        result =
          use.isComputer
          ? History.notExecuted(id: use.id, toolset: use.toolset)
          : use.result(.skipped, endsBatch: true)
      } else if invalid.contains(use.id) {
        result = use.result(.error(APIWords.invalidInput), endsBatch: true)
        failed = true
      } else if !use.isComputer, !toolNames.contains(use.name) {
        result = use.result(.error("There is no tool called \(use.name)."), endsBatch: true)
        failed = true
      } else {
        let call = use.call
        emit(.toolStarted(call, summary: host.summary(for: call)))
        batch?.running = use.id
        let outcome = await runTool(call)
        guard isCurrent(sequence) else { return nil }
        batch?.running = nil
        emit(.toolFinished(id: use.id, ok: !outcome.endsBatch))
        if outcome.endsBatch { failed = true }
        // A wait that ran, not one refused, earns the turn its longer limit.
        if configuration.waitTools.contains(use.name), !outcome.endsBatch { waited = true }
        if use.isComputer, !Self.looks.contains(use.name) { acted = true }
        result = use.result(outcome, endsBatch: outcome.endsBatch)
      }
      batch?.results[index] = result
    }
    guard var results = batch?.results.compactMap({ $0 }), results.count == uses.count else { return nil }
    // The model sees where its actions left the screen without asking again (research §4.2), unless the last
    // result already holds a picture: a look, or an acting tool whose snapshot was thin.
    let lastHasImage = results.last?["content"]?.array?.contains { $0["type"] == "image" } ?? false
    if acted, !lastHasImage, let last = uses.last {
      let shot = await runTool(
        ToolCall(id: "\(last.id)-after", name: "screenshot", arguments: [:], toolset: MessagesRequest.computerToolset))
      guard isCurrent(sequence) else { return nil }
      let images = shot.content.filter { if case .image = $0 { true } else { false } }
      if !shot.isError, !images.isEmpty, case .object(var block) = results[results.count - 1],
        let content = block["content"]?.array
      {
        block["content"] = .array(content + images.map(History.contentBlock))
        results[results.count - 1] = .object(block)
      }
    }
    batch = nil
    return results
  }

  /// Computer members that only look, so need no picture after them.
  static let looks: Set<String> = ["screenshot", "zoom"]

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

/// A `tool_use` block from a response.
struct ToolUse: Sendable, Equatable {
  var id: String
  var name: String
  var input: JSONValue
  var toolset: String?

  var isComputer: Bool { toolset == MessagesRequest.computerToolset }
  var call: ToolCall { ToolCall(id: id, name: name, arguments: input, toolset: toolset) }

  static func all(in content: [JSONValue]) -> [ToolUse] {
    content.compactMap { block in
      guard block["type"]?.string == "tool_use", let id = block["id"]?.string, let name = block["name"]?.string
      else { return nil }
      return ToolUse(id: id, name: name, input: block["input"] ?? [:], toolset: block["toolset_name"]?.string)
    }
  }

  /// The block answering this call. A computer action that didn't go through is marked as an error, so the model
  /// knows the batch stopped there (research §4.2).
  func result(_ result: ToolResult, endsBatch: Bool) -> JSONValue {
    History.toolResult(
      id: id, toolset: toolset, content: result.content, isError: result.isError || (isComputer && endsBatch))
  }

  func notRun(_ words: String) -> JSONValue {
    History.toolResult(id: id, toolset: toolset, content: [.text(words)], isError: true)
  }
}

/// Path B's failures, in plain words ready to speak.
public enum APIWords {
  public static let noKey =
    "There's no Claude API key yet. Add one in Sosia's settings, or switch back to Claude Code."
  public static let keyRefused = "The Claude API key was refused. Check it in Sosia's settings."
  public static let busy = "Claude is busy right now. Please try again in a moment."
  public static let lost = "I lost the connection to Claude. Please say that again."
  public static let closed = "Claude has been shut down."
  public static let tooManySteps =
    "That took more steps than I take in one go. Say carry on if you want me to keep going."
  static let interrupted = "interrupted_by_user: the user stopped this; it wasn't done"
  static let interruptedWhileRunning =
    "interrupted_by_user: the user stopped this while it ran; it may have happened, so look before doing it again"
  static let notRunLimit = "Not run: Sosia's limit of steps in one turn was reached."
  static let notRunCut = "Not run: the response was cut off before this call could run."
  static let invalidInput = "The input wasn't valid JSON, so this wasn't run. Send the call again."

  static func failure(status: Int) -> String {
    switch status {
    case 401, 403: keyRefused
    case 429: "The Claude API's rate limit was reached. Please try again in a minute."
    case 400, 413: "Claude couldn't take that request. Please try again, or start over by saying goodbye."
    case 402: "The Claude API account has a billing problem."
    default: busy
    }
  }

  static func failure(type: String) -> String {
    switch type {
    case "authentication_error", "permission_error": keyRefused
    case "rate_limit_error": failure(status: 429)
    case "billing_error": failure(status: 402)
    default: failure(status: 400)
    }
  }
}
