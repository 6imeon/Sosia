import Foundation
import Synchronization

/// Finds and starts the owner's own, unmodified `codex` program (plan 48, docs/research/openai-and-any-model.md §1,
/// §3). Sosia never opens its login file or its keychain entry.
public enum CodexCli {
  public static let maker = "ChatGPT"
  /// The first model, before the owner chooses. Every plan has it.
  static let standardModel = "gpt-6-luna"

  /// What Codex may start: a conversation with only Sosia's tools, or a session for research or flight prices, with web search
  /// as well.
  enum Fence: Sendable {
    case isolated, webSearch

    var hasWebSearch: Bool { self == .webSearch }
    /// Codex must say that the conversation has none of its own tools. One with web search can't be isolated.
    var mustBeIsolated: Bool { self == .isolated }
  }

  /// Codex's own tools and what feeds them, each switched off. In an isolated thread they are off already: this is
  /// the second fence. A name this version doesn't have would stop it from starting, so only those it lists are used.
  static let toolFeatures = [
    "agent_message_board", "agent_message_board_mcp", "apply_patch_freeform", "apply_patch_streaming_events", "apps",
    "artifact", "browser_use", "browser_use_external", "browser_use_full_cdp_access", "chronicle", "code_mode",
    "code_mode_host", "code_mode_only", "collaboration_modes", "computer_use", "config_tools",
    "default_mode_request_user_input", "enable_fanout", "enable_mcp_apps", "goals", "hooks", "image_generation",
    "in_app_browser", "memories", "multi_agent", "plugins", "request_permissions_tool", "shell_tool", "sleep_tool",
    "tool_suggest", "unified_exec", "view_image",
  ]

  /// Web search reaches the model through this one, so a session with it keeps it.
  static let webSearchFeature = "code_mode_host"

  /// Where the program may be: one the owner installed first, then the one inside the ChatGPT app.
  static func candidates(home: String = NSHomeDirectory(), exists: (String) -> Bool = isProgram) -> [String] {
    folders(home: home).map { "\($0)/codex" }.filter(exists)
  }

  public static func folders(home: String = NSHomeDirectory()) -> [String] {
    [
      "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
      "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin",
      "\(home)/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin",
    ]
  }

  static func isProgram(_ path: String) -> Bool { FileManager.default.isExecutableFile(atPath: path) }

  /// The only variables Codex inherits. An allowlist, as for Claude Code: an `OPENAI_API_KEY` would bill a key and
  /// not the plan, and an address or proxy variable would send the traffic elsewhere.
  static let inherited = [
    "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "TZ", "CODEX_HOME",
  ]

  static func environment(parent: [String: String], cli: String) -> [String: String] {
    var environment = parent.filter { inherited.contains($0.key) && !$0.value.isEmpty }
    environment["PATH"] = (cli as NSString).deletingLastPathComponent + ":/usr/bin:/bin:/usr/sbin:/sbin"
    return environment
  }

  /// The arguments of a session. `features` are those this version has, and `mcpServers` the names in the owner's
  /// Codex settings, each of which a research session must switch off by name (research §3.2). Nil for a name that
  /// can't be written safely: then the session doesn't start.
  static func arguments(_ fence: Fence, features: Set<String>, mcpServers: [String] = []) -> [String]? {
    var off = toolFeatures.filter(features.contains)
    if fence.hasWebSearch { off.removeAll { $0 == webSearchFeature } }
    var arguments = ["app-server"]
    for name in off { arguments += ["--disable", name] }
    var settings = [
      #"web_search="disabled""#, #"history.persistence="none""#, "skills.bundled.enabled=false",
      "skills.include_instructions=false", "agents.enabled=false", "memories.use_memories=false",
      // The owner's own program for each turn's end would be given the turn's words.
      "notify=[]",
    ]
    if !fence.mustBeIsolated {
      guard let more = switchedOff(mcpServers) else { return nil }
      settings += more
    }
    for setting in settings { arguments += ["-c", setting] }
    return arguments
  }

  /// The settings that switch these MCP servers off. Nil for a name that can't be written safely.
  static func switchedOff(_ mcpServers: [String]) -> [String]? {
    let isSafe = { (name: String) in name.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil }
    return mcpServers.allSatisfy(isSafe) ? mcpServers.map { "mcp_servers.\($0).enabled=false" } : nil
  }

