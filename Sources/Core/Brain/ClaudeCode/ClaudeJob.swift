import Foundation
import Synchronization

/// A job handed over to the owner's own Claude Code (plan 87, docs/research/agent-harnesses.md): `claude -p` with its own
/// tools, in the project's folder, in its auto mode. Its flags are apart from the brain's (`ClaudeCli.arguments`),
/// which turn every tool off. The login stays inside the CLI.
public final class ClaudeJob: AgentWork {
  public let events: AsyncStream<AgentWorkEvent>

  private struct State {
    var reader: ClaudeJobReader
    /// What it asked, as it came: the answer goes back with it.
    var asked: [String: JSONValue] = [:]
    /// Questions on the side that wait for their answer, by the request's id.
    var sides: [String: CheckedContinuation<String?, Never>] = [:]
    var isOver = false
  }

  private let state: Mutex<State>
  private let transport: any LineTransport
  private let feed: AsyncStream<AgentWorkEvent>.Continuation
  private let end: @Sendable () -> Void

  /// `end` stops the program and everything it started.
  /// `steps` and `tokens` are those of the run it carries on, as far as Sosia knows them.
  init(
    transport: any LineTransport, steps: [AgentStep] = [], tokens: Int = 0, end: @escaping @Sendable () -> Void
  ) {
    state = Mutex(State(reader: ClaudeJobReader(steps: steps, tokens: tokens)))
    self.transport = transport
    self.end = end
    (events, feed) = AsyncStream.makeStream()
  }

  /// Starts one. With `resuming`, it carries on a session that was cut short, or has more to do.
  @concurrent public static func start(
    session: UUID, name: String, words: String, folder: URL, resuming: Bool, origin: ProjectOrigin,
    steps: [AgentStep], tokens: Int, checks: BrainFolder
  ) async throws -> ClaudeJob {
    let cli = try await ClaudeCli.verifiedPath(folder: checks)
    let environment = ClaudeCli.jobEnvironment(
      parent: ProcessInfo.processInfo.environment, cli: cli, path: await LoginPath.shared.value)
    // The owner may have pressed Stop meanwhile.
    try Task.checkCancellation()
    let child = try ChildProcess(
      executable: cli,
      arguments: ClaudeCli.jobArguments(session: session, name: name, resuming: resuming, origin: origin),
      environment: environment,
      directory: folder.path)
    child.followAll()
    let job = ClaudeJob(transport: child, steps: steps, tokens: tokens, end: { child.killAll() })
    job.begin(words)
    return job
  }

  func begin(_ words: String) {
    transport.writeLine(ControlChannel.request(id: "start", subtype: "initialize"))
    transport.writeLine(ControlChannel.userFrame(TurnInput(text: words)))
    // Held until the program ends, so its output is always read to the end.
    Task.detached { [self] in
      for await line in transport.lines { read(line) }
      over(.failed(PlanWords.jobEnded))
    }
  }

  public func say(_ words: String) {
    transport.writeLine(ControlChannel.userFrame(TurnInput(text: words), steer: true))
  }

  public func answer(_ id: String, _ answers: [String: String]) {
    guard case .object(var input)? = state.withLock({ $0.asked.removeValue(forKey: id) }) else { return }
    input["answers"] = .object(answers.mapValues { .string($0) })
    transport.writeLine(
      ControlChannel.success(id: id, response: ["behavior": "allow", "updatedInput": .object(input)]))
  }

  public func allow(_ id: String) {
    guard let input = state.withLock({ $0.asked.removeValue(forKey: id) }) else { return }
    transport.writeLine(ControlChannel.success(id: id, response: ["behavior": "allow", "updatedInput": input]))
  }

  public func refuse(_ id: String, because: String) {
    guard state.withLock({ $0.asked.removeValue(forKey: id) }) != nil else { return }
    transport.writeLine(
      ControlChannel.success(id: id, response: ["behavior": "deny", "message": .string(because)]))
  }

  /// The CLI's `side_question`, which its documents don't name (docs/research/what-is-it-working-on.md): one that doesn't
  /// know it says so at once.
  public func ask(_ question: String) async -> String? {
    let id = "side-\(UUID().uuidString.lowercased())"
    let late = Task { [self] in
      try await Task.sleep(for: SideQuestion.patience)
      told(id, nil)
    }
    defer { late.cancel() }
    return await withCheckedContinuation { waiting in
      let isAtWork = state.withLock { state in
        if !state.isOver { state.sides[id] = waiting }
        return !state.isOver
      }
      guard isAtWork else { return waiting.resume(returning: nil) }
      transport.writeLine(
        ControlChannel.request(
          id: id, subtype: "side_question", fields: ["question": .string(SideQuestion.words(question))]))
    }
  }

