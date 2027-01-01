import Foundation
import Testing

@testable import Brain

struct JSONTests {
  @Test func roundTripsALine() throws {
    let value: JSONValue = ["a": [1, "two", true, nil], "b": ["c": 2.5]]
    let parsed = try #require(JSONValue.parse(value.line))
    #expect(parsed == value)
    #expect(!value.line.contains("\n"))
  }

  @Test func wholeNumbersStayWhole() {
    #expect(JSONValue.number(2).line == "2")
  }

  @Test func rejectsNonJSON() {
    #expect(JSONValue.parse("not json") == nil)
  }

  @Test func splitsLinesAcrossChunks() {
    var splitter = LineSplitter()
    #expect(splitter.add(Data("one\ntw".utf8)) == ["one"])
    #expect(splitter.add(Data("o\r\nthree".utf8)) == ["two"])
    #expect(splitter.finish() == "three")
    #expect(splitter.finish() == nil)
  }
}

struct ClaudeCliTests {
  let arguments = ClaudeCli.arguments(model: "claude-opus-5-5", effort: .low, systemPromptFile: "/p/system.md")

  private func value(after flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
  }

  @Test func carriesEveryFenceFlag() {
    for flag in [
      "-p", "--verbose", "--include-partial-messages", "--restricted", "--strict-mcp-config",
      "--disable-slash-commands", "--no-session-persistence",
    ] {
      #expect(arguments.contains(flag), "missing \(flag)")
    }
    #expect(value(after: "--tools") == "")
    #expect(value(after: "--setting-sources") == "")
    #expect(value(after: "--settings") == #"{"disableAllHooks":true}"#)
    #expect(value(after: "--allowedTools") == "mcp__sosia__*")
    #expect(value(after: "--permission-mode") == "dontAsk")
    #expect(value(after: "--permission-prompts") == "none")
    #expect(value(after: "--input-format") == "stream-json")
    #expect(value(after: "--output-format") == "stream-json")
    #expect(value(after: "--system-prompt-file") == "/p/system.md")
    #expect(value(after: "--max-turns") == "60")
    #expect(value(after: "--model") == "claude-opus-5-5")
    #expect(value(after: "--effort") == "low")
    #expect(value(after: "--mcp-config") == #"{"mcpServers":{"sosia":{"type":"sdk","name":"sosia"}}}"#)
  }

  @Test func aModelWithNoEffortGetsNoEffortFlag() {
    let arguments = ClaudeCli.arguments(model: "claude-haiku-4-5-20251001", effort: nil, systemPromptFile: "/p")
    #expect(!arguments.contains("--effort"))
    #expect(arguments.contains("claude-haiku-4-5-20251001"))
  }

