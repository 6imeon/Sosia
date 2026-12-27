import Foundation
import Synchronization

/// A job handed over to the owner's own Codex (plan 88): one `codex app-server` process with one conversation, with its own
/// tools, in its folder. macOS keeps it from writing anywhere else and from the network; what it needs beyond that goes to
/// Codex's own reviewer. It lists its steps and asks the owner through two tools of Sosia's, which every model can use.
public final class CodexJob: AgentWork {
  private struct State {
    var reader: CodexJobReader
    /// What it waits to be told, by the request's id.
    var asked: [String: CodexJobReader.Asked] = [:]
    var turn: String?
    /// The owner's words that no turn has taken yet, in their order.
    var unsaid: [String] = []
    /// Words are on their way into the turn. If it ends first, how it ended is held: they may need another.
    var isSteering = false
    var held: AgentWorkEnd?
    var isOver = false
  }

  public let events: AsyncStream<AgentWorkEvent>
  private let feed: AsyncStream<AgentWorkEvent>.Continuation
  private let server: AppServer
  private let thread: String
  private let state: Mutex<State>
  /// Stops the program and everything it started.
  private let end: @Sendable () -> Void

  init(server: AppServer, thread: String, folder: URL, end: @escaping @Sendable () -> Void) {
    (self.server, self.thread, self.end) = (server, thread, end)
    state = Mutex(State(reader: CodexJobReader(folder: folder)))
    (events, feed) = AsyncStream.makeStream()
  }

  /// Starts one, or with `thread` carries on the conversation of that number.
  @concurrent public static func start(
    thread: UUID?, name: String, words: String, folder: URL, origin: ProjectOrigin
  ) async throws -> CodexJob {
    let found = await CodexCli.find()
    guard let cli = found.cli else { throw BrainFailure(found.words) }
    let child: ChildProcess
    do {
      let features = try await CodexCli.features(of: cli)
      guard
        let arguments = CodexCli.jobArguments(features: features, mcpServers: try await CodexCli.mcpServers(of: cli))
      else { throw AppServer.Failure(message: "an MCP server's name can't be written safely") }
      // The owner may have pressed Stop meanwhile.
      try Task.checkCancellation()
      child = try ChildProcess(
        executable: cli, arguments: arguments,
        environment: CodexCli.jobEnvironment(
          parent: ProcessInfo.processInfo.environment, cli: cli, path: await LoginPath.shared.value),
        directory: folder.path)
    } catch { throw BrainFailure(CodexWords.jobNotStarting) }
    child.followAll()
    return try await open(child, thread: thread, name: name, words: words, folder: folder, origin: origin) {
      child.killAll()
    }
  }

  /// Opens the conversation on a program that has started, and gives it the words. A program that can't do it is ended.
  static func open(
    _ transport: any LineTransport, thread: UUID?, name: String, words: String, folder: URL,
    origin: ProjectOrigin = .new,
    end: @escaping @Sendable () -> Void
  ) async throws -> CodexJob {
    let server = AppServer(transport)
    do {
      try await CodexSession.hello(server)
      // Any other sign-in would bill a key. Nothing else of the answer is read: it holds the owner's email too.
      guard try await server.request("account/read", ["refreshToken": false])["account"]?["type"]?.string == "chatgpt"
      else { throw CodexSession.NotReady.signedOut }
      let answer = try await server.request(
        thread == nil ? "thread/start" : "thread/resume", parameters(thread: thread, folder: folder, origin: origin))
      guard let id = answer["thread"]?["id"]?.string, let number = UUID(uuidString: id) else {
        throw AppServer.Failure(message: "no conversation")
      }
      // What the owner was told of it holds only behind this fence, whatever their own settings or a later Codex say.
      guard answer["sandbox"]?["type"]?.string == "workspaceWrite", answer["sandbox"]?["networkAccess"]?.bool != true
      else { throw AppServer.Failure(message: "not the fence asked for") }
      if thread == nil {
        _ = try? await server.request("thread/name/set", ["threadId": .string(id), "name": .string(name)])
      }
      try Task.checkCancellation()
      let job = CodexJob(server: server, thread: id, folder: folder, end: end)
      job.listen()
      try await job.startTurn(words)
      job.feed.yield(.began(ConversationNumber(number)))
      return job
    } catch {
      end()
      if thread != nil, (error as? AppServer.Failure)?.message.contains(Self.noConversation) == true {
        throw ConversationGone()
      }
      let why = (error as? CodexSession.NotReady)?.words ?? CodexWords.jobNotStarting
      throw BrainFailure(why)
    }
  }