  private func told(_ id: String, _ answer: String?) {
    state.withLock { $0.sides.removeValue(forKey: id) }?.resume(returning: SideQuestion.answer(answer))
  }

  public func stop() {
    end()
    over(.failed(PlanWords.jobEnded))
  }

  private func read(_ line: String) {
    let news = state.withLock { state in
      let news = state.reader.read(line)
      if let (id, input) = news.asked { state.asked[id] = input }
      return news
    }
    if let refused = news.refused {
      transport.writeLine(ControlChannel.error(id: refused, message: "Sosia doesn't do that."))
    }
    if let (id, answer) = news.told { told(id, answer) }
    guard !state.withLock({ $0.isOver }) else { return }
    for event in news.events {
      if case .ended(let end) = event { over(end) } else { feed.yield(event) }
    }
  }

  /// The run is over: nothing more is sent, and the program leaves by itself, or is made to. After a good end, what it left
  /// running stays: a website it made may be served from there.
  private func over(_ end: AgentWorkEnd) {
    let (isFirst, sides) = state.withLock { state in
      defer { (state.isOver, state.sides) = (true, [:]) }
      return (!state.isOver, state.sides.values)
    }
    for waiting in sides { waiting.resume(returning: nil) }
    guard isFirst else { return }
    feed.yield(.ended(end))
    feed.finish()
    transport.closeInput()
    Task.detached { [self] in
      try? await Task.sleep(for: .seconds(5))
      if case .finished = end { transport.kill() } else { self.end() }
    }
  }
}

/// Makes events of what the CLI prints. Pure, so it is tested without a program.
struct ClaudeJobReader {
  struct News {
    var events: [AgentWorkEvent] = []
    /// A question or a step it asks about, with what it sent.
    var asked: (id: String, input: JSONValue)?
    /// A request Sosia doesn't know, by its id.
    var refused: String?
    /// The answer to a request of Sosia's; nil when it was refused.
    var told: (id: String, String?)?
  }

  private var steps: [AgentStep]
  private var hasBegun = false
  /// Steps being made, by the call that makes them: their number comes with the answer.
  private var making: [String: AgentStep] = [:]
  private var acts = ActsUnderWay()
  private var errorCode: String?
  private var usage: PlanUsage?

  /// Tokens of the messages that are over, and of the one being written.
  private var tokens: Int
  private var writing = 0

  init(steps: [AgentStep] = [], tokens: Int = 0) { (self.steps, self.tokens) = (steps, tokens) }

  mutating func read(_ line: String) -> News {
    var news = News()
    guard let json = JSONValue.parse(line) else { return news }
    if json["type"]?.string == "stream_event" {
      count(json["event"], &news)
      // A long file is named here before it is written: its path comes with the whole of it.
      if json["parent_tool_use_id"]?.string == nil, let part = json["event"]?["content_block"] { act(part, &news) }
      return news
    }
    // A helper's own steps aren't the job's.
    if !hasBegun, json["type"]?.string == "assistant" {
      hasBegun = true
      news.events.append(.began(nil))
    }
    let isHelpers = json["parent_tool_use_id"]?.string != nil
    if let content = json["message"]?["content"]?.array, !isHelpers {
      let before = steps
      for part in content {
        note(part, &news)
        step(part, result: json["tool_use_result"])
        act(part, &news)
      }
      if steps != before { news.events.append(.steps(steps)) }
    }
    switch ControlChannel.classify(line) {
    case .request(let id, let request): ask(id, request, &news)
    case .response(let id, let isDone, let answer): news.told = (id, isDone ? answer["response"]?.string : nil)
    case .cancel(let id): news.events.append(.withdrew(id: id))
    case .usage(let new):
      usage = new
      news.events.append(.usage(new))
    case .assistantError(let code): errorCode = code
    case .result(let result):
      // Words passed on late are a turn of their own: the job isn't over until that has run too.
      guard (json["queued_turn_count"]?.number ?? 0) == 0 || result.isError else { break }
      settle(json["modelUsage"], &news)
      if result.isError, !hasBegun, Self.isGone(json["errors"]) {
        news.events.append(.ended(.gone))
      } else if result.isError {
        news.events.append(.ended(.failed(PlanWords.jobFailure(code: errorCode, usage: usage))))
      } else if result.refused {
        news.events.append(.ended(.failed(PlanWords.jobDeclined)))
      } else {
        news.events.append(.ended(.finished(json["result"]?.string ?? "")))
      }
    default: break
    }
    return news
  }