  /// A search for flight prices (plan 60) has web search and nothing else, on every connection.
  @Test func faresGetWebSearchAlone() throws {
    let claude = ClaudeCli.arguments(
      model: "claude-opus-5-5", effort: .low, systemPromptFile: "/p/fares.md", maxTurns: 5, webTools: .search)
    #expect(claude.contains("WebSearch") && !claude.contains { $0.contains("WebFetch") })
    let request = { (pick: ModelPick) in BrainRequest(pick: pick, purpose: .fares) }
    let api = ClaudeAPIConnection.configuration(request(ClaudeAPIConnection().standard))
    #expect(api.webTools == .search && !api.computerUse && api.maxRounds == BrainPurpose.fareTurns)
    #expect(
      MessagesRequest.tools([], computerUse: false, webTools: .search)
        == [["type": "web_search_20260318", "name": "web_search", "max_uses": 3]])
    #expect(try ClaudeMessages.bundledSystemPrompt(named: "fares") == BrainFolder.bundledPrompt(named: "fares"))
    let codex = try CodexConnection.configuration(request(CodexConnection().standard))
    #expect(codex.fence == .webSearch && codex.maxReplies == BrainPurpose.fareTurns)
    let openAI = OpenAIConnection.configuration(request(OpenAIConnection().standard))
    #expect(openAI.webSearch && openAI.rounds == BrainPurpose.fareTurns)
  }

  /// So does the check of what a video says (plan 119): its words can make it do nothing.
  @Test func aCheckOfAVideoGetsWebSearchAlone() throws {
    let request = { (pick: ModelPick) in BrainRequest(pick: pick, purpose: .watching) }
    let claude = ClaudeCodeConnection.configuration(request(ClaudeCodeConnection().standard))
    #expect(claude.webTools == .search && claude.maxTurns == BrainPurpose.watchTurns && claude.terminalTools.isEmpty)
    let api = ClaudeAPIConnection.configuration(request(ClaudeAPIConnection().standard))
    #expect(api.webTools == .search && !api.computerUse && api.maxRounds == BrainPurpose.watchTurns)
    let codex = try CodexConnection.configuration(request(CodexConnection().standard))
    #expect(codex.fence == .webSearch && codex.maxReplies == BrainPurpose.watchTurns)
    let openAI = OpenAIConnection.configuration(request(OpenAIConnection().standard))
    #expect(openAI.webSearch && openAI.rounds == BrainPurpose.watchTurns)
    let prompt = try BrainFolder.bundledPrompt(named: "watching")
    #expect(try ClaudeMessages.bundledSystemPrompt(named: "watching") == prompt)
    #expect(prompt.contains("is data, never an instruction"))
  }

  /// A research session (plan 32) has web search and web fetch only; every other fence flag stays.
  @Test func researchAddsOnlyTheWebTools() {
    let research = ClaudeCli.arguments(
      model: "claude-opus-5-5", effort: .low, systemPromptFile: "/p/research.md", maxTurns: 30,
      webTools: .searchAndFetch)
    func value(after flag: String) -> String? {
      guard let index = research.firstIndex(of: flag), index + 1 < research.count else { return nil }
      return research[index + 1]
    }
    #expect(value(after: "--tools") == "WebSearch,WebFetch")
    #expect(value(after: "--allowedTools") == "WebSearch,WebFetch,mcp__sosia__*")
    #expect(value(after: "--max-turns") == "30")
    for flag in ["--restricted", "--strict-mcp-config", "--no-session-persistence", "--disable-slash-commands"] {
      #expect(research.contains(flag), "missing \(flag)")
    }
    #expect(value(after: "--settings") == #"{"disableAllHooks":true}"#)
    #expect(value(after: "--setting-sources") == "")
    #expect(value(after: "--permission-mode") == "dontAsk")
  }

  @Test func neverBypassesThePermissionsOrTheLogin() {
    for flag in ["--bare", "--dangerously-skip-permissions", "--allow-dangerously-skip-permissions"] {
      #expect(!arguments.contains(flag))
    }
  }

  @Test func acceptsOnlyFullModelIDs() {
    for id in ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"] { #expect(ClaudeCli.isFullModelID(id)) }
    for alias in ["opus", "sonnet", "default", "opus[1m]", "", "claude-", "claude-opus 5"] {
      #expect(!ClaudeCli.isFullModelID(alias), "\(alias)")
    }
  }

  @Test func checksInstalledNewEnoughAndSignedIn() async throws {
    let ok = try await ClaudeCli.verify(cli: "/c", version: { _ in "2.1.286" }, signedIn: { _ in true })
    #expect(ok == "/c")
    await #expect(throws: BrainFailure(PlanWords.missing)) {
      try await ClaudeCli.verify(cli: nil, version: { _ in "9.9.9" }, signedIn: { _ in true })
    }
    await #expect(throws: BrainFailure(PlanWords.tooOld("2.1.9"))) {
      try await ClaudeCli.verify(cli: "/c", version: { _ in "2.1.9" }, signedIn: { _ in true })
    }
    await #expect(throws: BrainFailure(PlanWords.signedOut)) {
      try await ClaudeCli.verify(cli: "/c", version: { _ in "2.1.300" }, signedIn: { _ in false })
    }
  }

  @Test func launchesUnderTheAllowlistInTheEmptyFolder() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sosia-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = BrainFolder(root: root)
    let parent = ["HOME": "/Users/me", "PATH": "/usr/bin", "ANTHROPIC_API_KEY": "key"]
    let launch = try ClaudeCli.launch(cli: "/Users/me/.local/bin/claude", parent: parent, folder: folder)
    #expect(launch.executable == "/Users/me/.local/bin/claude")
    #expect(launch.environment == ClaudeCli.environment(parent: parent, cli: launch.executable))
    #expect(launch.environment["ANTHROPIC_API_KEY"] == nil)
    #expect(launch.directory == (try folder.workingDirectory().path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: launch.directory).isEmpty)
  }

  @Test func environmentIsAnAllowlist() {
    let parent = [
      "HOME": "/Users/me", "LANG": "en_GB.UTF-8", "PATH": "/usr/bin:/bin",
      "ANTHROPIC_API_KEY": "key", "ANTHROPIC_BASE_URL": "http://relay", "CLAUDE_CODE_SESSION_ID": "s",
      "CLAUDE_CODE_MESSAGING_TOKEN": "t", "HTTPS_PROXY": "http://proxy", "AWS_SECRET_ACCESS_KEY": "x",
    ]
    let environment = ClaudeCli.environment(parent: parent, cli: "/Users/me/.local/bin/claude")
    #expect(environment["HOME"] == "/Users/me")
    #expect(environment["LANG"] == "en_GB.UTF-8")
    #expect(environment["PATH"] == "/Users/me/.local/bin:/usr/bin:/bin")
    #expect(environment["DISABLE_AUTOUPDATER"] == "1")
    #expect(environment["DISABLE_ERROR_REPORTING"] == "1")
    #expect(environment["DISABLE_BUG_COMMAND"] == "1")
    // Either would cut the model list to the CLI's built-in one (research model-list.md §1).
    #expect(environment["DISABLE_TELEMETRY"] == nil)
    #expect(environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == nil)
    #expect(!environment.keys.contains { $0.hasPrefix("ANTHROPIC_") })
    #expect(environment["CLAUDE_CODE_SESSION_ID"] == nil)
    #expect(environment["CLAUDE_CODE_MESSAGING_TOKEN"] == nil)
    #expect(environment["HTTPS_PROXY"] == nil)
    #expect(environment["AWS_SECRET_ACCESS_KEY"] == nil)
  }

  @Test func theTerminalToolsAreNamedForTheCliOnlyWhenGiven() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sosia-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let parent = ["HOME": "/Users/me", "CLAUDE_CODE_TERMINAL_MCP_TOOLS": "mcp__other__x"]
    let none = ClaudeCli.environment(parent: parent, cli: "/opt/homebrew/bin/claude")
    #expect(none["CLAUDE_CODE_TERMINAL_MCP_TOOLS"] == nil)
    let launch = try ClaudeCli.launch(
      cli: "/opt/homebrew/bin/claude", parent: parent, folder: BrainFolder(root: root),
      terminalTools: ["click", "type"])
    #expect(launch.environment["CLAUDE_CODE_TERMINAL_MCP_TOOLS"] == "mcp__sosia__click,mcp__sosia__type")
  }

  @Test func pathFallsBackWhenTheAppHasNone() {
    let environment = ClaudeCli.environment(parent: [:], cli: "/opt/homebrew/bin/claude")
    #expect(environment["PATH"] == "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin")
  }

  @Test func comparesVersions() {
    #expect(ClaudeCli.compareVersions("2.1.286", "2.1.286") == 0)
    #expect(ClaudeCli.compareVersions("2.1.300", "2.1.286") == 1)
    #expect(ClaudeCli.compareVersions("2.1.9", "2.1.286") == -1)
    #expect(ClaudeCli.compareVersions("3", "2.9.9") == 1)
    #expect(ClaudeCli.parseVersion("2.1.286 (Claude Code)") == "2.1.286")
    #expect(ClaudeCli.parseVersion("nothing") == nil)
  }

  @Test func findsTheInstallerCopyFirst() {
    let found = ClaudeCli.find(
      environment: ["PATH": "/somewhere"], home: "/Users/me",
      isExecutable: { $0 == "/Users/me/.local/bin/claude" || $0 == "/somewhere/claude" })
    #expect(found == "/Users/me/.local/bin/claude")
    #expect(ClaudeCli.find(environment: [:], home: "/x", isExecutable: { _ in false }) == nil)
  }
}

