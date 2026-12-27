import Foundation
import Synchronization

/// A job handed over to the owner's own Grok Build (plan 91): one `grok agent stdio` process with one conversation, in its
/// folder and in its auto mode. It has a list of steps and a way to ask of its own, so it needs no tools of Sosia's.
public final class GrokJob: AgentWork {
  private struct State {
    var reader: GrokJobReader
    /// What it waits to be told, by the request's id.
    var asked: [String: GrokJobReader.Asked] = [:]
    var isOver = false
  }

  public let events: AsyncStream<AgentWorkEvent>
  private let feed: AsyncStream<AgentWorkEvent>.Continuation
  private let server: AppServer
  private let session: String
  private let state: Mutex<State>
  /// Stops the program and everything it started.
  private let end: @Sendable () -> Void

  init(server: AppServer, session: String, tokens: Int?, end: @escaping @Sendable () -> Void) {
    (self.server, self.session, self.end) = (server, session, end)
    state = Mutex(State(reader: GrokJobReader(session: session, tokens: tokens)))
    (events, feed) = AsyncStream.makeStream()
  }

  /// Starts one, or with `session` carries on the conversation of that number. `tokens` is what it has used so far; nil when
  /// Sosia no longer knows, and then none are told, as any count would be wrong.
  @concurrent public static func start(
    session: UUID?, name: String, words: String, folder: URL, origin: ProjectOrigin, tokens: Int?
  ) async throws -> GrokJob {
    let cli: String
    switch await GrokCli.find() {
    case .success(let found): cli = found
    case .failure(let trouble): throw BrainFailure(trouble.words)
    }
    let path = await LoginPath.shared.value
    // The owner may have pressed Stop meanwhile.
    try Task.checkCancellation()
    let child: ChildProcess
    do {
      child = try ChildProcess(
        executable: cli, arguments: GrokCli.arguments,
        environment: GrokCli.environment(parent: ProcessInfo.processInfo.environment, cli: cli, path: path),
        directory: folder.path)
    } catch { throw BrainFailure(GrokWords.notStarting) }
    child.followAll()
    return try await open(
      child, session: session, name: name, words: words, folder: folder, origin: origin, tokens: tokens
    ) { child.killAll() }
  }

  /// Opens the conversation on a program that has started, and gives it the words. A program that can't do it is ended.
  /// `signIn` is another only when a test uses a pretend model.
  static func open(
    _ transport: any LineTransport, session: UUID?, name: String, words: String, folder: URL,
    origin: ProjectOrigin = .new, tokens: Int? = 0, signIn: String = GrokCli.planSignIn,
    end: @escaping @Sendable () -> Void
  ) async throws -> GrokJob {
    let server = AppServer(transport, saysVersion: true)
    do {
      // Any other sign-in would bill a key.
      let hello = try await GrokCli.hello(server)
      guard hello.signIn == signIn else { throw GrokCli.signedOut }
      try await server.request("authenticate", ["methodId": .string(signIn)])
      let answer = try await server.request(
        session == nil ? "session/new" : "session/resume",
        parameters(session: session, folder: folder, origin: origin, isUnified: hello.isUnified),
        timeout: .seconds(60))
      // Resuming answers with no number: it is the one asked for.
      guard let number = session ?? answer["sessionId"]?.string.flatMap(UUID.init(uuidString:)) else {
        throw AppServer.Failure(message: "no conversation")
      }
      let id = answer["sessionId"]?.string ?? number.uuidString.lowercased()
      if session == nil {
        _ = try? await server.request("_x.ai/session/rename", ["sessionId": .string(id), "title": .string(name)])
      }
      try Task.checkCancellation()
      let job = GrokJob(server: server, session: id, tokens: tokens, end: end)
      job.prompt(words)
      job.listen()
      job.feed.yield(.began(ConversationNumber(number)))
      return job
    } catch {
      end()
      let failure = error as? AppServer.Failure
      if session != nil, failure?.detail?["code"]?.string == noConversation { throw ConversationGone() }
      let known = failure?.code == -32_000 ? GrokWords.signedOut : nil
      throw BrainFailure((error as? JobTrouble)?.words ?? known ?? GrokWords.notStarting)
    }
  }

  /// What `session/resume` says of one that was deleted: its folder in Grok Build's own isn't there.
  private static let noConversation = "FS_NOT_FOUND"

