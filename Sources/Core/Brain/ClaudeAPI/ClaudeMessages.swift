import Foundation

/// Path B: the Claude Messages API, with Claude's computer toolset beside Sosia's own tools (SPEC §7.1, §7.4;
/// docs/research/claude-api-brain.md).
typealias ClaudeAPIBrain = APIBrain<ClaudeMessages>

extension APIBrain where Format == ClaudeMessages {
  init(
    configuration: ClaudeMessages.Configuration = .init(), host: any ToolHost, systemPrompt: String,
    key: @escaping KeySource, transport: any APITransport = MessagesRequest.transport
  ) {
    self.init(
      format: ClaudeMessages(configuration: configuration, tools: host.tools, system: systemPrompt), host: host,
      key: key, transport: transport)
  }
}

/// The Messages API's requests, conversation and errors.
struct ClaudeMessages: APIFormat {
  struct Configuration: Sendable {
    var model: String
    /// Nil for a model with no effort setting (research model-list.md §2).
    var effort: String?
    var fast: Bool
    var maxTokens: Int
    /// Model requests in one turn, tool rounds included, before Sosia stops and asks.
    var maxRounds: Int
    /// The limit once a turn has waited for the user (plan 26): a taught task takes a wait, a look and a move a step.
    var waitingRounds: Int
    /// Tools that wait for the user.
    var waitTools: Set<String>
    /// The waits before each retry, when the API doesn't say how long. Their count is the number of retries.
    var retryDelays: [Duration]
    /// Sosia's own tools kept even though the computer toolset stands in for them: a background task's `type`
    /// carries the owner's words, which the toolset's `type` can't (plan 30).
    var keptTools: Set<String> = []
    /// Claude's computer toolset. Off for research and flight prices, which have no screen.
    var computerUse = true
    /// The API's web search and web fetch server tools, for research (plan 32), or search alone for flight prices
    /// (plan 60).
    var webTools = WebTools.none