  /// The names of the MCP servers in the owner's Codex settings, read at each start: they may have added one since.
  static func mcpServers(of cli: String) async throws -> [String] {
    let reader = try await isolatedServer(cli)
    defer { reader.kill() }
    return try await CodexSession.mcpServers(reader)
  }

  /// The names in `codex features list`: the first word of each line.
  static func features(_ output: String) -> Set<String> {
    Set(output.split(separator: "\n").compactMap { $0.split(separator: " ").first.map(String.init) })
  }

  /// A model id as OpenAI writes them. Anything else never reaches the program.
  static func isModelID(_ model: String) -> Bool {
    model.range(of: #"^[A-Za-z0-9][A-Za-z0-9._:-]*$"#, options: .regularExpression) != nil
  }

  /// The number in the name Codex gives itself: "sosia/0.180.0-alpha.5.1 (Mac OS …)".
  static func version(userAgent: String?) -> String {
    userAgent?.range(of: #"[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9.-]*"#, options: .regularExpression)
      .flatMap { range in userAgent.map { String($0[range]) } } ?? ""
  }

  /// One folder for a run, empty, as every program's and conversation's working directory.
  static let folder = BrainFolder()

  /// Starts `codex` with a session's arguments.
  typealias Start = @Sendable (_ arguments: [String]) throws -> any LineTransport

  static func start(_ cli: String) -> Start {
    { arguments in
      try ChildProcess(
        executable: cli, arguments: arguments,
        environment: environment(parent: ProcessInfo.processInfo.environment, cli: cli),
        directory: try folder.workingDirectory().path)
    }
  }

  /// The features of the program at `cli`, read once a run for each version of the file. Throws `NotReady` for one
  /// too old to list them.
  static func features(of cli: String) async throws -> Set<String> {
    // Of the program itself: a link to it keeps its own date when the program is updated.
    let file = URL(fileURLWithPath: cli).resolvingSymlinksInPath().path
    let changed = try? FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date
    let key = "\(file)@\(changed?.timeIntervalSince1970 ?? 0)"
    if let known = knownFeatures.withLock({ $0[key] }) { return known }
    let output = try await ChildProcess.output(
      of: cli, ["features", "list"], environment: environment(parent: ProcessInfo.processInfo.environment, cli: cli),
      directory: try folder.workingDirectory().path, timeout: .seconds(15))
    let features = try listed(output.text, status: output.status)
    knownFeatures.withLock { $0[key] = features }
    return features
  }

  private static let knownFeatures = Mutex<[String: Set<String>]>([:])

  /// The features in a whole, good list. One cut short would leave the second fence off without a word.
  static func listed(_ text: String, status: Int32) throws -> Set<String> {
    // What it exits with when it doesn't know the command.
    if status == 2 { throw CodexSession.NotReady.tooOld(version: "") }
    let features = features(text)
    guard status == 0, features.contains("shell_tool") else { throw AppServer.Failure(message: "no list of features") }
    return features
  }

  /// Starts the program at `cli` with every tool of its own off.
  static func isolatedServer(_ cli: String) async throws -> AppServer {
    guard let arguments = arguments(.isolated, features: try await features(of: cli)) else {
      throw AppServer.Failure(message: "no arguments")
    }
    return AppServer(try start(cli)(arguments))
  }

  /// How one program stands. `state` is nil when it couldn't be found out this time.
  struct Found: Equatable {
    var cli: String?
    var state: PlanState?
    /// Why it can't be used, to be spoken.
    var words = CodexWords.notStarting
  }

  /// The first program that is ready, or how the best of them stands.
  static func find() async -> Found {
    var found: [Found] = []
    for cli in candidates() {
      let one = await state(of: cli)
      if case .ready = one.state { return one }
      found.append(one)
    }
    return best(of: found)
  }

  /// Of programs that aren't ready. Signed out is nearer to ready than too old: the login is shared by every copy.
  static func best(of found: [Found]) -> Found {
    guard let first = found.first else { return Found(state: .notInstalled, words: CodexWords.missing) }
    return found.first { $0.state == .signedOut } ?? found.first { $0.state != nil } ?? first
  }

  /// Starts the program at `cli`, tries an isolated conversation and stops it again. No model is asked.
  private static func state(of cli: String) async -> Found {
    do {
      let server = try await isolatedServer(cli)
      defer { server.kill() }
      return Found(cli: cli, state: .ready(plan: try await CodexSession.open(server, model: standardModel).plan))
    } catch let problem as CodexSession.NotReady {
      return Found(state: problem.state, words: problem.words)
    } catch {
      return Found()
    }
  }
}