  /// What `thread/resume` says of one that was deleted.
  private static let noConversation = "no rollout found"

  static func parameters(thread: UUID?, folder: URL, origin: ProjectOrigin = .new) -> JSONValue {
    var parameters: [String: JSONValue] = [
      "cwd": .string(folder.path),
      "sandbox": "workspace-write",
      // Its auto mode: what the fence stops goes to Codex's own reviewer first.
      "approvalPolicy": "on-request",
      "approvalsReviewer": "auto_review",
      "developerInstructions": .string(brief(origin)),
    ]
    if let thread {
      // The conversation keeps the tools it was started with.
      parameters["threadId"] = .string(thread.uuidString.lowercased())
      parameters["excludeTurns"] = true
    } else {
      parameters["dynamicTools"] = tools
    }
    return .object(parameters)
  }

  // MARK: AgentWork

  public func say(_ words: String) {
    state.withLock { state in if !state.isOver { state.unsaid.append(words) } }
    steer()
  }

  /// Gives the turn what it hasn't had, one after another so they stay in order. What it can't take waits for the next.
  private func steer() {
    let begins = state.withLock { state in
      guard !state.isOver, !state.isSteering, state.turn != nil, !state.unsaid.isEmpty else { return false }
      state.isSteering = true
      return true
    }
    guard begins else { return }
    Task { [self] in
      var isTaken = true
      while let (turn, words) = nextWords(isTaken) {
        isTaken =
          (try? await server.request(
            "turn/steer",
            ["threadId": .string(thread), "expectedTurnId": .string(turn), "input": Self.input(words)])) != nil
        if isTaken { state.withLock { state in if !state.unsaid.isEmpty { state.unsaid.removeFirst() } } }
      }
      let end = state.withLock { state in
        defer { state.held = nil }
        return state.held
      }
      if let end { finish(end) }
    }
  }

  /// Nil when there is nothing more to give, or the turn wouldn't have the last: then nothing is on its way any more.
  private func nextWords(_ wasTaken: Bool) -> (turn: String, words: String)? {
    state.withLock { state in
      if wasTaken, !state.isOver, let turn = state.turn, let words = state.unsaid.first { return (turn, words) }
      state.isSteering = false
      return nil
    }
  }

  /// The turn has ended and nothing is on its way into it. Words that came too late have a turn of their own first.
  private func finish(_ end: AgentWorkEnd) {
    if case .finished = end, goOn() { return }
    over(end)
  }

  public func answer(_ id: String, _ answers: [String: String]) { reply(id) { $0.answered(answers) } }
  public func allow(_ id: String) { reply(id) { $0.allowed() } }
  public func committed(_ id: String, _ words: String) { reply(id) { $0.told(words) } }
  public func refuse(_ id: String, because: String) {
    reply(id) { $0.refused() }
    // Its answer has no room for a reason.
    say(because)
  }

  private func reply(_ id: String, _ make: (CodexJobReader.Asked) -> JSONValue?) {
    // An answer of the wrong kind leaves it waiting.
    let found = state.withLock { state -> (request: JSONValue, answer: JSONValue)? in
      guard let asked = state.asked[id], let answer = make(asked) else { return nil }
      state.asked[id] = nil
      return (asked.request, answer)
    }
    if let found { server.respond(found.request, found.answer) }
  }

  /// `thread/sample`: one reply from the conversation as it stands, which it never has in it.
  public func ask(_ question: String) async -> String? {
    guard let turn = state.withLock({ $0.isOver ? nil : $0.turn }) else { return nil }
    let answer = try? await server.request(
      "thread/sample",
      [
        "threadId": .string(thread), "expectedTurnId": .string(turn), "allowInProgressTurn": true,
        "prompt": .string(SideQuestion.words(question)),
      ], timeout: SideQuestion.patience)
    return SideQuestion.answer(answer?["text"]?.string)
  }

  public func stop() {
    end()
    over(.failed(CodexWords.jobEnded))
  }

  // MARK: The run

  private func listen() {
    // Held until the program ends, so what it says is always read to the end.
    Task.detached { [self] in
      for await message in server.incoming { read(message) }
      over(.failed(CodexWords.jobEnded))
    }
  }

