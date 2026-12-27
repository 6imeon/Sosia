import Foundation

/// Sosia's tools as an MCP server, reached in process: Claude Code sends each JSON-RPC message as an
/// `mcp_message` control request (`"type":"sdk"` in `--mcp-config`, research §3.4 (b)). Hand-written rather than
/// a package: the server side is a handful of methods (research §3.5).
struct McpServer: Sendable {
  let host: any ToolHost
  static let protocolVersion = "2025-11-25"

  /// One JSON-RPC message from the CLI, and the tool call in it if it is a `tools/call`.
  struct Request: Sendable {
    let message: JSONValue
    let call: ToolCall?

    /// `requestID` stands in for the tool-use id if the CLI sends none.
    init(message: JSONValue, requestID: String) {
      self.message = message
      if message["method"]?.string == "tools/call", let params = message["params"],
        let name = params["name"]?.string
      {
        let id = params["_meta"]?["claudecode/toolUseId"]?.string ?? requestID
        call = ToolCall(id: id, name: name, arguments: params["arguments"] ?? [:])
      } else {
        call = nil
      }
    }
  }

  /// The answer, ready to go in `{"mcp_response": …}`, whether a tool call succeeded, and whether calls queued
  /// behind it should be skipped.
  struct Response: Sendable {
    let message: JSONValue
    let ok: Bool
    var endsBatch = false
  }

  /// Answers one message. Notifications (no id) get `{"jsonrpc":"2.0","result":{}}`, which the CLI expects even
  /// though JSON-RPC wouldn't send one.
  func handle(_ request: Request) async -> Response {
    let id = request.message["id"]
    switch request.message["method"]?.string {
    case "initialize":
      let result: JSONValue = [
        "protocolVersion": request.message["params"]?["protocolVersion"] ?? .string(Self.protocolVersion),
        "capabilities": ["tools": [:]],
        "serverInfo": ["name": .string(ClaudeCli.serverName), "version": "1"],
      ]
      return Response(message: Self.envelope(id: id, "result", result), ok: true)
    case "tools/list":
      return Response(
        message: Self.envelope(id: id, "result", ["tools": .array(host.tools.map(Self.describe))]), ok: true)
    case "tools/call":
      guard let call = request.call else {
        return Response(message: Self.error(id: id, code: -32602, message: "tools/call without a tool name"), ok: false)
      }
      let result = await run(call)
      return Response(
        message: Self.envelope(id: id, "result", Self.encode(result)), ok: !result.endsBatch,
        endsBatch: result.endsBatch)
    default:
      // `server/discover`, `ping`, `notifications/*` and anything new: an empty result is accepted.
      return Response(message: Self.envelope(id: id, "result", [:]), ok: true)
    }
  }

  /// The answer for a call that was queued behind one that didn't go through, and wasn't run.
  static func skipped(id: JSONValue?) -> Response {
    Response(message: envelope(id: id, "result", encode(.skipped)), ok: false, endsBatch: true)
  }

  /// The first line an answer gave, without the look that may follow it. It is quoted to the model, and may hold a name from
  /// the screen, so nothing in it can end the quotation.
  static func firstWords(of response: Response) -> String {
    let content = response.message["result"]?["content"]?.array ?? []
    let words = content.lazy.compactMap { $0["text"]?.string }.first ?? ""
    return String(words.prefix { !$0.isNewline }.filter { !"\"“”[]<>".contains($0) }.prefix(300))
  }

  private func run(_ call: ToolCall) async -> ToolResult {
    guard host.tools.contains(where: { $0.name == call.name }) else {
      return .error("There is no tool called \(call.name).")
    }
    return await host.call(call)
  }

  /// A JSON-RPC message with `key` set; the id is left out when the message being answered had none.
  private static func envelope(id: JSONValue?, _ key: String, _ value: JSONValue) -> JSONValue {
    var out: [String: JSONValue] = ["jsonrpc": "2.0", key: value]
    if let id { out["id"] = id }
    return .object(out)
  }

  static func describe(_ tool: ToolSpec) -> JSONValue {
    ["name": .string(tool.name), "description": .string(tool.description), "inputSchema": tool.inputSchema]
  }

  static func encode(_ result: ToolResult) -> JSONValue {
    let content: [JSONValue] = result.content.map { item in
      switch item {
      case .text(let text):
        return ["type": "text", "text": .string(text)]
      case .image(let data, let mimeType):
        return ["type": "image", "data": .string(data.base64EncodedString()), "mimeType": .string(mimeType)]
      }
    }
    var out: [String: JSONValue] = ["content": .array(content)]
    if result.isError { out["isError"] = true }
    return .object(out)
  }

  static func error(id: JSONValue?, code: Int, message: String) -> JSONValue {
    envelope(id: id, "error", ["code": .number(Double(code)), "message": .string(message)])
  }
}