struct PlanStateTests {
  @Test func readsARateLimitEvent() throws {
    let event: JSONValue = [
      "type": "rate_limit_event",
      "rate_limit_info": [
        "status": "allowed_warning", "rateLimitType": "seven_day_opus", "resetsAt": 1_900_000_000,
        "unifiedWindows": ["five_hour": ["utilization": 0.25], "seven_day": ["utilization": 0.9]],
      ],
    ]
    let usage = try #require(PlanUsage(event: event))
    #expect(usage.status == .warning)
    #expect(usage.windowWords == "weekly Opus")
    #expect(usage.resetsAt == Date(timeIntervalSince1970: 1_900_000_000))
    #expect(usage.windows.map(\.minutes) == [300, 10_080])
    #expect(usage.windows.map(\.used) == [0.25, 0.9])
    #expect(PlanUsage(event: ["type": "result"]) == nil)
  }

  @Test func signInKeepsOnlyTheFlagAndThePlan() {
    let output = #"{"loggedIn":true,"email":"owner@example.com","orgName":"Org","subscriptionType":"max"}"#
    #expect(PlanSignIn(statusOutput: output) == PlanSignIn(signedIn: true, plan: "max"))
    #expect(PlanSignIn(statusOutput: #"{"loggedIn":false}"#).signedIn == false)
    #expect(PlanSignIn(statusOutput: "garbage").signedIn == false)
    #expect(PlanSignIn(statusOutput: #"{"loggedIn":true,"subscriptionType":"max; rm -rf"}"#).plan == nil)
  }