    init(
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

  private let configuration: Configuration
  private let hostTools: [ToolSpec]
  private let system: String
  /// What the requests carry for the current fit: built once for each, so they are the same bytes on every request
  /// and stay cached (research §6).
  private struct Parts {
    var tools: [JSONValue]
    /// Sosia's own tools among them.
    var toolNames: Set<String>
    var system: String
  }

  private var parts: Parts
  private var history = History()
  /// How much of the request this model takes (plan 42).
  var fit: RequestFit {
    didSet { parts = Self.parts(configuration: configuration, tools: hostTools, system: system, fit: fit) }
  }

  init(configuration: Configuration, tools: [ToolSpec], system: String) {
    self.configuration = configuration
    self.hostTools = tools
    self.system = system
    fit = RequestFit.start(for: configuration.model)
    parts = Self.parts(configuration: configuration, tools: tools, system: system, fit: fit)
  }

  var maker: String { ClaudeCli.maker }
  var limits: APILimits {
    APILimits(
      rounds: configuration.maxRounds, waitingRounds: configuration.waitingRounds, waitTools: configuration.waitTools,
      retryDelays: configuration.retryDelays)
  }
  var spoken: APISpoken {
    APISpoken(noKey: MessagesWords.noKey, lost: MessagesWords.lost, closed: MessagesWords.closed)
  }
  /// Claude takes the declined message again, joined to the next.
  var dropsWhatWasRefused: Bool { false }
  var modelProblem: String? { ClaudeCli.isFullModelID(configuration.model) ? nil : PlanWords.notAModelID }
  var toolNames: Set<String> { parts.toolNames }
  func remember(_ fit: RequestFit) { RequestFit.record(fit, for: configuration.model) }

  /// The tools entry, the names of Sosia's own tools in it, and the system prompt. A plain request has no computer
  /// toolset, so Sosia's own tools stand in, and the prompt says so.
  private static func parts(
    configuration: Configuration, tools hostTools: [ToolSpec], system: String, fit: RequestFit
  ) -> Parts {
    let computerUse = configuration.computerUse && !fit.isPlain
    let tools = MessagesRequest.tools(
      hostTools, keeping: configuration.keptTools, computerUse: computerUse, webTools: configuration.webTools)
    let names = Set(hostTools.map(\.name)).subtracting(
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
  /// Sosia's `type`; or a research session's `research` (plan 32), whose addition names the server's web tools. A search
  /// for prices or a check of a video needs none.
  static func bundledSystemPrompt(named prompt: String = "system") throws -> String {
    let addition: String? =
      switch prompt {
      case "task": "task-api"
      case "research": "research-api"
      case BrainPurpose.fares.rawValue, BrainPurpose.watching.rawValue: nil
      default: "system-api"
      }
    guard let addition else { return try BrainFolder.bundledPrompt(named: prompt) }
    guard let url = Bundle.module.url(forResource: addition, withExtension: "md") else {
      throw BrainFailure("The brain's system prompt is missing from the app.")
    }
    return try BrainFolder.bundledPrompt(named: prompt) + "\n" + String(contentsOf: url, encoding: .utf8)
  }

  // MARK: - The conversation

  mutating func add(answers: [JSONValue], inputs: [TurnInput]) {
    history.appendUser(answers + inputs.flatMap { History.userTurn($0, owed: []) })
  }

  mutating func add(reply: [JSONValue]) { history.appendAssistant(reply) }

  mutating func forget() { history = History() }

  func body() -> Data {
    Data(
      MessagesRequest.body(
        settings: .init(
          model: configuration.model, effort: configuration.effort, fast: configuration.fast && fit.sendsSpeed,
          maxTokens: configuration.maxTokens, plain: fit.isPlain),
        system: parts.system, tools: parts.tools, messages: history.messages
      ).line.utf8)
  }

  func reader(wordsNeedSpace: Bool) -> ResponseReader { ResponseReader(wordsNeedSpace: wordsNeedSpace) }

  // MARK: - Tool results

  /// A computer action that didn't go through is marked as an error, so the model knows the batch stopped there
  /// (research §4.2).
  func answer(_ use: ToolUse, _ result: ToolResult) -> JSONValue {
    History.toolResult(
      id: use.id, toolset: use.toolset, content: result.content,
      isError: result.isError || (use.isComputer && result.endsBatch))
  }

  func skipped(_ use: ToolUse) -> JSONValue {
    use.isComputer ? History.notExecuted(id: use.id, toolset: use.toolset) : answer(use, .skipped)
  }

  func notRun(_ use: ToolUse, _ words: String) -> JSONValue {
    History.toolResult(id: use.id, toolset: use.toolset, content: [.text(words)], isError: true)
  }

  func answer(_ answer: JSONValue, showing shot: ToolResult) -> JSONValue? {
    let content = answer["content"]?.array ?? []
    guard case .object(var block) = answer, !content.contains(where: { $0["type"] == "image" }) else { return nil }
    let images = shot.content.filter { if case .image = $0 { true } else { false } }
    block["content"] = .array(content + images.map(History.contentBlock))
    return .object(block)
  }

  // MARK: - Errors

  func verdict(status: Int, _ error: APIErrorType?, fit sent: RequestFit, answered: Bool) -> APIVerdict<RequestFit> {
    if status == 400, error?.type == "invalid_request_error", !answered, let next = sent.next(fast: configuration.fast)
    {
      return .stepDown(next)
    }
    let words = MessagesWords.failure(status: status)
    return [408, 429, 500, 502, 503, 504, 529].contains(status) ? .retry(words) : .fail(words)
  }

  func verdict(inReply error: APIErrorType) -> APIVerdict<RequestFit> {
    ["overloaded_error", "api_error"].contains(error.type)
      ? .retry(MessagesWords.busy) : .fail(MessagesWords.failure(type: error.type))
  }
}

/// Path B's failures, in plain words ready to speak.
enum MessagesWords {
  static let noKey =
    "There's no Claude API key yet. Add one in Sosia's settings, or switch back to Claude Code."
  static let keyRefused = "The Claude API key was refused. Check it in Sosia's settings."
  static let busy = "Claude is busy right now. Please try again in a moment."
  static let lost = "I lost the connection to Claude. Please say that again."
  static let closed = "Claude has been shut down."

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
