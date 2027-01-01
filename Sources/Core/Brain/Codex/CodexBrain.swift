import Foundation
import os

/// ChatGPT on the owner's plan: one unmodified `codex app-server` process with one conversation (plan 48). Sosia's
/// tools reach the model as `dynamicTools`. It has no others, except web search in a session for research or flight prices.
actor CodexBrain: Brain {
  struct Configuration: Sendable {
    var model: String
    /// Nil for a model with no effort setting.
    var effort: Effort?
    var fence: CodexCli.Fence = .isolated
    var prompt: String
    /// Replies of the model in one turn at most: 60, as Claude's turns have.
    var maxReplies = 60
    var interruptGrace: Duration = .seconds(1)
    /// How long the program may take over one answer.
    var patience: Duration = .seconds(20)
    var onModels: @Sendable ([ModelInfo]) -> Void = { _ in }
    var onUsage: @Sendable (PlanUsage) -> Void = { _ in }
  }

  /// Starts the program with the arguments of its fence.
  typealias Launch = @Sendable () async throws -> any LineTransport

  static let log = Logger(subsystem: "app.sosia", category: "brain")

  nonisolated var maker: String { CodexCli.maker }

  private let configuration: Configuration
  private let host: any ToolHost
  private let launch: Launch
  private let sends = SendOrder()

  // The process.
  private struct Session {
    let server: AppServer
    let thread: String
    /// Turns it has had. A new process after one that had some has lost the conversation.
    var turns = 0
  }

  private var session: Session?
  /// Raised whenever the process is replaced, so what an old one still says is ignored.
  private var generation = 0
  private var lostConversation = false
  private var starting: Task<Void, any Error>?
  /// The program being opened, so that a shutdown reaches it.
  private var opening: AppServer?

  // The turn.
  private struct Turn {
    let sequence: Int
    let continuation: AsyncStream<BrainEvent>.Continuation
    /// Codex's id for it, once it has begun.
    var id: String?
    var interrupting = false
    var errorCode: String?
    var retries = 0
    var replies = 0
    /// It took more replies than it may.
    var tooLong = false
    /// The message its words are from, since the last tool.
    var message: String?
  }

  private struct Step {
    /// The id of Codex's request, which the answer carries.
    let requestID: JSONValue
    let call: ToolCall
    let task: Task<Void, Never>
  }

  private var turn: Turn?
  private var turnEndWaiters: [CheckedContinuation<Void, Never>] = []
  /// Tool calls being answered, by the call's id.
  private var steps: [String: Step] = [:]
  /// Calls run one at a time, in the order they came (docs/research/feel.md §3): the last one's task.
  private var lane: Task<Void, Never>?
  /// A step didn't go through: the rest of the model's reply is skipped, until its next reply.
  private var batchFailed = false
  /// The reply has ended with calls still running: the next begins when they are answered.
  private var replyOver = false
  private var lastUsage: PlanUsage?

  init(configuration: Configuration, host: any ToolHost, launch: @escaping Launch) {
    self.configuration = configuration
    self.host = host
    self.launch = launch
  }

  /// The real one: finds a program that is ready, and starts it behind the fence. Throws `BrainFailure` with words.
  static func live(configuration: Configuration, host: any ToolHost) async throws -> CodexBrain {
    let found = await CodexCli.find()
    guard let cli = found.cli else { throw BrainFailure(found.words) }
    let fence = configuration.fence
    return CodexBrain(configuration: configuration, host: host) {
      let features = try await CodexCli.features(of: cli)
      let servers = fence.mustBeIsolated ? [] : try await CodexCli.mcpServers(of: cli)
      guard let arguments = CodexCli.arguments(fence, features: features, mcpServers: servers) else {
        throw AppServer.Failure(message: "an MCP server's name can't be written safely")
      }
      return try CodexCli.start(cli)(arguments)
    }
  }

  // MARK: - Brain

  func prepare() async throws {
    guard !sends.isClosed else { throw BrainFailure(CodexWords.notStarting) }
    if session != nil { return }
    if let starting { return try await starting.value }
    let task = Task { try await self.start() }
    starting = task
    defer { starting = nil }
    try await task.value
  }

  nonisolated func send(_ input: TurnInput) -> AsyncStream<BrainEvent> {
    let (stream, continuation) = AsyncStream<BrainEvent>.makeStream()
    let sequence = sends.next()
    // Holds the brain strongly on purpose: whoever holds the stream keeps the brain alive until `.done`.
    continuation.onTermination = { reason in
      guard case .cancelled = reason else { return }
      self.sends.abandon(sequence)
      Task { await self.stopIfRunning(sequence) }
    }
    Task { await self.begin(input, sequence: sequence, continuation: continuation) }
    return stream
  }

  func steer(_ input: TurnInput) async -> Bool {
    guard !sends.isClosed, let session, let current = turn, let id = current.id, !current.interrupting else {
      return false
    }
    let answer = try? await session.server.request(
      "turn/steer",
      [
        "threadId": .string(session.thread), "expectedTurnId": .string(id), "input": Self.items(input),
      ], timeout: .seconds(3))
    // Refused when the turn has just ended: the caller sends the words as a turn.
    return answer != nil
  }

  func interrupt() async {
    sends.stopAll()
    await stopCurrentTurn()
  }

  func shutdown() async {
    sends.close()
    opening?.kill()
    endTurn(.interrupted)
    dropSession(reason: "shutdown")
  }

  // MARK: - Start

  private func start() async throws {
    guard CodexCli.isModelID(configuration.model) else {
      Self.log.error("the model setting is not a model id")
      throw BrainFailure(CodexWords.noSuchModel)
    }
    let server: AppServer
    do {
      server = AppServer(try await launch(), patience: configuration.patience)
    } catch {
      Self.log.error("codex didn't launch: \(String(describing: error), privacy: .private)")
      throw BrainFailure(CodexWords.notStarting)
    }
    let opened: CodexSession.Opened
    opening = server
    defer { opening = nil }
    do {
      guard !sends.isClosed else { throw AppServer.Failure.ended }
      opened = try await CodexSession.open(
        server, model: configuration.model, tools: host.tools, prompt: configuration.prompt,
        fence: configuration.fence)
    } catch {
      server.kill()
      Self.log.error("codex didn't open a conversation: \(String(describing: type(of: error)), privacy: .public)")
      throw BrainFailure((error as? CodexSession.NotReady)?.words ?? CodexWords.notStarting)
    }
    guard !sends.isClosed else {
      server.kill()
      throw BrainFailure(CodexWords.notStarting)
    }
    generation += 1
    let current = generation
    session = Session(server: server, thread: opened.thread)
    let incoming = server.incoming
    Task { [weak self] in
      for await message in incoming { await self?.receive(message, generation: current) }
      await self?.ended(generation: current)
    }
    // The first turn doesn't wait for these.
    let onModels = configuration.onModels
    Task { [weak self, weak server] in
      guard let server else { return }
      if let models = try? await CodexSession.models(server), !models.isEmpty { onModels(models) }
      let limits = try? await server.request("account/rateLimits/read", .null)
      if let usage = CodexSession.usage(limits?["rateLimits"]) { await self?.note(usage) }
    }
    Self.log.info("codex ready")
  }

  // MARK: - Turns

  private func begin(_ input: TurnInput, sequence: Int, continuation: AsyncStream<BrainEvent>.Continuation) async {
    // Every await below can let a Stop, a newer send or a crash in, so the checks run again after each one.
    var starts = 0
    while true {
      guard sends.isWanted(sequence) else { return sends.end(sequence, continuation, .interrupted) }
      if turn != nil {
        await stopCurrentTurn()
        continue
      }
      if session != nil { break }
      starts += 1
      do {
        guard starts <= 2 else { throw BrainFailure(CodexWords.crashed) }
        try await prepare()
      } catch {
        let words = (error as? BrainFailure)?.words ?? CodexWords.notStarting
        return sends.end(sequence, continuation, sends.isWanted(sequence) ? .failed(words) : .interrupted)
      }
    }
    guard let session else { return sends.end(sequence, continuation, .failed(CodexWords.crashed)) }
    turn = Turn(sequence: sequence, continuation: continuation)
    var input = input
    if session.turns == 0, lostConversation { input.addRecap() }
    self.session?.turns += 1
    var parameters: [String: JSONValue] = [
      "threadId": .string(session.thread), "input": Self.items(input), "model": .string(configuration.model),
    ]
    if let effort = configuration.effort { parameters["effort"] = .string(effort.rawValue) }
    // The turn's end is a notice of its own. This answer only says that it began.
    do {
      let answer = try await session.server.request("turn/start", .object(parameters))
      if let id = answer["turn"]?["id"]?.string { began(id, sequence: sequence) }
    } catch {
      guard let current = turn, current.sequence == sequence else { return }
      Self.log.error("a turn didn't start")
      let failure = error as? AppServer.Failure
      let answered = failure != .ended && failure != .late
      // A late answer may still start it, so the process goes too. One that said no is well, and is kept.
      if !answered { dropSession(reason: "a turn didn't start") }
      let words = answered ? CodexWords.failure(nil, usage: lastUsage) : CodexWords.crashed
      endTurn(current.interrupting ? .interrupted : .failed(words))
    }
  }

  /// Codex has begun the turn. One stopped before then is stopped now.
  private func began(_ id: String, sequence: Int) {
    guard let current = turn, current.sequence == sequence, current.id == nil else { return }
    turn?.id = id
    if current.interrupting { sendInterrupt() }
  }

  private func stopIfRunning(_ sequence: Int) async {
    if turn?.sequence == sequence { await stopCurrentTurn() }
  }

  /// Stops the running turn: its tool calls at once, then the model. Returns once the turn has ended.
  private func stopCurrentTurn() async {
    guard let current = turn else { return }
    if !current.interrupting {
      turn?.interrupting = true
      Self.log.info("interrupt")
      stopTools()
      sendInterrupt()
      let (sequence, grace) = (current.sequence, configuration.interruptGrace)
      Task { [weak self] in
        try? await Task.sleep(for: grace)
        await self?.interruptTimedOut(sequence: sequence)
      }
    }
    await withCheckedContinuation { turnEndWaiters.append($0) }
  }

  private func sendInterrupt() {
    guard let session, let id = turn?.id else { return }
    Task {
      _ = try? await session.server.request(
        "turn/interrupt", ["threadId": .string(session.thread), "turnId": .string(id)])
    }
  }

  private func interruptTimedOut(sequence: Int) {
    guard turn?.sequence == sequence else { return }
    Self.log.error("interrupt not answered in time; killing the process group")
    dropSession(reason: "interrupt timed out")
    endTurn(.interrupted)
  }

  /// Cancels every tool call in flight. Stop doesn't wait for the model (SPEC §11).
  private func stopTools() {
    let running = steps
    steps = [:]
    batchFailed = false
    replyOver = false
    // A cancelled call that is slow to stop doesn't hold up the next turn's first tool.
    lane = nil
    for (id, step) in running {
      step.task.cancel()
      session?.server.respond(step.requestID, Self.encoded(.error("Stopped by the user.")))
      emit(.toolFinished(id: id, ok: false))
    }
  }

  private func emit(_ event: BrainEvent) { turn?.continuation.yield(event) }

  private func endTurn(_ end: TurnEnd) {
    guard let current = turn else { return }
    stopTools()
    turn = nil
    sends.end(current.sequence, current.continuation, end)
    let waiters = turnEndWaiters
    turnEndWaiters = []
    for waiter in waiters { waiter.resume() }
  }

  // MARK: - Reading

  private func receive(_ message: AppServer.Incoming, generation: Int) {
    guard generation == self.generation else { return }
    switch message {
    case .request(let id, "item/tool/call", let params): call(params, request: id, generation: generation)
    case .request(let id, let method, _):
      // Approvals for Codex's own tools, questions of its own: only Sosia's gate approves anything.
      Self.log.error("codex asked for \(method, privacy: .public): declined")
      session?.server.refuse(id, "Not supported by Sosia.")
      if method.hasSuffix("Approval") { breach() }
    case .notice(let method, let params): notice(method, params)
    case .answer: break
    }
  }

  private func notice(_ method: String, _ params: JSONValue) {
    // The program has only this conversation, so an item that isn't allowed is a hole in the fence wherever it is.
    if method == "item/started", let kind = params["item"]?["type"]?.string, !allowed(kind) {
      Self.log.error("codex began a \(kind, privacy: .public) of its own")
      return breach()
    }
    // A notice about an earlier turn, or one of another conversation, isn't this turn's.
    if let session, let thread = params["threadId"]?.string, thread != session.thread { return }
    if let id = params["turnId"]?.string, let current = turn?.id, id != current { return }
    note(round: method, params)
    switch method {
    case "item/completed" where params["item"]?["type"]?.string == "contextCompaction":
      Self.log.info("the conversation was made shorter")
      host.conversationLost()
    case "turn/started":
      if let id = params["turn"]?["id"]?.string, let sequence = turn?.sequence { began(id, sequence: sequence) }
    case "item/agentMessage/delta":
      if let words = params["delta"]?.string { said(words, message: params["itemId"]?.string) }
    case "thread/tokenUsage/updated": replyEnded()
    case "account/rateLimits/updated":
      if let usage = CodexSession.usage(params["rateLimits"]) { note(usage) }
    case "error":
      if params["willRetry"]?.bool == true {
        turn?.retries += 1
        emit(.retrying(attempt: turn?.retries ?? 1))
      } else {
        turn?.errorCode = Self.code(params["error"])
      }
    case "turn/completed":
      if let ended = params["turn"] { finish(ended) }
    default: break
    }
  }

  /// Codex's notices as one reply of the model's, for the timing file (plan 65): it begins with its first item, and
  /// ends when the tokens are counted.
  private func note(round method: String, _ params: JSONValue) {
    switch method {
    case "item/started":
      let kind = params["item"]?["type"]?.string
      guard kind != "userMessage", kind != "functionCallOutput" else { return }
      if round == nil { round = ModelRound(began: .now) }
      guard kind == "agentMessage" || kind == "dynamicToolCall" else { return }
      if round?.acted == nil { round?.acted = .now }
      if kind == "dynamicToolCall" {
        round?.calls += 1
        round?.ended = .now
      }
    case "thread/tokenUsage/updated":
      guard var ended = round else { return }
      let used = params["tokenUsage"]?["last"]
      // The tokens come after the calls are answered: a reply with calls ended with its last one.
      if ended.calls == 0 { ended.ended = .now }
      ended.input = used?["inputTokens"]?.number.map { Int($0) }
      ended.cached = used?["cachedInputTokens"]?.number.map { Int($0) }
      ended.output = used?["outputTokens"]?.number.map { Int($0) }
      round = nil
      emit(.round(ended))
    case "turn/started", "turn/completed": round = nil
    default: break
    }
  }

  private var round: ModelRound?

  /// Two messages with no tool between them would run together when spoken: "Done.It's open".
  private func said(_ words: String, message: String?) {
    guard let current = turn, !current.interrupting else { return }
    if let last = current.message, let message, last != message { emit(.words(" ")) }
    turn?.message = message
    emit(.words(words))
  }

  /// The kinds of item a turn may hold. Anything else, such as a command, a file change or an MCP call, means the
  /// fence has a hole, perhaps after an update.
  private func allowed(_ kind: String) -> Bool {
    switch kind {
    case "userMessage", "agentMessage", "reasoning", "plan", "dynamicToolCall", "functionCallOutput",
      "contextCompaction":
      true
    case "webSearch": configuration.fence.hasWebSearch
    default: false
    }
  }

  /// Ends everything at once: a tool that isn't Sosia's has no gate in front of it.
  private func breach() {
    dropSession(reason: "a tool of its own")
    endTurn(.failed(CodexWords.ownTool))
  }

  /// The model finished one reply, its tool calls included. The next may go on after a step that failed.
  private func replyEnded() {
    // Codex says so after the calls are answered. If a version said it before, a late failure mustn't skip the next
    // reply's first call.
    if steps.isEmpty { batchFailed = false } else { replyOver = true }
    guard let current = turn else { return }
    turn?.replies += 1
    guard current.replies + 1 > configuration.maxReplies, !current.interrupting else { return }
    Self.log.error("a turn took too many replies")
    turn?.tooLong = true
    Task { await stopIfRunning(current.sequence) }
  }

  private func note(_ usage: PlanUsage) {
    lastUsage = usage
    configuration.onUsage(usage)
    emit(.usage(usage))
  }

  /// The error's code: a word, or the name of the one field that says more.
  static func code(_ error: JSONValue?) -> String? {
    let info = error?["codexErrorInfo"]
    return info?.string ?? info?.object?.keys.first
  }

  private func finish(_ ended: JSONValue) {
    guard let current = turn, let id = ended["id"]?.string, current.id == nil || current.id == id else { return }
    let code = Self.code(ended["error"]) ?? current.errorCode
    switch ended["status"]?.string {
    case _ where current.tooLong: endTurn(.failed(CodexWords.tooLong))
    case "interrupted": endTurn(.interrupted)
    case _ where current.interrupting: endTurn(.interrupted)
    case "failed" where CodexWords.isRefusal(code): endTurn(.refused)
    case "failed":
      Self.log.error("turn failed: \(code ?? "unknown", privacy: .public)")
      // The same conversation would be too long again. A new one starts from the recap.
      if code == "contextWindowExceeded" { dropSession(reason: "too long") }
      endTurn(.failed(CodexWords.failure(code, usage: lastUsage)))
    default: endTurn(.completed)
    }
  }

  // MARK: - Tools

  private func call(_ params: JSONValue, request: JSONValue, generation: Int) {
    guard let name = params["tool"]?.string, let callID = params["callId"]?.string else {
      session?.server.refuse(request, "Not a tool call.")
      return
    }
    // A tool acts only inside a running turn: never after Stop, and never between turns.
    guard let turn, !turn.interrupting, params["turnId"]?.string == turn.id || turn.id == nil else {
      session?.server.respond(request, Self.encoded(.error("No turn is running.")))
      return
    }
    let call = ToolCall(id: callID, name: name, arguments: params["arguments"] ?? [:])
    let (previous, host) = (lane, host)
    // Detached, so a slow tool runs off this actor and can be cancelled.
    let task = Task.detached { [weak self] in
      await previous?.value
      guard let self, await self.startCall(callID, generation: generation) else { return }
      await self.answer(callID, await host.call(call), generation: generation)
    }
    lane = task
    steps[callID] = Step(requestID: request, call: call, task: task)
  }

  /// The call's turn in the lane has come. False if it was stopped meanwhile, or is skipped.
  private func startCall(_ id: String, generation: Int) -> Bool {
    guard generation == self.generation, let step = steps[id], !step.task.isCancelled else { return false }
    if batchFailed {
      answer(id, .skipped, generation: generation)
      return false
    }
    turn?.message = nil
    emit(.toolStarted(step.call, summary: host.summary(for: step.call)))
    return true
  }

  private func answer(_ id: String, _ result: ToolResult, generation: Int) {
    guard generation == self.generation, let step = steps.removeValue(forKey: id) else { return }
    session?.server.respond(step.requestID, Self.encoded(result))
    emit(.toolFinished(id: id, ok: !result.endsBatch))
    if result.endsBatch { batchFailed = true }
    if replyOver, steps.isEmpty { (batchFailed, replyOver) = (false, false) }
  }

  private static func encoded(_ result: ToolResult) -> JSONValue {
    let items: [JSONValue] = result.content.map { content in
      switch content {
      case .text(let text): ["type": "inputText", "text": .string(text)]
      case .image(let data, let type): ["type": "inputImage", "imageUrl": .string(dataURL(data, type))]
      }
    }
    return ["contentItems": .array(items), "success": .bool(!result.isError)]
  }

  /// A turn's pictures, then its words.
  private static func items(_ input: TurnInput) -> JSONValue {
    let images: [JSONValue] = input.images.map {
      ["type": "image", "url": .string(dataURL($0.data, $0.mimeType))]
    }
    return .array(images + [["type": "text", "text": .string(input.textWithNote)]])
  }

  private static func dataURL(_ data: Data, _ type: String) -> String {
    "data:\(type);base64,\(data.base64EncodedString())"
  }

  // MARK: - The program's end

  private func ended(generation: Int) {
    guard generation == self.generation else { return }
    Self.log.error("codex exited")
    dropSession(reason: "exited")
    if let current = turn { endTurn(current.interrupting ? .interrupted : .failed(CodexWords.crashed)) }
  }

  /// Stops the process and forgets it. The next turn starts another, with the recap.
  private func dropSession(reason: String) {
    stopTools()
    generation += 1
    guard let old = session else { return }
    if old.turns > 0 {
      lostConversation = true
      // Now, not at the next send: that turn's note is made before it. A brain that is shut down has no next turn.
      if !sends.isClosed { host.conversationLost() }
    }
    session = nil
    old.server.kill()
    Self.log.info("codex dropped: \(reason, privacy: .public)")
  }
}