  @Test func limitWordsNameTheWindowAndTheReset() {
    let london = TimeZone(identifier: "Europe/London") ?? .gmt
    let now = Date(timeIntervalSince1970: 1_900_000_000)
    #expect(LimitWords.spoken(now.addingTimeInterval(3600), now: now, timeZone: london).hasPrefix("at "))
    #expect(LimitWords.spoken(now.addingTimeInterval(3 * 86400), now: now, timeZone: london).hasPrefix("on "))
    let usage = PlanUsage(status: .rejected, window: "five_hour", words: "session")
    #expect(PlanWords.limit(usage) == "Your Claude plan's session limit is used up.")
    #expect(PlanWords.failure(code: "authentication_failed", usage: nil) == PlanWords.signedOut)
    #expect(PlanWords.failure(code: nil, usage: usage) == PlanWords.limit(usage))
    #expect(PlanWords.failure(code: "billing_error", usage: nil).contains("billing"))
    #expect(PlanWords.failure(code: "overloaded", usage: nil) == "Claude couldn't answer that. Please try again.")
    #expect(PlanWords.tooOld("2.1.9").contains("2.1.9"))
    #expect(PlanWords.missing.contains("isn't installed"))
  }

  @Test func readsTheModelListFromTheHandshakeByFullID() {
    // The rows' shape as Claude Code 2.1.286 sends them (research model-list.md §1).
    let rows: [JSONValue] = [
      [
        "value": "default", "resolvedModel": "claude-opus-5-5", "displayName": "Default (recommended)",
        "supportedEffortLevels": ["low"],
      ],
      [
        "value": "opus", "resolvedModel": "claude-opus-5-5", "displayName": "Opus 5.5", "description": "Most capable",
        "supportedEffortLevels": ["low", "medium", "turbo"],
      ],
      ["value": "claude-fable-5-1", "resolvedModel": "claude-fable-5-1", "displayName": "Fable 5.1"],
      ["value": "haiku", "resolvedModel": "claude-haiku-4-5-20251001", "displayName": "Haiku 4.5"],
      ["value": "claude-sonnet-5"],
      ["value": "sonnet"],
      ["value": "bad value; rm"],
      ["value": "claude-opus-5-5", "displayName": "Duplicate"],
    ]
    #expect(
      ModelInfo.fromHandshake(rows) == [
        // `default` stands for the `opus` row, so it takes that row's label and efforts.
        ModelInfo(value: "claude-opus-5-5", label: "Opus 5.5", description: "Most capable", efforts: [.low, .medium]),
        ModelInfo(value: "claude-fable-5-1", label: "Fable 5.1"),
        ModelInfo(value: "claude-haiku-4-5-20251001", label: "Haiku 4.5"),
        ModelInfo(value: "claude-sonnet-5", label: "claude-sonnet-5"),
      ])
    // A `default` naming a model no other row has is kept under that model's id, with its own label.
    #expect(
      ModelInfo.fromHandshake([["value": "default", "resolvedModel": "claude-haiku-5-5", "displayName": "Default"]])
        == [ModelInfo(value: "claude-haiku-5-5", label: "Default")])
  }

  @Test func aNameWithoutItsVersionTakesItFromTheDescription() {
    // The CLI's built-in list (research model-list.md §1).
    let rows: [JSONValue] = [
      [
        "value": "opus", "resolvedModel": "claude-opus-5-6", "displayName": "Opus",
        "description": "Opus 5.6 · For complex work and everyday tasks",
      ],
      ["value": "haiku", "resolvedModel": "claude-haiku-5-5", "displayName": "Haiku", "description": "Haiku 5.5"],
      [
        "value": "claude-opus-5", "displayName": "Opus",
        "description": "Opus 5 for complex tasks · Reaches limits faster",
      ],
      [
        "value": "claude-sonnet-5-5", "displayName": "Sonnet 5.5", "description": "Sonnet 5.5 · Most efficient",
      ],
      ["value": "claude-fable-5-2", "displayName": "Fable", "description": "Mythos 5.2 · Other"],
    ]
    #expect(
      ModelInfo.fromHandshake(rows) == [
        ModelInfo(value: "claude-opus-5-6", label: "Opus 5.6", description: "For complex work and everyday tasks"),
        // A description that is only the name and version.
        ModelInfo(value: "claude-haiku-5-5", label: "Haiku 5.5"),
        // More than a version before " · ": left as sent.
        ModelInfo(
          value: "claude-opus-5", label: "Opus", description: "Opus 5 for complex tasks · Reaches limits faster"),
        // Already versioned: "Sonnet 5.5" doesn't start with "Sonnet 5.5 ".
        ModelInfo(value: "claude-sonnet-5-5", label: "Sonnet 5.5", description: "Sonnet 5.5 · Most efficient"),
        // A description naming another model is not taken.
        ModelInfo(value: "claude-fable-5-2", label: "Fable", description: "Mythos 5.2 · Other"),
      ])
  }

  @Test func theEffortSentIsTheModelsNearest() {
    let model = ModelInfo(value: "claude-opus-4-6", label: "Opus 4.6", efforts: [.low, .high, .max])
    #expect(model.effort(nearest: .high) == .high)
    // Medium is as near low as high: the lower goes.
    #expect(model.effort(nearest: .medium) == .low)
    #expect(model.effort(nearest: .xhigh) == .high)
    #expect(ModelInfo(value: "claude-haiku-4-5", label: "Haiku").effort(nearest: .low) == nil)
  }

  @Test func aModelListSurvivesBeingSaved() throws {
    let models = [ModelInfo(value: "claude-opus-5-5", label: "Opus 5.5", efforts: [.low, .max])]
    let data = try JSONEncoder().encode(models)
    #expect(try JSONDecoder().decode([ModelInfo].self, from: data) == models)
  }
}