  static func parameters(
    session: UUID?, folder: URL, origin: ProjectOrigin = .new, isUnified: Bool = false
  ) -> JSONValue {
    var parameters: [String: JSONValue] = [
      "cwd": .string(folder.path), "mcpServers": [],
      "_meta": [
        // What its own check won't allow, it does without, or asks about.
        "autoMode": true, "yoloMode": false,
        // A conversation keeps those it was begun with.
        "rules": .string(brief(origin, isUnified: isUnified)),
        "agentProfile": [
          "name": "sosia", "description": "A job Sosia handed over",
          "disallowedTools": .array(toolsOff.map { .string($0) }),
        ],
      ],
    ]
    if let session { parameters["sessionId"] = .string(session.uuidString.lowercased()) }
    return .object(parameters)
  }

  /// What a job goes without: the owner's MCP servers (`search_tool` and `use_tool` are the way to them), work set for later,
  /// helpers, words to its maker, pictures and films, and a plan that waits for a yes the owner has given already. Only 1.0
  /// heeds it: for 2.0 see `GrokCli.fixedVariables` and `arguments`.
  static let toolsOff = [
    "search_tool", "use_tool", "scheduler_create", "scheduler_delete", "scheduler_list", "workflow", "spawn_subagent",
    "send_feedback", "image_gen", "image_edit", "image_to_video", "reference_to_video", "enter_plan_mode",
    "exit_plan_mode",
  ]

  static func brief(_ origin: ProjectOrigin, isUnified: Bool = false) -> String {
    let (list, ask) = isUnified ? ("TodoWrite", "AskQuestion") : ("todo_write", "ask_user_question")
    return """
      \(JobBrief.opening)\(JobBrief.about(origin))
      - First list the steps with \(list): three to eight, each a few plain words. Keep their state right as you go.
      - Ask only what you can't decide yourself, with \(ask): one short question, two to four short answers. \
      Don't end your turn to ask.
      \(JobBrief.commits(origin))
      \(JobBrief.closing)
      """
  }

  // MARK: AgentWork

  /// Read at its next step. Words that come as its turn ends have a turn of their own, which it starts by itself.
  public func say(_ words: String) {
    let isAtWork = state.withLock { state in
      if !state.isOver { state.reader.said() }
      return !state.isOver
    }
    guard isAtWork else { return }
    _ = server.begin("_x.ai/interject", ["sessionId": .string(session), "text": .string(words)])
  }

  public func answer(_ id: String, _ answers: [String: String]) { reply(id) { $0.answered(answers) } }
  public func allow(_ id: String) { reply(id) { $0.allowed() } }
  public func refuse(_ id: String, because: String) {
    reply(id) { $0.refused(because) }
  }

  private func reply(_ id: String, _ make: (GrokJobReader.Asked) -> JSONValue?) {
    let found = state.withLock { state -> (request: JSONValue, answer: JSONValue)? in
      guard let asked = state.asked[id], let answer = make(asked) else { return nil }
      state.asked[id] = nil
      return (asked.request, answer)
    }
    if let found { server.respond(found.request, found.answer) }
  }

  /// Its own "by the way".
  public func ask(_ question: String) async -> String? {
    guard !state.withLock({ $0.isOver }) else { return nil }
    let answer = try? await server.request(
      "_x.ai/btw", ["sessionId": .string(session), "question": .string(SideQuestion.words(question))],
      timeout: SideQuestion.patience)
    return SideQuestion.answer(answer?["result"]?["answer"]?.string)
  }

  public func stop() {
    end()
    over(.failed(GrokWords.ended))
  }

  // MARK: The run

  private func prompt(_ words: String) {
    state.withLock { state in
      state.reader.turn = server.begin(
        "session/prompt", ["sessionId": .string(session), "prompt": [["type": "text", "text": .string(words)]]])
    }
  }

  private func listen() {
    // Held until the program ends, so what it says is always read to the end.
    Task.detached { [self] in
      for await message in server.incoming { read(message) }
      over(.failed(GrokWords.ended))
    }
  }

  private func read(_ message: AppServer.Incoming) {
    let news = state.withLock { state -> GrokJobReader.News in
      guard !state.isOver else { return .init() }
      let news = state.reader.read(message)
      if let asked = news.asked { state.asked[asked.id] = asked }
      return news
    }
    if let (id, answer) = news.answer {
      if let answer { server.respond(id, answer) } else { server.refuse(id, "Not supported by Sosia.") }
    }
    for event in news.events { feed.yield(event) }
    if let end = news.end { over(end) }
  }

