import Foundation

// The Messages API request (docs/research/claude-api-brain.md §2, §4 and §6).

enum MessagesRequest {
  struct Settings: Sendable, Equatable {
    /// A full model id, never an alias.
    var model: String
    /// `low`, `medium`, `high`, `xhigh` or `max`. Opus 5.5's default is `medium`, so it is sent whenever the model
    /// has an effort setting; nil for one without (research model-list.md §2).
    var effort: String?
    /// `speed: "fast"`: about 2.5 times the output speed, at twice the price. The owner's call.
    var fast: Bool
    var maxTokens: Int
    /// No `fallbacks` and no progress updates, for a model that refuses them (`RequestFit.plain`).
    var plain = false

    init(
      model: String = ClaudeCli.standardModel, effort: String? = "low", fast: Bool = false, maxTokens: Int = 16_000,
      plain: Bool = false
    ) {
      self.model = model
      self.effort = effort
      self.fast = fast
      self.maxTokens = maxTokens
      self.plain = plain
    }
  }

  static let url = URL(string: "https://api.anthropic.com/v1/messages")
  static let apiVersion = "2026-10-21"
  static let betas = "thinking-display-updates-2026-08-18,server-side-fallback-2026-07-01"

  static let computerToolset = ToolCall.computerToolset

  /// Sosia's tools that the computer toolset stands in for (SPEC §7.4).
  static let replacedByToolset: Set<String> = ["screenshot", "click", "type", "key", "scroll"]

  /// Sosia's own tools that the computer toolset stands in for, when it is sent.
  static func replaced(keeping kept: Set<String>, computerUse: Bool) -> Set<String> {
    computerUse ? replacedByToolset.subtracting(kept) : []
  }

  /// Toolset members switched off: each would move or hold the user's real pointer or keys, which Sosia never does
  /// (research §4.2).
  static let membersOff = ["mouse_move", "left_mouse_down", "left_mouse_up", "cursor_position", "hold_key"]

  /// How many searches, and how many fetches, one research request may make (plan 32).
  static let webUses = 10

  /// The API's web tools, which Anthropic runs (plan 32). Their calls and results come back as `server_tool_use`
  /// and `web_*_tool_result` blocks, never as Sosia's tool calls.
  static func webToolEntries(_ tools: WebTools) -> [JSONValue] {
    switch tools {
    case .none: []
    case .search: [webSearch(uses: fareSearches)]
    case .searchAndFetch: [webSearch(uses: webUses), webFetch]
    }
  }

  /// A search for prices is quick (plan 60).
  static let fareSearches = 3
  private static func webSearch(uses: Int) -> JSONValue {
    ["type": "web_search_20260318", "name": "web_search", "max_uses": .number(Double(uses))]
  }
  private static let webFetch: JSONValue =
    ["type": "web_fetch_20260318", "name": "web_fetch", "max_uses": .number(Double(webUses))]

  /// The tools entry: Sosia's own tools in the host's order, then the computer toolset, then the web tools of a
  /// session that has them. Built once per brain, so it is the same bytes on every request and stays cached.
  static func tools(
    _ specs: [ToolSpec], keeping kept: Set<String> = [], computerUse: Bool = true, webTools: WebTools = .none
  ) -> [JSONValue] {
    let replaced = replaced(keeping: kept, computerUse: computerUse)
    let own: [JSONValue] = specs.filter { !replaced.contains($0.name) }.map { spec in
      ["name": .string(spec.name), "description": .string(spec.description), "input_schema": spec.inputSchema]
    }
    let configs = Dictionary(uniqueKeysWithValues: membersOff.map { ($0, ["enabled": false] as JSONValue) })
    let toolset: [JSONValue] =
      computerUse ? [["type": "computer_toolset_20260801", "configs": .object(configs)]] : []
    return own + toolset + webToolEntries(webTools)
  }

  /// The request body. No `temperature`, `top_p` or `top_k` (refused on this API version), no `tool_choice`
  /// (forcing it is refused on Opus 5.5) and no prefill.
  static func body(settings: Settings, system: String, tools: [JSONValue], messages: [JSONValue]) -> JSONValue {
    var body: [String: JSONValue] = [
      "model": .string(settings.model),
      "max_tokens": .number(Double(settings.maxTokens)),
      "stream": true,
      "thinking": settings.plain ? ["type": "adaptive"] : ["type": "adaptive", "display": "updates"],
      "system": [["type": "text", "text": .string(system), "cache_control": ["type": "ephemeral"]]],
      "tools": .array(tools),
      "messages": .array(messages),
      "cache_control": ["type": "ephemeral"],
    ]
    if let effort = settings.effort { body["output_config"] = ["effort": .string(effort)] }
    if !settings.plain { body["fallbacks"] = "default" }
    if settings.fast { body["speed"] = "fast" }
    return .object(body)
  }

  /// The headers, without the key.
  static let headers: [String: String] = [
    "anthropic-version": apiVersion,
    "anthropic-beta": betas,
    "content-type": "application/json",
    "accept": "text/event-stream",
  ]

  static let transport = URLSessionTransport(url: url, headers: headers) { ("x-api-key", $0) }
}
