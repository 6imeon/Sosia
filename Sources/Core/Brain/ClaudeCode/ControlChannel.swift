import Foundation

/// The frames Sosia writes to `claude -p --input-format stream-json`, and the sorting of what it reads back
/// (docs/research/claude-code-brain.md §2). Pure, so it can be tested without a process.
enum ControlChannel {
  /// One line read from the CLI.
  enum Incoming: Equatable {
    /// The answer to a control request Sosia made.
    case response(requestID: String, success: Bool, payload: JSONValue)
    /// A control request the CLI makes of Sosia, such as `mcp_message`.
    case request(requestID: String, request: JSONValue)
    /// The CLI gave up on a request it made (for example a tool call after an interrupt).
    case cancel(requestID: String)
    /// Reply text, from a `text_delta`.
    case words(String)
    /// The model began a new response (`message_start`): the tool calls from here on are a new batch.
    case responseStarted(RoundUsage)
    /// A part of the response began that isn't thinking: words, or a tool call.
    case partStarted(call: StartedCall?)
    /// What the response has used so far, near its end.
    case responseUsage(RoundUsage)
    case responseEnded
    /// The plan's usage, from a `rate_limit_event`.
    case usage(PlanUsage)
    /// A `system/api_retry`: the API failed for a moment and the CLI is trying again.
    case retrying(attempt: Int)
    /// A `system/compact_boundary`: the CLI has made the conversation shorter, so the model no longer has all of it.
    case madeShorter
    /// The error code on an `assistant` message, such as `authentication_failed` or `rate_limit`.
    case assistantError(code: String)
    /// The end of a turn.
    case result(TurnResult)
    /// Anything Sosia doesn't act on: other `system` messages, other stream events, whole `assistant` messages.
    case other
  }

  /// What a `result` line says about how the turn ended.
  struct TurnResult: Equatable {
    /// Cut short by an interrupt (`terminal_reason: aborted_streaming`).
    var aborted = false
    /// The model declined (`stop_reason: refusal`).
    var refused = false
    var isError = false
    /// The API's HTTP status, when an API call failed.
    var apiStatus: Int?
    /// The uuids of the user messages the turn read, its own and any folded in at a tool boundary
    /// (`user_message_uuids`). Nil from a CLI that doesn't say.
    var consumed: [String]?
  }

  /// The tokens an event names. `input` is all the model read: new, cached and written to the cache.
  struct RoundUsage: Equatable, Sendable {
    var input: Int?
    var cached: Int?
    var output: Int?

    init(input: Int? = nil, cached: Int? = nil, output: Int? = nil) {
      self.input = input
      self.cached = cached
      self.output = output
    }

    init(_ json: JSONValue?) {
      func count(_ name: String) -> Int? { json?[name]?.number.map { Int($0) } }
      cached = count("cache_read_input_tokens")
      input = count("input_tokens").map { $0 + (cached ?? 0) + (count("cache_creation_input_tokens") ?? 0) }
      output = count("output_tokens")
    }
  }

  /// A tool call the model has begun to write, by Sosia's own name for the tool.
  struct StartedCall: Sendable, Equatable {
    var id: String
    var name: String
  }