  /// The run is over, and its program is no longer needed. What it left running goes with it.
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

/// Makes events of what Grok Build sends. Pure, so it is tested without a program.
struct GrokJobReader {
  /// A request that waits for the owner.
  struct Asked: Equatable {
    enum Kind: Equatable {
      /// Its questions' words, each with its choices.
      case questions([String: [String]])
      /// A step, with its own names for yes and no, each for this once.
      case step(yes: String, no: String?)
    }
    var id: String
    var request: JSONValue
    var kind: Kind

    func answered(_ answers: [String: String]) -> JSONValue? {
      guard case .questions(let asked) = kind else { return nil }
      var (picked, notes): ([String: JSONValue], [String: JSONValue]) = ([:], [:])
      for (question, choices) in asked {
        guard let answer = answers[question], !answer.isEmpty else { continue }
        if choices.contains(answer) {
          picked[question] = [.string(answer)]
        } else {
          // The owner's own words.
          (picked[question], notes[question]) = (["Other"], ["notes": .string(answer)])
        }
      }
      guard !picked.isEmpty else { return ["outcome": "cancelled"] }
      return ["outcome": "accepted", "answers": .object(picked), "annotations": .object(notes)]
    }

    func allowed() -> JSONValue? {
      guard case .step(let yes, _) = kind else { return nil }
      return Self.chosen(yes)
    }

    func refused(_ because: String) -> JSONValue? {
      guard case .step(_, let no) = kind else { return nil }
      return Self.refusal(no, because)
    }

    /// The reason goes with it: a no without one ends its turn, and the job.
    static func refusal(_ no: String?, _ because: String) -> JSONValue {
      guard let no else { return ["outcome": ["outcome": "cancelled"]] }
      return [
        "outcome": ["outcome": "selected", "optionId": .string(no)], "_meta": ["followup_message": .string(because)],
      ]
    }

    private static func chosen(_ option: String) -> JSONValue {
      ["outcome": ["outcome": "selected", "optionId": .string(option)]]
    }
  }

  struct News {
    var events: [AgentWorkEvent] = []
    var asked: Asked?
    /// An answer that needs nobody; nil refuses it.
    var answer: (id: JSONValue, JSONValue?)?
    var end: AgentWorkEnd?
  }

  let session: String
  /// The request its turn began with.
  var turn: String?
  private var tokens: Int?
  /// Counted since its turn began. 1.0 tells each reply's; 2.0 only the turn's, at its end.
  private var counted = 0
  private var steps: [AgentStep] = []
  private var last = ""
  private var isSpeaking = false
  private var acts = ActsUnderWay()
  /// The owner's words it hasn't written back yet, and those it has but no reply has come after.
  private var (sent, unread) = (0, 0)
  /// Its turn has ended, but not with all the owner's words in it: it begins another for them.
  private var isOwed = false

  init(session: String, tokens: Int? = 0) { (self.session, self.tokens) = (session, tokens) }

  mutating func said() { sent += 1 }

  mutating func read(_ message: AppServer.Incoming) -> News {
    var news = News()
    switch message {
    case .request(let id, let method, let params): ask(id, method, params, &news)
    case .notice(let method, let params):
      guard params["sessionId"]?.string == session else { return news }
      note(method, params, &news)
    case .answer(let id, let result):
      guard id == turn else { return news }
      switch result {
      case .failure(let failure): news.end = .failed(GrokWords.failure(failure.code))
      case .success(let answer):
        if sent + unread > 0, answer["stopReason"]?.string == "end_turn" {
          isOwed = true
        } else {
          news.end = end(answer["stopReason"]?.string)
        }
      }
    }
    return news
  }

  private func end(_ reason: String?) -> AgentWorkEnd {
    switch reason {
    case "end_turn": .finished(last.trimmingCharacters(in: .whitespacesAndNewlines))
    case "refusal": .failed(GrokWords.declined)
    default: .failed(GrokWords.ended)
    }
  }