  /// It clears old conversations away by itself.
  private static func isGone(_ errors: JSONValue?) -> Bool {
    (errors?.array ?? []).contains { $0.string?.hasPrefix("No conversation found") == true }
  }

  /// The count so far. A message's own is right only in its `message_delta`: what comes before it is a placeholder.
  private mutating func count(_ event: JSONValue?, _ news: inout News) {
    switch event?["type"]?.string {
    case "message_start":
      tokens += writing
      writing = 0
    case "message_delta":
      guard let usage = event?["usage"] else { return }
      writing = Self.sum(usage, ["input_tokens", "cache_creation_input_tokens", "output_tokens"])
      news.events.append(.tokens(tokens + writing))
    default: break
    }
  }

  /// The program's own total for the conversation, at the end. It lacks the runs that were stopped, so it only adds.
  private mutating func settle(_ models: JSONValue?, _ news: inout News) {
    let total = (models?.object ?? [:]).values.reduce(0) {
      $0 + Self.sum($1, ["inputTokens", "cacheCreationInputTokens", "outputTokens"])
    }
    guard total > tokens + writing else { return }
    (tokens, writing) = (total, 0)
    news.events.append(.tokens(total))
  }

  private static func sum(_ usage: JSONValue, _ names: [String]) -> Int {
    names.reduce(0) { $0 + (usage[$1]?.number.flatMap { Int(exactly: $0.rounded()) } ?? 0) }
  }

  /// What it says between its steps. Newer models send that as a `thinking` part: the CLI asks them for updates there, not
  /// for what they think.
  private func note(_ part: JSONValue, _ news: inout News) {
    let kind = part["type"]?.string
    guard let kind, kind == "text" || kind == "thinking" else { return }
    news.events += AgentWorkEvent.said(part[kind]?.string)
  }

  private mutating func act(_ part: JSONValue, _ news: inout News) {
    if part["type"]?.string == "tool_result", let id = part["tool_use_id"]?.string {
      news.events += acts.ends(id, isDone: part["is_error"]?.bool != true)
    }
    guard part["type"]?.string == "tool_use", let id = part["id"]?.string else { return }
    let path = part["input"]?["file_path"]?.string ?? ""
    let act: AgentAct? =
      switch part["name"]?.string {
      case "Write", "Edit": .write(path)
      case "Read": .read(path)
      case "Bash": part["input"]?["description"]?.string.flatMap { $0.isEmpty ? nil : .runs($0) } ?? .run
      case "WebSearch": .searchWeb
      case "WebFetch": .readPage
      default: nil
      }
    if let act { news.events += acts.begins(id, act) }
  }

  private mutating func step(_ part: JSONValue, result: JSONValue?) {
    let input = part["input"]
    switch (part["type"]?.string, part["name"]?.string) {
    case ("tool_use", "TaskCreate"):
      guard let call = part["id"]?.string, let name = input?["subject"]?.string else { return }
      making[call] = AgentStep(id: "", name: name, doing: input?["activeForm"]?.string)
    case ("tool_use", "TaskUpdate"):
      guard let id = input?["taskId"]?.string, let index = steps.firstIndex(where: { $0.id == id }) else { return }
      if let name = input?["subject"]?.string { steps[index].name = name }
      if let doing = input?["activeForm"]?.string { steps[index].doing = doing }
      let status = input?["status"]?.string
      if let state = Self.state(status) { steps[index].state = state }
      if status == "deleted" { steps.remove(at: index) }
    case ("tool_result", _):
      if let all = result?["tasks"]?.array { return follow(all) }
      guard let call = part["tool_use_id"]?.string, var step = making.removeValue(forKey: call),
        let id = result?["task"]?["id"]?.string
      else { return }
      step.id = id
      steps.append(step)
    default: break
    }
  }

