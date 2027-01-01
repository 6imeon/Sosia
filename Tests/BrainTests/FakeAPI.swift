import Foundation
import Synchronization

@testable import Brain

/// A scripted stand-in for a maker's API. Each post takes the next reply; with none left it hangs until
/// cancelled. Records every body and key it was sent.
final class FakeAPI: APITransport {
  enum Reply: Sendable {
    /// 200, with these lines, then the body ends.
    case ok([String])
    /// 200, with these lines, then the body stays open until cancelled.
    case hang([String])
    case status(Int, retryAfter: Duration? = nil, shouldRetry: Bool? = nil, body: String = "")
    /// The network fails before a reply starts.
    case offline
  }

  private struct State {
    var replies: [Reply]
    var bodies: [JSONValue] = []
    var keys: [String] = []
  }

  private let state: Mutex<State>

  init(_ replies: [Reply]) { state = Mutex(State(replies: replies)) }

  var bodies: [JSONValue] { state.withLock { $0.bodies } }
  var keys: [String] { state.withLock { $0.keys } }

  /// The messages of the request numbered `index` (from 0).
  func messages(_ index: Int) -> [JSONValue] {
    let bodies = self.bodies
    guard bodies.indices.contains(index) else { return [] }
    return bodies[index]["messages"]?.array ?? []
  }

  func post(_ body: Data, key: String) async throws -> APIResponse {
    let reply = state.withLock { state -> Reply? in
      state.bodies.append(JSONValue.parse(String(decoding: body, as: UTF8.self)) ?? .null)
      state.keys.append(key)
      return state.replies.isEmpty ? nil : state.replies.removeFirst()
    }
    switch reply {
    case .ok(let lines):
      return APIResponse(status: 200, lines: Self.stream(lines, end: true))
    case .hang(let lines):
      return APIResponse(status: 200, lines: Self.stream(lines, end: false))
    case .status(let status, let retryAfter, let shouldRetry, let body):
      return APIResponse(
        status: status, retryAfter: retryAfter, shouldRetry: shouldRetry, lines: Self.stream([body], end: true))
    case .offline:
      throw URLError(.notConnectedToInternet)
    case nil:
      return APIResponse(status: 200, lines: Self.stream([], end: false))
    }
  }

  private static func stream(_ lines: [String], end: Bool) -> AsyncThrowingStream<String, any Error> {
    let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
    for line in lines { continuation.yield(line) }
    if end { continuation.finish() }
    return stream
  }
}

/// Server-sent event lines, as the API streams them.
enum SSE {
  static func event(_ name: String, _ data: JSONValue) -> [String] {
    ["event: \(name)", "data: \(data.line)", ""]
  }

  static func start() -> [String] {
    event(
      "message_start",
      [
        "type": "message_start",
        "message": ["id": "msg_1", "role": "assistant", "usage": ["input_tokens": 10, "cache_read_input_tokens": 5]],
      ])
  }

  static func text(_ index: Int, _ parts: [String]) -> [String] {
    var lines = event(
      "content_block_start",
      ["type": "content_block_start", "index": .number(Double(index)), "content_block": ["type": "text", "text": ""]])
    for part in parts {
      lines += event(
        "content_block_delta",
        [
          "type": "content_block_delta", "index": .number(Double(index)),
          "delta": ["type": "text_delta", "text": .string(part)],
        ])
    }
    return lines + stop(index)
  }

  static func thinking(_ index: Int, _ text: String, signature: String = "sig") -> [String] {
    var lines = event(
      "content_block_start",
      [
        "type": "content_block_start", "index": .number(Double(index)),
        "content_block": ["type": "thinking", "thinking": "", "signature": ""],
      ])
    if !text.isEmpty {
      lines += event(
        "content_block_delta",
        [
          "type": "content_block_delta", "index": .number(Double(index)),
          "delta": ["type": "thinking_delta", "thinking": .string(text)],
        ])
    }
    lines += event(
      "content_block_delta",
      [
        "type": "content_block_delta", "index": .number(Double(index)),
        "delta": ["type": "signature_delta", "signature": .string(signature)],
      ])
    return lines + stop(index)
  }

  /// A tool call, its input streamed in two pieces.
  static func toolUse(_ index: Int, id: String, name: String, input: JSONValue, toolset: String? = nil) -> [String] {
    var block: [String: JSONValue] = ["type": "tool_use", "id": .string(id), "name": .string(name), "input": [:]]
    if let toolset { block["toolset_name"] = .string(toolset) }
    var lines = event(
      "content_block_start",
      ["type": "content_block_start", "index": .number(Double(index)), "content_block": .object(block)])
    let json = input.line
    let middle = json.index(json.startIndex, offsetBy: json.count / 2)
    for part in [String(json[..<middle]), String(json[middle...])] {
      lines += event(
        "content_block_delta",
        [
          "type": "content_block_delta", "index": .number(Double(index)),
          "delta": ["type": "input_json_delta", "partial_json": .string(part)],
        ])
    }
    return lines + stop(index)
  }

  static func stop(_ index: Int) -> [String] {
    event("content_block_stop", ["type": "content_block_stop", "index": .number(Double(index))])
  }

  static func end(_ reason: String) -> [String] {
    event(
      "message_delta",
      ["type": "message_delta", "delta": ["stop_reason": .string(reason)], "usage": ["output_tokens": 7]])
      + event("message_stop", ["type": "message_stop"])
  }

  static func error(_ type: String) -> [String] {
    event("error", ["type": "error", "error": ["type": .string(type), "message": "Overloaded"]])
  }

  /// A whole reply that says `words` and ends the turn.
  static func reply(_ words: String) -> [String] {
    start() + text(0, [words]) + end("end_turn")
  }
}

/// Sosia's tools as a host offers them, with answers chosen per test.
final class APITestHost: ToolHost {
  typealias Answer = @Sendable (ToolCall) async -> ToolResult

  private let answer: Answer
  private let calls = Mutex<[ToolCall]>([])
  private let losses = Mutex(0)
  /// How often a brain said that the conversation was lost.
  var lost: Int { losses.withLock { $0 } }
  func conversationLost() { losses.withLock { $0 += 1 } }

  init(answer: @escaping Answer = { _ in .text("done") }) { self.answer = answer }

  var tools: [ToolSpec] {
    ["ui_snapshot", "ui_act", "ask_confirm", "screenshot", "click", "type", "key", "scroll", "wait_for_user", "sketch"]
      .map {
        ToolSpec(name: $0, description: "The \($0) tool.")
      }
  }

  var received: [ToolCall] { calls.withLock { $0 } }

  func call(_ call: ToolCall) async -> ToolResult {
    calls.withLock { $0.append(call) }
    if call.name == "screenshot" {
      return ToolResult(content: [.image(Data([1, 2, 3]), mimeType: "image/png")])
    }
    return await answer(call)
  }

  func summary(for call: ToolCall) -> String { "Doing \(call.name)" }
}
