import Foundation
import Synchronization

@testable import Brain

/// A scripted stand-in for `codex app-server`. It answers the opening as the real one does; `script` sees every
/// message after that.
final class FakeCodex: LineTransport {
  typealias Script = @Sendable (_ message: JSONValue, _ fake: FakeCodex) -> Void

  /// How the opening goes.
  struct Opening: Sendable {
    var account: JSONValue = ["type": "chatgpt", "email": "owner@example.com", "planType": "go"]
    var isolated: JSONValue = true
    var threadError: String?
    var mcpTools: JSONValue = [:]
    /// The answer to `config/read`.
    var settings: JSONValue = ["config": ["mcp_servers": [:]]]
    /// The conversation's number.
    var thread = "t1"
    /// The fence it says it is behind.
    var sandbox: JSONValue = ["type": "workspaceWrite", "networkAccess": false, "writableRoots": []]
    /// Never answered.
    var silent: String?
  }

  let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let opening: Opening
  private let script: Script
  private let state = Mutex((written: [JSONValue](), killed: false))

  init(_ opening: Opening = Opening(), script: @escaping Script = { _, _ in }) {
    (lines, output) = AsyncStream<String>.makeStream()
    self.opening = opening
    self.script = script
  }

  var written: [JSONValue] { state.withLock { $0.written } }
  var killed: Bool { state.withLock { $0.killed } }
  func sent(_ method: String) -> [JSONValue] {
    written.filter { $0["method"]?.string == method }.compactMap { $0["params"] }
  }

  /// Sosia's answers to Codex's own requests, by id.
  func answer(to id: String) -> JSONValue? {
    written.first { $0["method"] == nil && $0["id"]?.string == id }
  }

  func writeLine(_ text: String) -> Bool {
    guard let message = JSONValue.parse(text) else { return false }
    let open = state.withLock { state in
      guard !state.killed else { return false }
      state.written.append(message)
      return true
    }
    guard open else { return false }
    if let silent = opening.silent, message["method"]?.string == silent {
      script(message, self)
      return true
    }
    switch message["method"]?.string {
    case "initialize": reply(message, ["userAgent": "sosia/0.180.0-alpha.5.1 (Mac OS 26; arm64)"])
    case "account/read": reply(message, ["account": opening.account, "requiresOpenaiAuth": true])
    case "thread/start":
      if let error = opening.threadError {
        emit(["id": message["id"] ?? .null, "error": ["code": -32_600, "message": .string(error)]])
      } else {
        reply(
          message,
          [
            "thread": ["id": .string(opening.thread)], "isolatedDynamicTools": opening.isolated,
            "sandbox": opening.sandbox,
          ])
      }
    case "mcpServerStatus/list": reply(message, ["data": [["name": "extra", "tools": opening.mcpTools]]])
    case "config/read": reply(message, opening.settings)
    default: script(message, self)
    }
    return true
  }

  func closeInput() {}

  func kill() {
    state.withLock { $0.killed = true }
    output.finish()
  }

  func emit(_ value: JSONValue) { output.yield(value.line) }
  func exit() { output.finish() }

  func reply(_ message: JSONValue, _ result: JSONValue) { emit(["id": message["id"] ?? .null, "result": result]) }

  func notice(_ method: String, _ params: [String: JSONValue]) {
    var params = params
    params["threadId"] = .string(opening.thread)
    emit(["method": .string(method), "params": .object(params)])
  }

  // MARK: What the real program sends

  /// Answers `turn/start` and says the turn has begun. Its id: "turn-1", "turn-2"…
  @discardableResult
  func begins(_ message: JSONValue) -> String? {
    guard message["method"]?.string == "turn/start" else { return nil }
    let id = "turn-\(sent("turn/start").count)"
    reply(message, ["turn": ["id": .string(id)]])
    notice("turn/started", ["turn": ["id": .string(id)]])
    return id
  }

  func words(_ text: String, turn: String, message: String = "m1") {
    notice("item/agentMessage/delta", ["turnId": .string(turn), "itemId": .string(message), "delta": .string(text)])
  }

  func toolCall(_ id: String, _ name: String, turn: String) {
    notice("item/started", ["turnId": .string(turn), "item": ["type": "dynamicToolCall", "tool": .string(name)]])
    emit([
      "id": .string(id), "method": "item/tool/call",
      "params": [
        "threadId": "t1", "turnId": .string(turn), "callId": .string("call-\(id)"), "tool": .string(name),
        "arguments": [:],
      ],
    ])
  }

  func replyEnded(turn: String) { notice("thread/tokenUsage/updated", ["turnId": .string(turn)]) }

  func ends(_ turn: String, status: String = "completed", code: JSONValue? = nil) {
    var ended: [String: JSONValue] = ["id": .string(turn), "status": .string(status)]
    if let code { ended["error"] = ["message": "Something private.", "codexErrorInfo": code] }
    notice("turn/completed", ["turn": .object(ended)])
  }
}

/// Brains on pretend Codexes, one per launch.
final class CodexLaunches: Sendable {
  private let made = Mutex<[FakeCodex]>([])
  let opening: FakeCodex.Opening
  let script: FakeCodex.Script

  init(_ opening: FakeCodex.Opening = FakeCodex.Opening(), script: @escaping FakeCodex.Script = { _, _ in }) {
    self.opening = opening
    self.script = script
  }

  var fakes: [FakeCodex] { made.withLock { $0 } }

  func brain(
    host: any ToolHost = TestHost(), model: String = "gpt-6-luna", fence: CodexCli.Fence = .isolated,
    maxReplies: Int = 60, patience: Duration = .seconds(20), onUsage: @escaping @Sendable (PlanUsage) -> Void = { _ in }
  ) -> CodexBrain {
    var configuration = CodexBrain.Configuration(model: model, effort: .low, prompt: "Be Sosia.")
    configuration.fence = fence
    configuration.maxReplies = maxReplies
    configuration.patience = patience
    configuration.interruptGrace = .milliseconds(200)
    configuration.onUsage = onUsage
    return CodexBrain(configuration: configuration, host: host) { [self] in
      let fake = FakeCodex(opening, script: script)
      made.withLock { $0.append(fake) }
      return fake
    }
  }
}