  /// Its whole list, as it reads it itself. After Sosia quit that is where the names of its steps come from (plan 87). What
  /// was done before Sosia followed it isn't part of this job.
  private mutating func follow(_ all: [JSONValue]) {
    for one in all {
      guard let id = one["id"]?.string, let name = one["subject"]?.string, let state = Self.state(one["status"]?.string)
      else { continue }
      if let index = steps.firstIndex(where: { $0.id == id }) {
        steps[index].state = state
      } else if state != .done {
        steps.append(AgentStep(id: id, name: name, state: state))
      }
    }
  }

  private static func state(_ status: String?) -> AgentStep.State? {
    switch status {
    case "pending": .waiting
    case "in_progress": .doing
    case "completed": .done
    default: nil
    }
  }

  private func ask(_ id: String, _ request: JSONValue, _ news: inout News) {
    guard request["subtype"]?.string == "can_use_tool", let tool = request["tool_name"]?.string,
      let input = request["input"]
    else {
      news.refused = id
      return
    }
    news.asked = (id, input)
    if tool == "AskUserQuestion" {
      let questions = (input["questions"]?.array ?? []).compactMap { one -> AgentQuestion? in
        guard let words = one["question"]?.string else { return nil }
        return AgentQuestion(words, choices: (one["options"]?.array ?? []).compactMap { $0["label"]?.string })
      }
      news.events.append(.asks(id: id, questions))
    } else {
      news.events.append(.wants(id: id, Self.words(tool, input)))
    }
  }

  /// What it wants to do, whole: the command itself, or the tool with all it was given. A command that comes with more than
  /// the ordinary shows that too.
  static func words(_ tool: String, _ input: JSONValue) -> String {
    if tool == "Bash", let command = input["command"]?.string,
      Set(input.object?.keys.map { $0 } ?? []).isSubset(of: ["command", "description", "timeout"])
    {
      return command
    }
    return "\(tool) \(input.line)"
  }
}

extension ClaudeCli {
  /// The tools a job has. Its question and its list of steps come only when they are named.
  static let jobTools = [
    "Bash", "Read", "Edit", "Write", "WebSearch", "WebFetch", "AskUserQuestion", "TaskCreate", "TaskUpdate", "TaskList",
  ]

  /// A job's flags. The owner's own settings and `CLAUDE.md` load, as in their own sessions; their connectors don't
  /// (`--strict-mcp-config`): a job that builds something has no need of their mail. What its auto mode doesn't settle
  /// comes to Sosia (`--permission-prompt-tool stdio`), for the owner's click.
  static func jobArguments(
    session: UUID, name: String, resuming: Bool, origin: ProjectOrigin = .new
  ) -> [String] {
    let id = session.uuidString.lowercased()
    return [
      "-p",
      "--input-format", "stream-json",
      "--output-format", "stream-json",
      "--verbose",
      // For the count of tokens as it goes.
      "--include-partial-messages",
      "--permission-mode", "auto",
      "--permission-prompts", "host",
      "--permission-prompt-tool", "stdio",
      "--strict-mcp-config",
      "--tools", jobTools.joined(separator: ","),
      "--append-system-prompt", jobBrief(origin),
    ] + (resuming ? ["--resume", id] : ["--session-id", id, "--name", name])
  }

  static func jobBrief(_ origin: ProjectOrigin) -> String {
    """
    \(JobBrief.opening)\(JobBrief.about(origin))
    - First list the steps with TaskCreate: three to eight, each a few plain words. Keep their state right with TaskUpdate.
    - Ask only what you can't decide yourself, with AskUserQuestion: one short question, two to four short answers.
    \(JobBrief.commits(origin))
    \(JobBrief.closing)
    """
  }

  /// The brain's variables, with the `PATH` of the owner's own shell: an app opened from Finder has none of their tools.
  static func jobEnvironment(parent: [String: String], cli: String, path: String?) -> [String: String] {
    var parent = parent
    if let path { parent["PATH"] = path }
    return environment(parent: parent, cli: cli)
  }
}

extension PlanWords {
  static let jobEnded = "Claude Code stopped before it had finished."
  static let jobDeclined = "Claude wouldn't do that."

  static func jobFailure(code: String?, usage: PlanUsage?) -> String {
    let known = ["authentication_failed", "rate_limit", "billing_error"].contains(code ?? "")
    return known || usage?.status == .rejected ? failure(code: code, usage: usage) : jobEnded
  }
}