  private func startTurn(_ words: String) async throws {
    let answer = try await server.request("turn/start", ["threadId": .string(thread), "input": Self.input(words)])
    guard let id = answer["turn"]?["id"]?.string else { return }
    // One so short that it has ended already isn't running.
    state.withLock { state in if !state.reader.ended.contains(id) { state.turn = id } }
    steer()
  }

  /// Another turn, for words the last one was too late for. False when there are none.
  private func goOn() -> Bool {
    let words = state.withLock { state in
      defer { state.unsaid = [] }
      return state.unsaid.joined(separator: "\n\n")
    }
    guard !words.isEmpty else { return false }
    Task { [self] in
      do { try await startTurn(words) } catch { over(.failed(CodexWords.jobEnded)) }
    }
    return true
  }

  private static func input(_ words: String) -> JSONValue { [["type": "text", "text": .string(words)]] }

  private func read(_ message: AppServer.Incoming) {
    let news = state.withLock { state -> CodexJobReader.News in
      guard !state.isOver else { return .init() }
      var news = state.reader.read(message, thread: thread)
      if let asked = news.asked { state.asked[asked.id] = asked }
      if let gone = news.gone { state.asked[gone] = nil }
      if let turn = news.turn { state.turn = turn }
      if news.end != nil {
        state.turn = nil
        if state.isSteering { (state.held, news.end) = (news.end, nil) }
      }
      return news
    }
    if let (id, answer) = news.answer {
      if let answer { server.respond(id, answer) } else { server.refuse(id, "Not supported by Sosia.") }
    }
    for event in news.events { feed.yield(event) }
    if let end = news.end { finish(end) }
  }

  /// The run is over, and its program is no longer needed. What it left running goes with it: its fence would.
  private func over(_ end: AgentWorkEnd) {
    let isFirst = state.withLock { state in
      defer { state.isOver = true }
      return !state.isOver
    }
    guard isFirst else { return }
    feed.yield(.ended(end))
    feed.finish()
    self.end()
  }
}

extension CodexJob {
  static let showSteps = "show_steps"
  static let askOwner = "ask_owner"
  static let commit = "commit"

  static let tools: JSONValue = [
    [
      "type": "function", "name": .string(showSteps),
      "description":
        "Shows the owner your list of steps, on a small card. Call it before you begin, and again, with the whole list, whenever a step starts or is done.",
      "inputSchema": [
        "type": "object", "required": ["steps"], "additionalProperties": false,
        "properties": [
          "steps": [
            "type": "array",
            "items": [
              "type": "object", "required": ["name", "state"], "additionalProperties": false,
              "properties": [
                "name": ["type": "string", "description": "A few plain words"],
                "state": ["type": "string", "enum": ["waiting", "doing", "done"]],
              ],
            ],
          ]
        ],
      ],
    ],
    [
      "type": "function", "name": .string(askOwner),
      "description":
        "Asks the owner one question and waits for the answer, which may take many minutes. If the call goes on in the background, wait for it.",
      "inputSchema": [
        "type": "object", "required": ["question"], "additionalProperties": false,
        "properties": [
          "question": ["type": "string", "description": "One short question"],
          "answers": ["type": "array", "items": ["type": "string"], "description": "Two to four short answers"],
        ],
      ],
    ],
    [
      "type": "function", "name": .string(commit),
      "description":
        "Commits everything in this folder that isn't committed yet, on the branch it is on. Call it when a part that belongs together is done and works, before you begin the next.",
      "inputSchema": [
        "type": "object", "required": ["message"], "additionalProperties": false,
        "properties": [
          "message": [
            "type": "string",
            "description":
              "What changed in the project and why, not the steps you took. A first line under 70 characters, such as “Make the water level green”; then, only if there is more to say, an empty line and a few short lines.",
          ]
        ],
      ],
    ],
  ]

  static func brief(_ origin: ProjectOrigin) -> String {
    """
    \(JobBrief.opening)\(JobBrief.about(origin))
    - First list the steps with \(showSteps): three to eight, each a few plain words. Keep it right as you go.
    - Ask only what you can't decide yourself, with \(askOwner), and with no other tool: one short question, two to four \
    short answers. Don't end your turn to ask.
    \(JobBrief.commits(origin))
    - You can't write to .git yourself: commit with \(commit). If you don't have that tool, don't mention commits, and say \
    at the end what you changed: Sosia commits it under those words.
    \(JobBrief.closing)
    """
  }
}

