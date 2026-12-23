import Foundation

/// Opening a conversation on `codex app-server`, and what its account says (docs/research/openai-and-any-model.md §2).
enum CodexSession {
  struct Opened: Equatable {
    var thread: String
    var plan: String?
  }

  /// Codex answered, and can't be used as it stands.
  struct NotReady: Error, Equatable {
    /// Nil when it is neither its age nor its sign-in.
    var state: PlanState?
    var words: String

    static let signedOut = NotReady(state: .signedOut, words: CodexWords.signedOut)
    static func tooOld(version: String) -> NotReady {
      NotReady(state: .tooOld(version: version), words: CodexWords.tooOld)
    }
  }

  /// Says hello, checks the sign-in and starts a conversation. Throws `NotReady` when the program is too old for the
  /// fence or isn't signed in to a plan.
  static func open(
    _ server: AppServer, model: String, tools: [ToolSpec] = [], prompt: String = "Say nothing.",
    fence: CodexCli.Fence = .isolated
  ) async throws -> Opened {
    let version = CodexCli.version(userAgent: try await hello(server))
    let account = try await server.request("account/read", ["refreshToken": false])["account"]
    // The answer also holds the email: only these two are ever read. An API key's sign-in would bill the key.
    guard account?["type"]?.string == "chatgpt" else { throw NotReady.signedOut }
    let plan = account?["planType"]?.string.flatMap(planName)
    let directory = try CodexCli.folder.workingDirectory().path
    let answer: JSONValue
    do {
      answer = try await server.request(
        "thread/start",
        parameters(model: model, tools: tools, prompt: prompt, fence: fence, directory: directory))
    } catch let failure as AppServer.Failure where failure != .ended && failure != .late {
      // It doesn't take what Sosia asks for. Anything else, such as a mistake in the owner's Codex settings, isn't
      // mended by an update.
      if failure.message.hasPrefix("Invalid request") { throw NotReady.tooOld(version: version) }
      throw NotReady(words: CodexWords.refusedToStart)
    }
    // A version that doesn't know the option would start a thread with a shell. Never fall back to one.
    guard let thread = answer["thread"]?["id"]?.string,
      !fence.mustBeIsolated || answer["isolatedDynamicTools"]?.bool == true
    else { throw NotReady.tooOld(version: version) }
    if !fence.mustBeIsolated { try await checkNoMcpTools(server) }
    return Opened(thread: thread, plan: plan)
  }

  /// `initialize` and its follow-up. Returns the name Codex gives itself.
  @discardableResult
  static func hello(_ server: AppServer) async throws -> String? {
    let answer = try await server.request(
      "initialize",
      [
        "clientInfo": ["name": "sosia", "title": "Sosia", "version": "1"],
        "capabilities": ["experimentalApi": true],
      ])
    server.notify("initialized")
    return answer["userAgent"]?.string
  }

  static func parameters(
    model: String, tools: [ToolSpec], prompt: String, fence: CodexCli.Fence, directory: String
  ) -> JSONValue {
    var parameters: [String: JSONValue] = [
      "model": .string(model),
      "dynamicTools": .array(
        tools.map {
          [
            "type": "function", "name": .string($0.name), "description": .string($0.description),
            "inputSchema": $0.inputSchema,
          ]
        }),
      // Nothing said or seen is written to disk, and there is nowhere for a command to run.
      "ephemeral": true,
      "environments": [],
      "baseInstructions": .string(prompt),
      // An isolated thread is refused without some.
      "developerInstructions": .string(
        "Follow the instructions above. Use only the tools given to this conversation"
          + (fence.hasWebSearch ? ", and web search." : ".")),
    ]
    if fence.mustBeIsolated {
      parameters["isolatedDynamicTools"] = true
    } else {
      parameters["cwd"] = .string(directory)
      parameters["sandbox"] = "read-only"
      parameters["approvalPolicy"] = "never"
      parameters["config"] = ["web_search": "live"]
    }
    return .object(parameters)
  }