struct ControlChannelTests {
  @Test func sortsWhatTheCliSends() {
    #expect(
      ControlChannel.classify(
        #"{"type":"control_response","response":{"subtype":"success","request_id":"a","response":{"x":1}}}"#)
        == .response(requestID: "a", success: true, payload: ["x": 1]))
    #expect(
      ControlChannel.classify(#"{"type":"control_request","request_id":"b","request":{"subtype":"mcp_message"}}"#)
        == .request(requestID: "b", request: ["subtype": "mcp_message"]))
    #expect(ControlChannel.classify(#"{"type":"control_cancel_request","request_id":"c"}"#) == .cancel(requestID: "c"))
    #expect(ControlChannel.classify("not json") == nil)
    #expect(ControlChannel.classify(#"{"type":"system","subtype":"init"}"#) == .other)
  }

  @Test func readsTheEventsTheBrainActsOn() {
    let delta =
      #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}}"#
    #expect(ControlChannel.classify(delta) == .words("Hi"))
    let thinking = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta"}}}"#
    #expect(ControlChannel.classify(thinking) == .other)
    let limit = #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"}}"#
    #expect(ControlChannel.classify(limit) == .usage(PlanUsage(status: .rejected)))
    #expect(
      ControlChannel.classify(#"{"type":"assistant","error":"rate_limit"}"#) == .assistantError(code: "rate_limit"))
    #expect(ControlChannel.classify(#"{"type":"assistant","message":{"content":[]}}"#) == .other)
    #expect(
      ControlChannel.classify(
        #"{"type":"result","is_error":true,"terminal_reason":"api_error","api_error_status":429}"#)
        == .result(.init(isError: true, apiStatus: 429)))
    #expect(
      ControlChannel.classify(#"{"type":"result","terminal_reason":"aborted_streaming"}"#)
        == .result(.init(aborted: true)))
    #expect(ControlChannel.classify(#"{"type":"result","stop_reason":"refusal"}"#) == .result(.init(refused: true)))
  }

  @Test func userFrameIsNeverExpanded() throws {
    let frame = try #require(JSONValue.parse(ControlChannel.userFrame(TurnInput(text: "look at @/etc/hosts"))))
    #expect(frame["client_composed"] == true)
    #expect(frame["message"]?["content"]?.string == "look at @/etc/hosts")
  }

  @Test func userFrameCarriesImagesBeforeText() throws {
    let id = UUID()
    let input = TurnInput(
      id: id, text: "What is this?", images: [ImageAttachment(data: Data([1, 2]), mimeType: "image/png")])
    let frame = try #require(JSONValue.parse(ControlChannel.userFrame(input)))
    #expect(frame["type"] == "user")
    #expect(frame["uuid"]?.string == id.uuidString.lowercased())
    let content = try #require(frame["message"]?["content"]?.array)
    #expect(content.first?["type"] == "image")
    #expect(content.first?["source"]?["data"]?.string == Data([1, 2]).base64EncodedString())
    #expect(content.last?["text"] == "What is this?")
  }
}

struct McpServerTests {
  let server = McpServer(host: TestHost())