  private mutating func note(_ method: String, _ params: JSONValue, _ news: inout News) {
    let update = params["update"]
    let count = { (name: String) in max(0, update?["usage"]?[name]?.whole ?? 0) }
    switch (method, update?["sessionUpdate"]?.string) {
    case ("session/update", "agent_message_chunk"):
      // Its last words are those after its last step.
      if !isSpeaking { (last, isSpeaking) = ("", true) }
      last += update?["content"]?["text"]?.string ?? ""
    case ("session/update", "tool_call"):
      // What it said before a step is whole once the step begins.
      if isSpeaking { news.events += AgentWorkEvent.said(last) }
      isSpeaking = false
      act(update, &news)
    case ("session/update", "tool_call_update"): act(update, &news)
    case ("session/update", "plan"): show(update?["entries"]?.array, &news)
    case ("_x.ai/session/interjection", _):
      sent = max(0, sent - 1)
      unread += 1
    case ("_x.ai/session_notification", "response_completed"):
      (unread, isSpeaking) = (0, false)
      // What it only read again from its cache is counted apart by Grok itself.
      let new = count("input_tokens") + count("output_tokens")
      counted += new
      add(new, &news)
    // 2.0 has read the owner's words between two replies.
    case ("_x.ai/session/steer_settled", _): isSpeaking = false
    case ("_x.ai/session_notification", "turn_completed"):
      if counted == 0 { add(max(0, count("inputTokens") - count("cachedReadTokens")) + count("outputTokens"), &news) }
      counted = 0
      // 2.0 doesn't say when a turn's last reply was whole; its end says so for all that was written back.
      if sent == 0 { unread = 0 }
      if isOwed, sent + unread == 0 { news.end = end(update?["stop_reason"]?.string) }
    default: break
    }
  }

  private mutating func act(_ update: JSONValue?, _ news: inout News) {
    guard let id = update?["toolCallId"]?.string else { return }
    let status = update?["status"]?.string
    if status == "completed" || status == "failed" {
      news.events += acts.ends(id, isDone: status == "completed")
    } else if let act = Self.act(update) {
      news.events += acts.begins(id, act)
    }
  }

  /// By the kinds of the protocol, which both versions tell. Its list and its questions are none of them. A call's first
  /// message has only the program's own name for its kind.
  private static func act(_ update: JSONValue?) -> AgentAct? {
    let input = update?["rawInput"]
    let path =
      update?["locations"]?.array?.first?["path"]?.string ?? input?["file_path"]?.string ?? input?["target_file"]?
      .string
      ?? ""
    return AcpReading.act(update?["kind"]?.string ?? update?["_meta"]?["x.ai/tool"]?["kind"]?.string, path)
  }

  private mutating func add(_ new: Int, _ news: inout News) {
    guard new > 0, let used = tokens else { return }
    tokens = used + new
    news.events.append(.tokens(used + new))
  }

  private mutating func ask(_ id: JSONValue, _ method: String, _ params: JSONValue, _ news: inout News) {
    let key = id.line
    switch method {
    case "_x.ai/ask_user_question":
      let questions = (params["questions"]?.array ?? []).compactMap { one -> AgentQuestion? in
        guard let words = one["question"]?.string, !words.isEmpty else { return nil }
        return AgentQuestion(words, choices: (one["options"]?.array ?? []).compactMap { $0["label"]?.string })
      }
      guard !questions.isEmpty else {
        news.answer = (id, ["outcome": "cancelled"])
        return
      }
      news.asked = Asked(
        id: key, request: id,
        kind: .questions(Dictionary(questions.map { ($0.words, $0.choices) }, uniquingKeysWith: { first, _ in first })))
      news.events.append(.asks(id: key, questions))
    case "session/request_permission":
      let option = { (kind: String) in
        params["options"]?.array?.first { $0["kind"]?.string == kind }?["optionId"]?.string
      }
      let no = option("reject_once")
      // Only for this once: a yes for always would be a rule the owner never saw. And they can't allow what isn't said.
      guard let yes = option("allow_once"), let words = AcpReading.words(params["toolCall"], plain: Self.plain) else {
        news.answer = (
          id, Asked.refusal(no, "The owner can't be shown what this is. Do it another way, or leave it out.")
        )
        return
      }
      news.asked = Asked(id: key, request: id, kind: .step(yes: yes, no: no))
      news.events.append(.wants(id: key, words))
    // It has the owner's yes to the whole job already.
    case "_x.ai/exit_plan_mode": news.answer = (id, ["outcome": "approved"])
    default: news.answer = (id, nil)
    }
  }

  private static let plain: Set = ["variant", "description", "is_background", "block_until_ms", "timeout"]

  private mutating func show(_ rows: [JSONValue]?, _ news: inout News) {
    let new = AcpReading.steps(rows)
    guard new != steps else { return }
    steps = new
    news.events.append(.steps(new))
  }
}