  static func classify(_ line: String) -> Incoming? {
    guard let json = JSONValue.parse(line), let type = json["type"]?.string else { return nil }
    switch type {
    case "control_response":
      guard let response = json["response"], let id = response["request_id"]?.string else { return nil }
      return .response(
        requestID: id, success: response["subtype"]?.string == "success",
        payload: response["response"] ?? response["error"] ?? .null)
    case "control_request":
      guard let id = json["request_id"]?.string, let request = json["request"] else { return nil }
      return .request(requestID: id, request: request)
    case "control_cancel_request":
      guard let id = json["request_id"]?.string else { return nil }
      return .cancel(requestID: id)
    case "stream_event":
      let event = json["event"]
      switch event?["type"]?.string {
      case "message_start": return .responseStarted(RoundUsage(event?["message"]?["usage"]))
      case "message_delta": return .responseUsage(RoundUsage(event?["usage"]))
      case "message_stop": return .responseEnded
      case "content_block_start":
        let kind = event?["content_block"]?["type"]?.string
        guard kind == "tool_use" else { return kind == "text" ? .partStarted(call: nil) : .other }
        let block = event?["content_block"]
        let name = (block?["name"]?.string ?? "").replacing("mcp__\(ClaudeCli.serverName)__", with: "")
        return .partStarted(call: StartedCall(id: block?["id"]?.string ?? "", name: name))
      default: break
      }
      guard event?["type"]?.string == "content_block_delta", let delta = event?["delta"],
        delta["type"]?.string == "text_delta", let text = delta["text"]?.string
      else { return .other }
      return .words(text)
    case "system":
      switch json["subtype"]?.string {
      case "api_retry": return .retrying(attempt: json["attempt"]?.number.map { Int($0) } ?? 1)
      case "compact_boundary", "microcompact_boundary": return .madeShorter
      default: return .other
      }
    case "rate_limit_event":
      return PlanUsage(event: json).map(Incoming.usage) ?? .other
    case "assistant":
      guard let code = json["error"]?.string ?? json["message"]?["error"]?.string else { return .other }
      return .assistantError(code: code)
    case "result":
      return .result(
        TurnResult(
          aborted: json["terminal_reason"]?.string == "aborted_streaming",
          refused: json["stop_reason"]?.string == "refusal", isError: json["is_error"]?.bool == true,
          apiStatus: json["api_error_status"]?.number.map { Int($0) },
          consumed: json["user_message_uuids"]?.array?.compactMap { $0.string?.lowercased() }))
    default:
      return .other
    }
  }

  /// A control request from Sosia, such as `initialize` or `interrupt`.
  static func request(id: String, subtype: String, fields: [String: JSONValue] = [:]) -> String {
    var request = fields
    request["subtype"] = .string(subtype)
    return JSONValue.object(["type": "control_request", "request_id": .string(id), "request": .object(request)]).line
  }

  /// Sosia's answer to a control request the CLI made.
  static func success(id: String, response: JSONValue) -> String {
    JSONValue.object([
      "type": "control_response",
      "response": ["subtype": "success", "request_id": .string(id), "response": response],
    ]).line
  }

  static func error(id: String, message: String) -> String {
    JSONValue.object([
      "type": "control_response",
      "response": ["subtype": "error", "request_id": .string(id), "error": .string(message)],
    ]).line
  }

  /// A user message's uuid as the CLI writes it, and lists it in `user_message_uuids`.
  static func wireID(_ id: UUID) -> String {
    id.uuidString.lowercased()
  }

  /// A user turn. A note goes first, in brackets, so the model can tell Sosia's words from the user's; images go
  /// before the text. A steer is `priority: "next"`: written while a turn runs, the CLI folds it into that turn at
  /// its next tool boundary (docs/research/steering-checklist-pace.md §2.2).
  static func userFrame(_ input: TurnInput, steer: Bool = false) -> String {
    let text = input.textWithNote
    let content: JSONValue
    if input.images.isEmpty {
      content = .string(text)
    } else {
      let images: [JSONValue] = input.images.map { image in
        [
          "type": "image",
          "source": [
            "type": "base64", "media_type": .string(image.mimeType),
            "data": .string(image.data.base64EncodedString()),
          ],
        ]
      }
      content = .array(images + [["type": "text", "text": .string(text)]])
    }
    var frame: [String: JSONValue] = [
      "type": "user",
      "uuid": .string(wireID(input.id)),
      "session_id": "default",
      "parent_tool_use_id": .null,
      // No `/` or `@` expansion: what the user said is never read as a command or a file path (research §2.1).
      "client_composed": true,
      "message": ["role": "user", "content": content],
    ]
    if steer { frame["priority"] = "next" }
    return JSONValue.object(frame).line
  }
}
