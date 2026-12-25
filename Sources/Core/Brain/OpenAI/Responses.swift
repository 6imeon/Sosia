import Foundation
import Synchronization

// OpenAI's Responses API (plan 49, docs/research/openai-and-any-model.md §6). Built from OpenAI's published API
// description; not yet tried with a key.

/// The Responses API's requests, conversation and errors.
struct Responses: APIFormat {
  struct Configuration: Sendable {
    var model: String
    /// Nil for a model with no effort setting.
    var effort: Effort?
    var fast = false
    /// Web search, for research and flight prices.
    var webSearch = false
    /// The reply and the thinking before it. OpenAI's guide asks for 25,000 at least.
    var maxTokens = 32_000
    var rounds = 25
    var retryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]
  }

  /// What the API refused beside the conversation. No list says which model takes which tier or effort, so a value it
  /// refuses by name is left out from then on. Another value is still tried.
  struct Fit: Sendable, Equatable {
    var refusedTier: String?
    var refusedEffort: Effort?
  }

  static let fastTier = "fast"

  static let maker = "OpenAI"
  static let url = URL(string: "https://api.openai.com/v1/responses")
  static let transport = URLSessionTransport(
    url: url, headers: ["content-type": "application/json", "accept": "text/event-stream"]
  ) { ("authorization", "Bearer \($0)") }

  /// The most searches and pages one research request may use.
  static let webUses = 20

  private let configuration: Configuration
  let toolNames: Set<String>
  /// The same on every request, so it stays cached.
  private let tools: [JSONValue]
  /// The system prompt goes first in the conversation: as `instructions` it would never be cached (research §6.1).
  private let system: JSONValue
  /// Append-only, and each reply goes back exactly as it came: a change to what came before drops the model's
  /// reasoning. So an old picture is never taken out.
  private var items: [JSONValue] = []
  var fit: Fit

  init(configuration: Configuration, tools: [ToolSpec], system: String) {
    self.configuration = configuration
    toolNames = Set(tools.map(\.name))
    self.tools =
      tools.map {
        [
          "type": "function", "name": .string($0.name), "description": .string($0.description),
          // Without `strict: false` the API rewrites the schema.
          "parameters": $0.inputSchema, "strict": false,
        ]
      } + (configuration.webSearch ? [["type": "web_search"]] : [])
    self.system = Self.message("developer", [["type": "input_text", "text": .string(system)]])
    fit = Self.start(for: configuration.model)
  }

  var maker: String { Self.maker }
  var limits: APILimits {
    APILimits(rounds: configuration.rounds, retryDelays: configuration.retryDelays)
  }
  var spoken: APISpoken {
    APISpoken(noKey: ResponsesWords.noKey, lost: ResponsesWords.lost, closed: ResponsesWords.closed)
  }
  /// OpenAI's guide says not to send again what its policies stopped, a picture in a tool's answer included.
  var dropsWhatWasRefused: Bool { true }
  var modelProblem: String? { configuration.model.isEmpty ? ResponsesWords.noSuchModel : nil }

  /// What each model last answered with, while Sosia runs.
  private static let answeredWith = Mutex<[String: Fit]>([:])

  static func start(for model: String) -> Fit { answeredWith.withLock { $0[model] } ?? Fit() }
  func remember(_ fit: Fit) { Self.answeredWith.withLock { $0[configuration.model] = fit } }

  // MARK: - The conversation

  mutating func add(answers: [JSONValue], inputs: [TurnInput]) {
    items += answers
    items += inputs.map { input in
      Self.message(
        "user",
        input.images.map { Self.picture($0.data, $0.mimeType) } + [
          ["type": "input_text", "text": .string(input.textWithNote)]
        ])
    }
  }

  mutating func add(reply: [JSONValue]) { items += reply }

  mutating func forget() { items = [] }

  private static func message(_ role: String, _ content: [JSONValue]) -> JSONValue {
    ["type": "message", "role": .string(role), "content": .array(content)]
  }

  /// `auto` keeps a picture of Sosia's size as it is on every model in OpenAI's table of sizes, so its pixels are
  /// Sosia's coordinates. The newest models aren't in the table yet.
  private static func picture(_ data: Data, _ type: String) -> JSONValue {
    [
      "type": "input_image", "detail": "auto",
      "image_url": .string("data:\(type);base64,\(data.base64EncodedString())"),
    ]
  }

  func body() -> Data {
    var body: [String: JSONValue] = [
      "model": .string(configuration.model), "stream": true,
      // Nothing is left on their servers to look up later, so Sosia sends the whole conversation each time.
      "store": false, "input": .array([system] + items), "tools": .array(tools),
      "max_output_tokens": .number(Double(configuration.maxTokens)),
    ]
    if let effort = effort(at: fit) { body["reasoning"] = ["effort": .string(effort.rawValue)] }
    if let tier = tier(at: fit) { body["service_tier"] = .string(tier) }
    if configuration.webSearch { body["max_tool_calls"] = .number(Double(Self.webUses)) }
    return Data(JSONValue.object(body).line.utf8)
  }

  private func effort(at fit: Fit) -> Effort? {
    configuration.effort == fit.refusedEffort ? nil : configuration.effort
  }

  /// Said even when it isn't fast: left out, the owner's OpenAI project chooses, and that may be the dearer one.
  private func tier(at fit: Fit) -> String? {
    let tier = configuration.fast ? Self.fastTier : "default"
    return tier == fit.refusedTier ? nil : tier
  }

  func reader(wordsNeedSpace: Bool) -> ResponsesReader { ResponsesReader(wordsNeedSpace: wordsNeedSpace) }

  // MARK: - Tool results

  func answer(_ use: ToolUse, _ result: ToolResult) -> JSONValue {
    var output: [JSONValue] = result.content.map { content in
      switch content {
      case .text(let text): ["type": "input_text", "text": .string(text)]
      case .image(let data, let type): Self.picture(data, type)
      }
    }
    // There is no field for "it failed", so the words say it.
    if result.isError { output.insert(["type": "input_text", "text": "This call failed."], at: 0) }
    return ["type": "function_call_output", "call_id": .string(use.id), "output": .array(output)]
  }

  func skipped(_ use: ToolUse) -> JSONValue { answer(use, .skipped) }
  func notRun(_ use: ToolUse, _ words: String) -> JSONValue { answer(use, .notDone(words)) }

  // MARK: - Errors

  func verdict(status: Int, _ error: APIErrorType?, fit sent: Fit, answered: Bool) -> APIVerdict<Fit> {
    if status == 400, !answered, let next = less(than: sent, refused: error?.param) { return .stepDown(next) }
    if let error, let known = Self.known(error) { return known }
    switch status {
    case 401: return .fail(ResponsesWords.keyRefused)
    case 403: return .fail(ResponsesWords.notAllowed)
    case 404: return .fail(ResponsesWords.noSuchModel)
    case 429: return .retry(ResponsesWords.tooFast)
    case 408, 500, 502, 503, 504: return .retry(ResponsesWords.busy)
    default: return .startAfresh(ResponsesWords.notTaken)
    }
  }

  func verdict(inReply error: APIErrorType) -> APIVerdict<Fit> {
    Self.known(error) ?? .startAfresh(ResponsesWords.notTaken)
  }

  /// The request without the value the API named, if it was in it.
  private func less(than sent: Fit, refused param: String?) -> Fit? {
    guard let param else { return nil }
    var next = sent
    if param.hasPrefix("service_tier"), let tier = tier(at: sent) { next.refusedTier = tier }
    if param.hasPrefix("reasoning"), let effort = effort(at: sent) { next.refusedEffort = effort }
    return next == sent ? nil : next
  }

  /// An error whose code or type says enough, whatever its status.
  private static func known(_ error: APIErrorType) -> APIVerdict<Fit>? {
    let names = [error.code, error.type].compactMap { $0 }
    func any(_ known: String...) -> Bool { names.contains(where: known.contains) }
    // Waiting doesn't help with money.
    if any(
      "insufficient_quota", "credit_balance_exhausted", "organization_spend_limit_exceeded",
      "project_spend_limit_exceeded", "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded",
      "billing_not_active")
    {
      return .fail(ResponsesWords.spent)
    }
    if any("context_length_exceeded") { return .startAfresh(ResponsesWords.tooLong) }
    if any("model_not_found") { return .fail(ResponsesWords.noSuchModel) }
    if any("invalid_api_key", "authentication_error") { return .fail(ResponsesWords.keyRefused) }
    if any(
      "bio_policy", "cyber_policy", "misalignment_policy_violation", "content_policy_violation",
      "image_content_policy_violation")
    {
      return .refused
    }
    // Either a policy or a plain fault in the request. Only the message says which, and Sosia never reads that.
    if any("invalid_prompt") { return .startAfresh(ResponsesWords.notTaken) }
    if any("rate_limit_exceeded", "slow_down", "rate_limit_error") { return .retry(ResponsesWords.tooFast) }
    if any("server_error", "server_is_overloaded", "service_unavailable_error") { return .retry(ResponsesWords.busy) }
    return nil
  }
}

/// The key's failures, in plain words ready to speak.
enum ResponsesWords {
  static let noKey = "There's no OpenAI API key yet. Add one in Sosia's settings, or choose another model there."
  static let keyRefused = "The OpenAI API key was refused. Check it in Sosia's settings."
  static let notAllowed = "The OpenAI API key isn't allowed to do that. Check its permissions with OpenAI."
  static let noSuchModel = "Your OpenAI key doesn't have that model. Choose another in Settings."
  static let spent = "The OpenAI account is out of credit, or has reached its spending limit."
  static let tooFast = "OpenAI's rate limit was reached. Please try again in a minute."
  static let busy = "OpenAI is busy right now. Please try again in a moment."
  static let lost = "I lost the connection to OpenAI. Please say that again."
  static let closed = "OpenAI has been shut down."
  static let notTaken = "OpenAI couldn't take that, so I'll start our conversation afresh. Please say that again."
  static let tooLong = "This conversation got too long for OpenAI, so I'll start it afresh. Please say that again."
}