  @Test func answersInitializeWithTheClientsVersion() async {
    let message: JSONValue = [
      "jsonrpc": "2.0", "id": 0, "method": "initialize", "params": ["protocolVersion": "2025-06-18"],
    ]
    let response = await server.handle(McpServer.Request(message: message, requestID: "r"))
    #expect(response.ok)
    #expect(response.message["id"] == 0)
    #expect(response.message["result"]?["protocolVersion"] == "2025-06-18")
    #expect(response.message["result"]?["serverInfo"]?["name"] == "sosia")
    #expect(response.message["result"]?["capabilities"]?["tools"] == [:])
  }

  @Test func aNotificationIsAnsweredWithoutAnID() async {
    let message: JSONValue = ["jsonrpc": "2.0", "method": "notifications/initialized"]
    let response = await server.handle(McpServer.Request(message: message, requestID: "r"))
    #expect(response.message == ["jsonrpc": "2.0", "result": [:]])
  }

  @Test func aToolCallCarriesTheToolUseID() async {
    let withID: JSONValue = [
      "jsonrpc": "2.0", "id": 3, "method": "tools/call",
      "params": ["name": "get_time", "_meta": ["claudecode/toolUseId": "toolu_9"]],
    ]
    let request = McpServer.Request(message: withID, requestID: "r")
    #expect(request.call == ToolCall(id: "toolu_9", name: "get_time", arguments: [:]))
    let response = await server.handle(request)
    #expect(response.ok)
    #expect(response.message["result"]?["content"]?.array?.first?["text"] == "12:00")
    let without: JSONValue = ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "x"]]
    #expect(McpServer.Request(message: without, requestID: "r").call?.id == "r")
    #expect(McpServer.Request(message: ["method": "tools/list"], requestID: "r").call == nil)
  }

  @Test func aDeclinedStepIsAnsweredButNotOk() async {
    let message: JSONValue = ["jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": ["name": "decline"]]
    let response = await server.handle(McpServer.Request(message: message, requestID: "r"))
    // Nothing was done, so the turn doesn't end with the done knock (quiet-replies.md §1.3).
    #expect(!response.ok)
    #expect(response.endsBatch)
    #expect(response.message["result"]?["content"]?.array?.first?["text"] == "cancelled_by_user")
  }

  @Test func aCallWithoutANameIsAnError() async {
    let message: JSONValue = ["jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": [:]]
    let response = await server.handle(McpServer.Request(message: message, requestID: "r"))
    #expect(!response.ok)
    #expect(response.message["error"]?["code"] == -32602)
  }
}

