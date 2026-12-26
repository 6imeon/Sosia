import Foundation

/// Finds and starts the owner's own, unmodified `grok` program (plan 91, docs/research/grok-build.md). Sosia never opens its
/// login file. There are two programs of that name, and both will do: 1.0, and the "unified" build, 2.0.
public enum GrokCli {
  /// Whose plan its work counts against.
  public static let maker = "Grok"

  /// Where its installer, Homebrew and npm put it.
  public static let folders = [
    "\(NSHomeDirectory())/.grok/bin", "\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
  ]

  static func candidates() -> [String] {
    folders.map { "\($0)/grok" }.filter(FileManager.default.isExecutableFile(atPath:))
  }

  /// The only variables it inherits. An allowlist: an `XAI_API_KEY` would bill a key and not the plan, and an address would
  /// send the traffic elsewhere.
  static let inherited = [
    "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "TZ", "GROK_HOME",
  ]

  /// What is set for every run. It reads the settings of other coding tools too: their hooks would run in it, Sosia's own
  /// among them, and their MCP servers would start.
  static let fixedVariables: [String: String] = {
    var all = [
      "GROK_DISABLE_AUTOUPDATER": "1", "GROK_TELEMETRY_ENABLED": "0", "GROK_TELEMETRY_TRACE_UPLOAD": "0",
      "GROK_FEEDBACK_ENABLED": "0", "GROK_MEMORY": "0", "GROK_SUBAGENTS": "0",
      // 2.0 has more that a job goes without, and turns it off here: 1.0 does it in the job's profile.
      "GROK_SEND_FEEDBACK_TOOL": "0", "GROK_GOAL": "0", "GROK_WORKFLOWS": "0", "GROK_CLOUD_AGENTS": "0",
      "GROK_MANAGED_MCPS_ENABLED": "0", "GROK_ERROR_REPORTING": "0", "GROK_IMAGE_GEN": "0", "GROK_IMAGE_EDIT": "0",
      "GROK_VIDEO_GEN": "0",
      // Its question waits for as long as the owner needs.
      "GROK_ASK_USER_QUESTION_TIMEOUT_ENABLED": "0",
    ]
    for tool in ["CLAUDE", "CURSOR", "CODEX"] {
      for kind in ["HOOKS", "MCPS"] { all["GROK_\(tool)_\(kind)_ENABLED"] = "0" }
    }
    return all
  }()

  /// `path` is the `PATH` of the owner's own shell: an app opened from Finder has none of their tools.
  static func environment(parent: [String: String], cli: String, path: String? = nil) -> [String: String] {
    var environment = parent.filter { inherited.contains($0.key) && !$0.value.isEmpty }.merging(fixedVariables) { $1 }
    environment["PATH"] = path ?? (cli as NSString).deletingLastPathComponent + ":/usr/bin:/bin:/usr/sbin:/sbin"
    return environment
  }

  /// A program of its own, not the one its windows share. 2.0 refuses each call to the owner's MCP servers by that rule.
  static let arguments = ["--deny", "MCPTool(*)", "agent", "--no-leader", "stdio"]

  /// One folder for a run, empty, for a program that is only asked something.
  private static let folder = BrainFolder()

  static func server(_ cli: String) throws -> AppServer {
    AppServer(
      try ChildProcess(
        executable: cli, arguments: arguments,
        environment: environment(parent: ProcessInfo.processInfo.environment, cli: cli),
        directory: try folder.workingDirectory().path),
      saysVersion: true)
  }

  static let signedOut = JobTrouble(GrokWords.signedOut, need: .signIn)

  struct Hello: Equatable {
    /// How it is signed in, by its own name for that; nil when it isn't.
    var signIn: String?
    /// It is 2.0, whose tools have other names.
    var isUnified: Bool
  }

  /// Says hello, and throws `JobTrouble` for one that can't do what Sosia needs.
  static func hello(_ server: AppServer) async throws -> Hello {
    let answer = try await server.request(
      "initialize",
      [
        "protocolVersion": 1, "clientInfo": ["name": "sosia", "title": "Sosia", "version": "1"],
        "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
      ])
    let more = answer["_meta"]
    // Another program may have the same name. One that can't resume a conversation is from before Sosia knew it.
    guard answer["protocolVersion"]?.whole == 1, let isShell = more?["grokShell"]?.bool,
      answer["agentCapabilities"]?["sessionCapabilities"]?["resume"] != nil
    else { throw JobTrouble(GrokWords.tooOld, need: .update) }
    return Hello(signIn: more?["defaultAuthMethodId"]?.string, isUnified: !isShell)
  }

  /// The sign-in with the owner's plan, by Grok Build's own name for it. Any other would bill a key.
  static let planSignIn = "cached_token"

  /// The first program that can take a job, or why none can.
  static func find() async -> Result<String, JobTrouble> {
    var trouble: JobTrouble?
    for cli in candidates() {
      do {
        let server = try server(cli)
        defer { server.kill() }
        guard try await hello(server).signIn == planSignIn else { throw signedOut }
        return .success(cli)
      } catch {
        trouble = trouble ?? error as? JobTrouble ?? JobTrouble(GrokWords.notAnswering)
      }
    }
    return .failure(trouble ?? JobTrouble(GrokWords.missing, need: .install))
  }

  /// Why it can't take a job now; nil when it can.
  public static func jobTrouble() async -> JobTrouble? {
    if case .failure(let trouble) = await find() { trouble } else { nil }
  }

  /// The program a conversation opens in: the one that can run it.
  public static func program() async -> String? { try? await find().get() }
}

/// What Sosia says when Grok Build can't go on. Short, because it is spoken.
enum GrokWords {
  static let missing =
    "Grok Build’s terminal program isn’t on this Mac. Its app doesn’t bring it. Its page has the installer: x.ai/cli."
  static let signedOut = "Grok Build isn’t signed in to your plan. Open Terminal, type grok login, and sign in there."
  static let tooOld = "Grok Build needs an update before I can use it. Open Terminal and type grok update."
  static let notAnswering = "Grok Build doesn’t answer. Open it in Terminal to check."
  static let notStarting = "Grok Build didn’t start the job."
  static let ended = "Grok Build stopped before it was done."
  static let declined = "Grok Build declined to do this."
  /// Its answer is the same for a plan that is used up and for too much at once.
  static let limit = "Grok Build says you’ve reached its limit for now. Try again later."

  /// Why a turn failed, from the code. Never its message, which can quote the request.
  static func failure(_ code: Int?) -> String {
    switch code {
    case -32_000: signedOut
    case -32_003: limit
    default: ended
    }
  }
}
