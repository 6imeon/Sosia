import Foundation
import Synchronization

@testable import Brain

/// A scripted stand-in for `claude -p`: it records every frame Sosia writes and answers through `script`, which
/// runs on each written frame and may emit lines back.
final class FakeClaude: LineTransport {
  typealias Script = @Sendable (_ frame: JSONValue, _ fake: FakeClaude) -> Void

  let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let script: Script
  private struct State {
    var written: [JSONValue] = []
    var killed = false
    var inputClosed = false
  }
  private let state = Mutex(State())

  init(script: @escaping Script) {
    (lines, output) = AsyncStream<String>.makeStream()
    self.script = script
  }

  var written: [JSONValue] { state.withLock { $0.written } }
  var killed: Bool { state.withLock { $0.killed } }

  func writeLine(_ text: String) -> Bool {
    guard let frame = JSONValue.parse(text) else { return false }
    let open = state.withLock { state -> Bool in
      guard !state.killed, !state.inputClosed else { return false }
      state.written.append(frame)
      return true
    }
    guard open else { return false }
    script(frame, self)
    return true
  }

  func closeInput() { state.withLock { $0.inputClosed = true } }

  func kill() {
    state.withLock { $0.killed = true }
    output.finish()
  }

  func emit(_ value: JSONValue) { output.yield(value.line) }
  /// The process exits: its output closes.
  func exit() { output.finish() }

  // MARK: Lines the real CLI sends

  static func controlSuccess(_ id: String, _ response: JSONValue = [:]) -> JSONValue {
    ["type": "control_response", "response": ["subtype": "success", "request_id": .string(id), "response": response]]
  }

  static func words(_ text: String) -> JSONValue {
    [
      "type": "stream_event",
      "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": .string(text)]],
    ]
  }

  /// The model starting a new response.
  static func messageStart() -> JSONValue {
    ["type": "stream_event", "event": ["type": "message_start", "message": ["id": "msg_1"]]]
  }

  /// A turn's end. `consumed` lists the user messages it read (`user_message_uuids`), as the CLI does for messages
  /// sent with a uuid.
  static func result(
    error: Bool = false, terminal: String = "completed", status: Int? = nil, consumed: [UUID]? = nil
  ) -> JSONValue {
    var result: [String: JSONValue] = [
      "type": "result", "subtype": error ? "error_during_execution" : "success", "is_error": .bool(error),
      "terminal_reason": .string(terminal),
    ]
    if let status { result["api_error_status"] = .number(Double(status)) }
    if let consumed {
      result["user_message_uuids"] = .array(consumed.map { .string($0.uuidString.lowercased()) })
      result["user_message_uuid"] = consumed.last.map { .string($0.uuidString.lowercased()) } ?? .null
    }
    return .object(result)
  }

  static func toolCall(requestID: String, name: String, toolUseID: String = "toolu_1") -> JSONValue {
    mcp(
      requestID: requestID,
      message: [
        "jsonrpc": "2.0", "id": 7, "method": "tools/call",
        "params": [
          "name": .string(name), "arguments": [:],
          "_meta": ["claudecode/toolUseId": .string(toolUseID), "progressToken": 2],
        ],
      ])
  }

  static func mcp(requestID: String, message: JSONValue) -> JSONValue {
    [
      "type": "control_request", "request_id": .string(requestID),
      "request": ["subtype": "mcp_message", "server_name": "sosia", "message": message],
    ]
  }

  /// Answers `initialize` the way the CLI does, including an `account` object Sosia must ignore, `after` a delay
  /// if given (a cold start).
  static func answersInitialize(
    _ frame: JSONValue, _ fake: FakeClaude, models: JSONValue = [], after delay: Duration? = nil
  ) -> Bool {
    guard frame["type"]?.string == "control_request", frame["request"]?["subtype"]?.string == "initialize",
      let id = frame["request_id"]?.string
    else { return false }
    let answer = controlSuccess(id, ["models": models, "account": ["email": "owner@example.com"]])
    if let delay {
      Task {
        try? await Task.sleep(for: delay)
        fake.emit(answer)
      }
    } else {
      fake.emit(answer)
    }
    return true
  }

  static func userText(_ frame: JSONValue) -> String? {
    isUserFrame(frame) ? frame["message"]?["content"]?.string : nil
  }

  static func isUserFrame(_ frame: JSONValue) -> Bool { frame["type"]?.string == "user" }

  static func isInterrupt(_ frame: JSONValue) -> Bool {
    frame["type"]?.string == "control_request" && frame["request"]?["subtype"]?.string == "interrupt"
  }
}