  /// Every one of the owner's own MCP servers must have stayed off. An answer that can't be read isn't a yes.
  private static func checkNoMcpTools(_ server: AppServer) async throws {
    for one in try await pages(server, "mcpServerStatus/list") {
      guard let tools = one["tools"]?.object, tools.isEmpty else {
        throw AppServer.Failure(message: "an MCP server is on")
      }
    }
  }

  /// Every row of a list that comes in pages.
  private static func pages(_ server: AppServer, _ method: String) async throws -> [JSONValue] {
    var rows: [JSONValue] = []
    var cursor: JSONValue?
    // Each is one page today; the limit is for a cursor that never ends.
    for _ in 0..<10 {
      let page = try await server.request(method, cursor.map { ["cursor": $0] } ?? [:])
      guard let more = page["data"]?.array else { throw AppServer.Failure(message: "a list can't be read") }
      rows += more
      guard let next = page["nextCursor"], next.string != nil else { return rows }
      cursor = next
    }
    throw AppServer.Failure(message: "a list doesn't end")
  }

  /// The names of the MCP servers in the owner's Codex settings. Only the names are read: beside them are addresses
  /// and keys.
  static func mcpServers(_ server: AppServer) async throws -> [String] {
    try await hello(server)
    let answer = try await server.request("config/read", ["includeLayers": false])
    guard let config = answer["config"]?.object else { throw AppServer.Failure(message: "no settings") }
    return (config["mcp_servers"]?.object ?? [:]).keys.sorted()
  }

  /// A plan's kind, such as "go": one plain word, or nothing.
  static func planName(_ name: String) -> String? {
    name != "unknown" && name.range(of: #"^[a-z_]{1,24}$"#, options: .regularExpression) != nil
      ? name.replacingOccurrences(of: "_", with: " ") : nil
  }

  /// Every page of the account's models.
  static func models(_ server: AppServer) async throws -> [ModelInfo] {
    models(try await pages(server, "model/list"))
  }

  static func models(_ rows: [JSONValue]) -> [ModelInfo] {
    rows.compactMap { row in
      guard let id = row["model"]?.string ?? row["id"]?.string, CodexCli.isModelID(id), row["hidden"]?.bool != true
      else { return nil }
      // Sosia works by looking, so a model that takes no pictures is no use. An older version doesn't say.
      if let takes = row["inputModalities"]?.array, !takes.contains("image") { return nil }
      let efforts = (row["supportedReasoningEfforts"]?.array ?? []).compactMap {
        ($0["reasoningEffort"]?.string ?? $0.string).flatMap(Effort.init(rawValue:))
      }
      return ModelInfo(
        value: id, label: label(row["displayName"]?.string ?? id), description: row["description"]?.string ?? "",
        efforts: efforts)
    }
  }

  /// "GPT-6 Luna", which Codex writes "GPT-6-Luna".
  static func label(_ name: String) -> String {
    guard name.hasPrefix("GPT-") else { return name }
    return "GPT-" + name.dropFirst(4).replacingOccurrences(of: "-", with: " ")
  }

  /// The plan's limits. Nil for a notice that only touches something else.
  static func usage(_ limits: JSONValue?) -> PlanUsage? {
    let windows = ["primary", "secondary"].compactMap { name -> UsageWindow? in
      guard let window = limits?[name], let used = window["usedPercent"]?.number,
        let minutes = window["windowDurationMins"]?.number
      else { return nil }
      return UsageWindow(
        minutes: Int(minutes), used: used / 100,
        resetsAt: window["resetsAt"]?.number.map { Date(timeIntervalSince1970: $0) })
    }.sorted { $0.minutes < $1.minutes }
    guard let fullest = windows.max(by: { $0.used < $1.used }) else { return nil }
    let reached = limits?["rateLimitReachedType"]?.string != nil
    return PlanUsage(
      status: reached ? .rejected : fullest.used >= warnAt ? .warning : .allowed, window: String(fullest.minutes),
      words: fullest.name, resetsAt: fullest.resetsAt, windows: windows)
  }

  /// Codex gives no warning of its own, so Sosia warns when this much is used.
  private static let warnAt = 0.9
}