/// Makes events of what Codex sends. Pure, so it is tested without a program.
struct CodexJobReader {
  /// A request of Codex's that waits for the owner.
  struct Asked: Equatable {
    enum Kind: Equatable {
      /// Sosia's own tool.
      case question(String)
      /// Codex's own way: each question's words, by its id.
      case questions([String: String])
      case step
      /// More than its fence allows: what it asked for.
      case permissions(JSONValue)
      case commit
    }
    var id: String
    var request: JSONValue
    var kind: Kind

    func answered(_ answers: [String: String]) -> JSONValue? {
      switch kind {
      case .question(let words): CodexJobReader.said(answers[words] ?? "They gave no answer. Decide yourself.")
      case .questions(let ids):
        ["answers": .object(ids.mapValues { ["answers": .array(answers[$0].map { [.string($0)] } ?? [])] })]
      case .step, .permissions, .commit: nil
      }
    }

    func told(_ words: String) -> JSONValue? { kind == .commit ? CodexJobReader.said(words) : nil }

    func allowed() -> JSONValue? {
      switch kind {
      case .step: ["decision": "accept"]
      case .permissions(let all): ["permissions": all, "scope": "turn"]
      case .question, .questions, .commit: nil
      }
    }

    func refused() -> JSONValue? {
      switch kind {
      case .step: ["decision": "decline"]
      case .permissions: ["permissions": [:], "scope": "turn"]
      case .question, .questions, .commit: nil
      }
    }
  }

  struct News {
    var events: [AgentWorkEvent] = []
    var asked: Asked?
    /// It no longer waits for this one.
    var gone: String?
    /// An answer for Codex that needs nobody; nil refuses it.
    var answer: (id: JSONValue, JSONValue?)?
    var turn: String?
    var end: AgentWorkEnd?
  }

  /// The job's: a step anywhere else is shown with where.
  let folder: URL
  /// The files of each change it has begun: its request to make one doesn't name them.
  private var files: [String: [String]] = [:]
  private var steps: [AgentStep] = []
  /// It uses Sosia's list, so a plan of its own isn't shown.
  private var hasList = false
  private var last = ""
  private var acts = ActsUnderWay()
  private var errorCode: String?
  private var usage: PlanUsage?
  private(set) var ended: Set<String> = []

  init(folder: URL) { self.folder = folder }

  mutating func read(_ message: AppServer.Incoming, thread: String) -> News {
    var news = News()
    switch message {
    case .request(let id, let method, let params): ask(id, method, params, &news)
    case .notice(let method, let params):
      // A helper's conversation isn't the job's. The plan's usage belongs to none.
      guard params["threadId"]?.string == thread || method == "account/rateLimits/updated" else { return news }
      note(method, params, &news)
    case .answer: break
    }
    return news
  }

  private mutating func note(_ method: String, _ params: JSONValue, _ news: inout News) {
    switch method {
    case "turn/started":
      news.turn = params["turn"]?["id"]?.string
      news.events += acts.endsAll()
      // The one before it had its own.
      (last, errorCode) = ("", nil)
    case "turn/plan/updated":
      guard !hasList else { return }
      show(params["plan"]?.array, name: "step", &news)
    case "thread/tokenUsage/updated":
      let total = params["tokenUsage"]?["total"]
      let count = { (name: String) in total?[name]?.number.flatMap { Int(exactly: $0.rounded()) } ?? 0 }
      let used = max(0, count("inputTokens") - count("cachedInputTokens")) + count("outputTokens")
      if used > 0 { news.events.append(.tokens(used)) }
    case "account/rateLimits/updated":
      guard let new = CodexSession.usage(params["rateLimits"]) else { return }
      usage = new
      news.events.append(.usage(new))
    case "item/started":
      guard let item = params["item"], let id = item["id"]?.string else { return }
      if let act = Self.act(item) { news.events += acts.begins(id, act) }
      guard item["type"]?.string == "fileChange" else { return }
      files[id] = (params["item"]?["changes"]?.array ?? []).compactMap { $0["path"]?.string }
    case "item/completed":
      if let id = params["item"]?["id"]?.string {
        files[id] = nil
        // A command that ran and found something wrong is "failed" as well: it was run all the same.
        let isRun = params["item"]?["exitCode"]?.number != nil
        news.events += acts.ends(
          id, isDone: isRun || !["failed", "declined"].contains(params["item"]?["status"]?.string))
      }
      if params["item"]?["type"]?.string == "agentMessage", let words = params["item"]?["text"]?.string {
        last = words
        news.events += AgentWorkEvent.said(words)
      }
    case "serverRequest/resolved":
      guard let id = params["requestId"]?.line else { return }
      news.gone = id
      news.events.append(.withdrew(id: id))
    case "error":
      if params["willRetry"]?.bool != true { errorCode = CodexBrain.code(params["error"]) }
    case "turn/completed":
      guard let turn = params["turn"] else { return }
      if let id = turn["id"]?.string { ended.insert(id) }
      news.end = end(turn)
    default: break
    }
  }