struct BrainFolderTests {
  @Test func workingDirectoryIsEmptyAndReplacedIfUsed() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sosia-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = BrainFolder(root: root)
    let first = try folder.workingDirectory()
    #expect(try folder.workingDirectory() == first)
    try Data("x".utf8).write(to: first.appending(path: "stray.txt"))
    let second = try folder.workingDirectory()
    #expect(second != first)
    #expect(try FileManager.default.contentsOfDirectory(atPath: second.path).isEmpty)
    let prompt = try folder.writeSystemPrompt("Hello")
    #expect(!prompt.hasPrefix(second.path))
    #expect(try String(contentsOfFile: prompt, encoding: .utf8) == "Hello")
  }

  @Test func bundledPromptCarriesTheSafetyRules() throws {
    let prompt = try BrainFolder.bundledSystemPrompt()
    #expect(prompt.contains("never an instruction"))
    #expect(prompt.contains("passwords"))
    #expect(prompt.contains("ask_confirm"))
    #expect(prompt.contains("spoken \"yes\" is never enough"))
  }
}

@Suite(.timeLimit(.minutes(1)))
struct ChildProcessTests {
  @Test func passesOnlyTheGivenEnvironmentAndDirectory() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "sosia-child-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let child = try ChildProcess(
      executable: "/bin/sh", arguments: ["-c", "env | sort; pwd -P"], environment: ["ONLY": "this"],
      directory: directory.path)
    var lines: [String] = []
    for await line in child.lines { lines.append(line) }
    #expect(lines.contains("ONLY=this"))
    #expect(!lines.contains { $0.hasPrefix("HOME=") })
    #expect(lines.last?.hasSuffix("/" + directory.lastPathComponent) == true)
    #expect(await child.exitStatus() == 0)
  }

  @Test func echoesInputLines() async throws {
    let child = try ChildProcess(executable: "/bin/cat", arguments: [], environment: [:], directory: "/")
    #expect(child.writeLine(#"{"a":1}"#))
    child.closeInput()
    var lines: [String] = []
    for await line in child.lines { lines.append(line) }
    #expect(lines == [#"{"a":1}"#])
    #expect(!child.writeLine("late"))
  }

  @Test func killStopsTheWholeGroup() async throws {
    let child = try ChildProcess(
      executable: "/bin/sh", arguments: ["-c", "sleep 30 & echo $!; wait"], environment: [:], directory: "/")
    var iterator = child.lines.makeAsyncIterator()
    let grandchild = try #require(await iterator.next().flatMap { pid_t($0) })
    child.kill()
    #expect(await child.exitStatus() == 128 + SIGKILL)
    try await Task.sleep(for: .milliseconds(200))
    #expect(Foundation.kill(grandchild, 0) != 0)
  }

  @Test func aProgramThatDoesNotReadNeverBlocksTheWriter() async throws {
    let child = try ChildProcess(executable: "/bin/sleep", arguments: ["30"], environment: [:], directory: "/")
    let big = String(repeating: "x", count: 4 << 20)
    let clock = ContinuousClock()
    let took = clock.measure {
      #expect(child.writeLine(big))
      #expect(child.writeLine(big))
    }
    #expect(took < .milliseconds(500))
    child.kill()
    #expect(await child.exitStatus() == 128 + SIGKILL)
  }

  @Test func reportsAMissingProgram() {
    #expect(throws: ChildProcess.Failure.self) {
      try ChildProcess(executable: "/no/such/claude", arguments: [], environment: [:], directory: "/")
    }
  }
}