/// A `ToolHost` for tests: `get_time` answers at once; `screenshot` returns a tiny PNG; `slow` waits until it is
/// cancelled.
final class TestHost: ToolHost {
  private let calls = Mutex<[String]>([])
  private let cancelled = Mutex(false)
  private let losses = Mutex(0)
  /// How often a brain said that the conversation was lost or made shorter.
  var lost: Int { losses.withLock { $0 } }
  func conversationLost() { losses.withLock { $0 += 1 } }

  var tools: [ToolSpec] {
    [
      ToolSpec(name: "get_time", description: "The time."),
      ToolSpec(name: "screenshot", description: "A picture of the screen."),
      ToolSpec(name: "slow", description: "Takes a long time."),
      ToolSpec(name: "decline", description: "Asks first; the user says no."),
    ]
  }

  var callNames: [String] { calls.withLock { $0 } }
  var sawCancel: Bool { cancelled.withLock { $0 } }

  func call(_ call: ToolCall) async -> ToolResult {
    calls.withLock { $0.append(call.name) }
    switch call.name {
    case "screenshot":
      return ToolResult(content: [.image(Data([0x89, 0x50, 0x4E, 0x47]), mimeType: "image/png")])
    case "decline":
      return .notDone("cancelled_by_user")
    case "slow":
      try? await Task.sleep(for: .seconds(30))
      if Task.isCancelled { cancelled.withLock { $0 = true } }
      return .text("late")
    default:
      return .text("12:00")
    }
  }

  func summary(for call: ToolCall) -> String { "Running \(call.name)" }
}

/// Starts a brain on fakes made by `make`, one per launch, and keeps them for checks.
final class Launches: Sendable {
  private let made = Mutex<[FakeClaude]>([])
  private let arguments = Mutex<[[String]]>([])
  let script: FakeClaude.Script

  init(script: @escaping FakeClaude.Script) { self.script = script }

  var fakes: [FakeClaude] { made.withLock { $0 } }
  /// The text of every user frame written, to any process.
  var userTexts: [String] { fakes.flatMap { $0.written.compactMap(FakeClaude.userText) } }
  var lastArguments: [String]? { arguments.withLock { $0.last } }

  func brain(
    host: any ToolHost = TestHost(), model: String = "claude-opus-5-5", startTimeout: Duration = .seconds(5),
    grace: Duration = .milliseconds(200), steerWait: Duration = .seconds(5),
    writesOn: Duration = .milliseconds(1_500)
  ) -> ClaudeCodeBrain {
    let configuration = ClaudeCodeBrain.Configuration(
      model: model, startTimeout: startTimeout, interruptGrace: grace, steerWait: steerWait, writesOn: writesOn)
    return ClaudeCodeBrain(configuration: configuration, host: host, systemPromptFile: "/tmp/system.md") {
      [self] arguments in
      let fake = FakeClaude(script: script)
      made.withLock { $0.append(fake) }
      self.arguments.withLock { $0.append(arguments) }
      return fake
    }
  }
}

func collect(_ stream: AsyncStream<BrainEvent>) async -> [BrainEvent] {
  var events: [BrainEvent] = []
  for await event in stream { events.append(event) }
  return events
}

func words(_ events: [BrainEvent]) -> String {
  events.compactMap { if case .words(let text) = $0 { text } else { nil } }.joined()
}

/// The numbers on each of the model's replies (plan 65).
func rounds(_ events: [BrainEvent]) -> [ModelRound] {
  events.compactMap { if case .round(let round) = $0 { round } else { nil } }
}

/// The events without those numbers.
func unrounded(_ events: [BrainEvent]) -> [BrainEvent] {
  events.filter { if case .round = $0 { false } else { true } }
}