  private static func act(_ item: JSONValue) -> AgentAct? {
    switch item["type"]?.string {
    case "fileChange": return .write(item["changes"]?.array?.first?["path"]?.string ?? "")
    case "webSearch": return .searchWeb
    case "commandExecution":
      // It reads and searches by commands, and says which are only that.
      let kinds = item["commandActions"]?.array ?? []
      guard let first = kinds.first, kinds.allSatisfy({ $0["type"]?.string != "unknown" }) else { return .run }
      return first["type"]?.string == "read" ? .read(first["name"]?.string ?? "") : .look
    default: return nil
    }
  }

  private func end(_ turn: JSONValue) -> AgentWorkEnd {
    let code = CodexBrain.code(turn["error"]) ?? errorCode
    return switch turn["status"]?.string {
    case "completed": .finished(last)
    case "failed" where CodexWords.isRefusal(code): .failed(CodexWords.jobDeclined)
    case "failed": .failed(CodexWords.jobFailure(code, usage: usage))
    default: .failed(CodexWords.jobEnded)
    }
  }

  private mutating func ask(_ id: JSONValue, _ method: String, _ params: JSONValue, _ news: inout News) {
    let key = id.line
    switch method {
    case "item/tool/call" where params["tool"]?.string == CodexJob.showSteps:
      hasList = true
      show(params["arguments"]?["steps"]?.array, name: "name", &news)
      news.answer = (id, Self.said("Shown."))
    case "item/tool/call" where params["tool"]?.string == CodexJob.askOwner:
      let words = (params["arguments"]?["question"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !words.isEmpty else {
        news.answer = (id, Self.said("There was no question in it."))
        return
      }
      news.asked = Asked(id: key, request: id, kind: .question(words))
      let choices = (params["arguments"]?["answers"]?.array ?? []).compactMap(\.string)
      news.events.append(.asks(id: key, [AgentQuestion(words, choices: choices)]))
    case "item/tool/call" where params["tool"]?.string == CodexJob.commit:
      let words = (params["arguments"]?["message"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !words.isEmpty else {
        news.answer = (id, Self.said("Nothing was committed: it needs a message."))
        return
      }
      news.asked = Asked(id: key, request: id, kind: .commit)
      news.events.append(.commits(id: key, words))
    case "item/tool/requestUserInput":
      let questions = (params["questions"]?.array ?? []).compactMap { one -> (id: String, AgentQuestion)? in
        // What it calls secret is a password or the like: never asked for on a card.
        guard let id = one["id"]?.string, let words = one["question"]?.string, one["isSecret"]?.bool != true else {
          return nil
        }
        return (id, AgentQuestion(words, choices: (one["options"]?.array ?? []).compactMap { $0["label"]?.string }))
      }
      guard !questions.isEmpty else {
        news.answer = (id, ["answers": [:]])
        return
      }
      news.asked = Asked(
        id: key, request: id,
        kind: .questions(Dictionary(questions.map { ($0.id, $0.1.words) }, uniquingKeysWith: { first, _ in first })))
      news.events.append(.asks(id: key, questions.map(\.1)))
    case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
      let step = Asked(id: key, request: id, kind: .step)
      // The owner can't allow what the request doesn't say.
      guard let words = words(params) else {
        news.answer = (id, step.refused())
        return
      }
      news.asked = step
      news.events.append(.wants(id: key, words))
    case "item/permissions/requestApproval":
      let wanted = params["permissions"] ?? [:]
      news.asked = Asked(id: key, request: id, kind: .permissions(wanted))
      news.events.append(.wants(id: key, "More access: \(wanted.line)" + place(params)))
    default: news.answer = (id, nil)
    }
  }

  private mutating func show(_ rows: [JSONValue]?, name: String, _ news: inout News) {
    let new = (rows ?? []).enumerated().compactMap { index, row -> AgentStep? in
      guard let words = row[name]?.string, !words.isEmpty else { return nil }
      let state: AgentStep.State =
        switch row["state"]?.string ?? row["status"]?.string {
        case "done", "completed": .done
        case "doing", "inProgress": .doing
        default: .waiting
        }
      return AgentStep(id: String(index), name: words, state: state)
    }
    guard new != steps else { return }
    steps = new
    news.events.append(.steps(new))
  }

  /// What it wants to do, whole: the command, or the files it would change. Anything in the request that isn't known to be
  /// plain is shown with it, but for its own reason, which only argues for it. Nil when it doesn't say what.
  private func words(_ params: JSONValue) -> String? {
    let known: Set = [
      "threadId", "turnId", "itemId", "approvalId", "startedAtMs", "environmentId", "cwd", "reason", "command",
      "commandActions", "availableDecisions", "proposedExecpolicyAmendment", "proposedNetworkPolicyAmendments",
    ]
    var more = (params.object ?? [:]).filter { !known.contains($0.key) && $0.value != .null }
    if more["kind"]?.string == "command" { more["kind"] = nil }
    let paths = params["itemId"]?.string.flatMap { files[$0] } ?? []
    guard let what = params["command"]?.string ?? (paths.isEmpty ? nil : "Change " + paths.joined(separator: ", "))
    else { return nil }
    return what + place(params) + (more.isEmpty ? "" : " \(JSONValue.object(more).line)")
  }

  /// Where it would run, when that isn't the job's folder.
  private func place(_ params: JSONValue) -> String {
    guard let path = params["cwd"]?.string,
      URL(filePath: path).resolvingSymlinksInPath().path != folder.resolvingSymlinksInPath().path
    else { return "" }
    return " (in \(path))"
  }

  static func said(_ words: String) -> JSONValue {
    ["contentItems": [["type": "inputText", "text": .string(words)]], "success": true]
  }
}

extension CodexCli {
  /// What a job goes without: everything that could reach past its folder, the screen above all. A name this version doesn't
  /// have would stop it from starting, so only those it lists are used.
  static let jobFeaturesOff = [
    "agent_message_board", "agent_message_board_mcp", "apps", "artifact", "browser_use", "browser_use_external",
    "browser_use_full_cdp_access", "chronicle", "computer_use", "enable_mcp_apps", "in_app_browser",
    "in_app_local_automation", "memories", "multi_agent", "plugins", "remote_plugin",
  ]

  /// A job's arguments. The owner's own settings and `AGENTS.md` load, as in their own conversations; their MCP servers don't.
  /// Nil for a server's name that can't be written safely.
  static func jobArguments(features: Set<String>, mcpServers: [String]) -> [String]? {
    guard let off = switchedOff(mcpServers) else { return nil }
    var arguments = ["app-server"]
    for name in jobFeaturesOff where features.contains(name) { arguments += ["--disable", name] }
    // The owner's own program for each turn's end would tell them a second time.
    // Their fence may be wider than what the card says of a job's.
    let own = [
      "agents.enabled=false", "notify=[]", "sandbox_workspace_write.network_access=false",
      "sandbox_workspace_write.writable_roots=[]",
    ]
    for setting in own + off { arguments += ["-c", setting] }
    return arguments
  }

  /// Codex's variables, with the `PATH` of the owner's own shell: an app opened from Finder has none of their tools.
  static func jobEnvironment(parent: [String: String], cli: String, path: String?) -> [String: String] {
    var environment = environment(parent: parent, cli: cli)
    if let path { environment["PATH"] = path }
    return environment
  }

  /// Why it can't take a job now; nil when it can.
  public static func jobTrouble() async -> JobTrouble? {
    let found = await find()
    return found.cli == nil ? JobTrouble(found.words, found.state) : nil
  }
}

extension CodexWords {
  static let jobNotStarting = "Codex didn’t start the job."
  static let jobEnded = "Codex stopped before it was done."
  static let jobDeclined = "Codex declined to do this."

  static func jobFailure(_ code: String?, usage: PlanUsage?) -> String {
    let known = [
      "usageLimitExceeded", "sessionBudgetExceeded", "unauthorized", "serverOverloaded", "rateLimitExceeded",
    ]
    return code.map(known.contains) == true || usage?.status == .rejected ? failure(code, usage: usage) : jobEnded
  }
}
