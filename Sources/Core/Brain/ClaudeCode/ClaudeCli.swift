// Adapted from Lathe: shell/Sources/LatheCore/ClaudeCli.swift (find, version comparison, the environment
// allowlist, the version and sign-in reads; the empty working directory is in BrainFolder.swift). Sosia's flags differ: one long-lived
// conversation with Sosia's tools over the in-process `sdk` channel, and no relay (docs/research/
// claude-code-brain.md, "Fixed flags for Path A").
import Foundation

/// Finding the unmodified `claude` CLI, and the fence it runs inside.
///
/// The CLI runs on this Mac. Its own tools are off by flags (`arguments`), its environment is an allowlist
/// (`environment`), and it runs in an empty folder. The Claude login stays inside the CLI: Sosia never reads,
/// stores or forwards it (SPEC §11).
public enum ClaudeCli {
  /// The oldest CLI the measurements and the live gate ran on.
  public static let minimumVersion = "2.1.286"
  /// The model Sosia starts with, before the owner picks one: the CLI's own default when it was chosen. Only a first
  /// choice; the settings offer whatever the account has (research model-list.md §4).
  public static let standardModel = "claude-opus-5-5"
  /// Who answers, for a sentence.
  public static let maker = "Claude"

  /// The in-process MCP server Sosia's tools sit behind. Its tools reach the model as `mcp__sosia__<name>`.
  public static let serverName = "sosia"

  /// Whether `model` is a full model id such as `claude-opus-5-5`. Aliases (`opus`, `default`) are refused: the
  /// model they name changes under us (research §1).
  public static func isFullModelID(_ model: String) -> Bool {
    model.range(of: #"^claude-[a-z0-9][a-z0-9.-]{0,98}$"#, options: .regularExpression) != nil
  }

  /// The CLI's path: the installer's place, then Homebrew's, then `PATH`.
  public static func find(
    environment: [String: String] = ProcessInfo.processInfo.environment, home: String = NSHomeDirectory(),
    isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
  ) -> String? {
    let fixed = folders(home: home).map { "\($0)/claude" }
    let onPath = (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/claude" }
    return (fixed + onPath).first(where: isExecutable)
  }

  public static func folders(home: String = NSHomeDirectory()) -> [String] {
    ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
  }

  /// -1, 0 or 1, over dotted numbers.
  public static func compareVersions(_ a: String, _ b: String) -> Int {
    let left = a.split(separator: ".").map { Int($0) ?? 0 }
    let right = b.split(separator: ".").map { Int($0) ?? 0 }
    for index in 0..<max(left.count, right.count) {
      let difference = (index < left.count ? left[index] : 0) - (index < right.count ? right[index] : 0)
      if difference != 0 { return difference < 0 ? -1 : 1 }
    }
    return 0
  }

  /// The version number in `claude --version` output, such as "2.1.286 (Claude Code)".
  public static func parseVersion(_ output: String) -> String? {
    output.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression).map { String(output[$0]) }
  }

  /// The CLI's arguments. Every flag is part of the fence, not a preference:
  /// - `--tools ""`, `--restricted`: the CLI's own tools (shell, files, web) are off;
  /// - `--setting-sources ""`, `--strict-mcp-config`: the owner's settings, hooks, CLAUDE.md and MCP servers don't
  ///   load; only Sosia's server does;
  /// - `--settings '{"disableAllHooks":true}'`: hooks from the owner's own settings don't run, a second fence
  ///   beside `--setting-sources ""`, so Sosia's Claude Code hook (plan 31) never fires for its own brain;
  /// - `--allowedTools`, `--permission-mode dontAsk`, `--permission-prompts none`: Sosia's tools run without a
  ///   prompt (Sosia's own confirm gate does that job), and nothing else may;
  /// - `--no-session-persistence`: no transcript or image is written to disk (SPEC §11).
  ///
  /// `webTools` is for a session that reads the web: search and fetch for research (plan 32), search alone for flight prices
  /// (plan 60). They are its only built-in tools, which `--restricted` leaves on only because `--tools` names them. It has no shell, files or screen.
  ///
  /// With no `effort`, no `--effort` is passed: some models have no effort setting (research model-list.md §1).
  public static func arguments(
    model: String, effort: Effort?, systemPromptFile: String, maxTurns: Int = 60, webTools: WebTools = .none
  ) -> [String] {
    let web = webToolNames(webTools)
    let builtIn = web.joined(separator: ",")
    let allowed = web + ["mcp__\(serverName)__*"]
    return [
      "-p",
      "--model", model,
      "--input-format", "stream-json",
      "--output-format", "stream-json",
      "--verbose",
      "--include-partial-messages",
      "--tools", builtIn,
      "--restricted",
      "--setting-sources", "",
      "--settings", #"{"disableAllHooks":true}"#,
      "--strict-mcp-config",
      "--mcp-config", #"{"mcpServers":{"\#(serverName)":{"type":"sdk","name":"\#(serverName)"}}}"#,
      "--allowedTools", allowed.joined(separator: ","),
      "--permission-mode", "dontAsk",
      "--permission-prompts", "none",
      "--system-prompt-file", systemPromptFile,
      "--system-prompt-snapshot", "off",
      "--disable-slash-commands",
      "--no-session-persistence",
      "--max-turns", String(maxTurns),
    ] + (effort.map { ["--effort", $0.rawValue] } ?? [])
  }

  /// The CLI's own tools a session has (plans 32 and 60).
  static func webToolNames(_ tools: WebTools) -> [String] {
    switch tools {
    case .none: []
    case .search: ["WebSearch"]
    case .searchAndFetch: ["WebSearch", "WebFetch"]
    }
  }

  /// The only variables the CLI inherits.
  ///
  /// An allowlist, not a scrub: a CLI started from inside a Claude Code session would inherit that session's
  /// `CLAUDE_CODE_*` variables; an `ANTHROPIC_API_KEY` would bill a key instead of the plan; and an
  /// `ANTHROPIC_BASE_URL` or proxy variable would send the traffic elsewhere. A denylist has to know every such
  /// name in advance.
  static let inherited = [
    "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "TZ",
    "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR",
  ]

  /// Set to 1 for the CLI: no update checks, error reports or `/bug`, since Sosia runs the CLI the owner keeps up to
  /// date. None is an `ANTHROPIC_*` variable.
  ///
  /// Usage reporting stays on, as in the owner's own Claude Code (plan 43): with `DISABLE_TELEMETRY` or
  /// `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` set, the CLI offers only its built-in list of one model per family
  /// (research model-list.md §1).
  static let quietSwitches = ["DISABLE_AUTOUPDATER", "DISABLE_ERROR_REPORTING", "DISABLE_BUG_COMMAND"]

  /// The allowlist, plus `PATH` with the CLI's folder first. The CLI reads the keychain through system programs,
  /// and an app opened from Finder has almost no `PATH`.
  ///
  /// `terminalTools` are Sosia's tools after which a turn may end without words (plan 33). The CLI otherwise adds
  /// a "no visible output" prompt when a turn ends silently after a step, which costs a model round of about a
  /// second (docs/research/latency.md §4). The variable is not in Claude Code's published docs; an older or newer
  /// CLI that ignores it only brings the extra round back.
  public static func environment(
    parent: [String: String], cli: String, terminalTools: [String] = []
  ) -> [String: String] {
    var environment: [String: String] = [:]
    for name in inherited {
      if let value = parent[name], !value.isEmpty { environment[name] = value }
    }
    let directory = (cli as NSString).deletingLastPathComponent
    environment["PATH"] =
      directory + ":" + (parent["PATH"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/bin:/bin:/usr/sbin:/sbin")
    for name in quietSwitches { environment[name] = "1" }
    if !terminalTools.isEmpty {
      environment["CLAUDE_CODE_TERMINAL_MCP_TOOLS"] = terminalTools.map { "mcp__\(serverName)__\($0)" }
        .joined(separator: ",")
    }
    return environment
  }

  /// The CLI's version. Read under the same allowlist as the brain, so a CLI that needs `node` next to it finds it.
  public static func version(
    of cli: String, directory: String, parent: [String: String] = ProcessInfo.processInfo.environment
  ) async throws -> String {
    let output = try await ChildProcess.output(
      of: cli, ["--version"], environment: environment(parent: parent, cli: cli), directory: directory,
      timeout: .seconds(15)
    ).text
    // It is there, or this wouldn't be asked: slow, or not able to run.
    guard let version = parseVersion(output) else { throw BrainFailure(PlanWords.notStarting) }
    return version
  }

  /// Whether the CLI is signed in. `auth status --json` exits with an error when signed out, so its output is read
  /// either way, and one that says neither, or nothing in time, throws: that isn't signed out. Only `loggedIn` and the plan's
  /// kind are kept.
  public static func signIn(
    _ cli: String, directory: String, parent: [String: String] = ProcessInfo.processInfo.environment
  ) async throws -> PlanSignIn {
    let output = try await ChildProcess.output(
      of: cli, ["auth", "status", "--json"], environment: environment(parent: parent, cli: cli), directory: directory,
      timeout: .seconds(15)
    ).text
    guard JSONValue.parse(output)?["loggedIn"]?.bool != nil else { throw BrainFailure(PlanWords.notStarting) }
    return PlanSignIn(statusOutput: output)
  }

  /// Has the CLI sign in (plan 124): it opens its maker's page in the browser, hears from that page itself and keeps the login. What it
  /// prints is let go unread. True once the CLI says that it is signed in.
  static func logIn(
    _ cli: String? = find(), parent: [String: String] = ProcessInfo.processInfo.environment,
    limit: Duration = .seconds(600)
  ) async -> Bool {
    guard let cli, let directory = try? checkFolder.workingDirectory().path,
      let child = try? ChildProcess(
        executable: cli, arguments: ["auth", "login", "--claudeai"], environment: environment(parent: parent, cli: cli),
        directory: directory)
    else { return false }
    guard await child.finish(within: limit) == 0, !Task.isCancelled else { return false }
    return (try? await signIn(cli, directory: directory, parent: parent).signedIn) ?? false
  }

  /// Everything that must hold before the brain starts: installed, new enough, signed in. Returns the CLI's path,
  /// or throws `BrainFailure` with the words to say.
  public static func verifiedPath(folder: BrainFolder) async throws -> String {
    let directory = try folder.workingDirectory().path
    return try await verify(
      cli: find(), version: { try await version(of: $0, directory: directory) },
      signedIn: { try await signIn($0, directory: directory).signedIn })
  }

  /// Why it can't take a job now; nil when it can.
  public static func jobTrouble() async -> JobTrouble? {
    switch await state() {
    case .ready: nil
    case .notInstalled: JobTrouble(PlanWords.missing, need: .install)
    case .tooOld(let version): JobTrouble(PlanWords.tooOld(version), need: .update)
    case .signedOut: JobTrouble(PlanWords.signedOut, need: .signIn)
    case nil: JobTrouble(PlanWords.notStarting)
    }
  }

  /// The checks of `verifiedPath`, with the reads passed in so they can be tested.
  static func verify(
    cli: String?, version: (String) async throws -> String, signedIn: (String) async throws -> Bool
  ) async throws -> String {
    let state = try await check(
      cli: cli, version: version, signIn: { PlanSignIn(signedIn: try await signedIn($0), plan: nil) })
    switch state {
    case .ready: break
    case .notInstalled: throw BrainFailure(PlanWords.missing)
    case .tooOld(let version): throw BrainFailure(PlanWords.tooOld(version))
    case .signedOut: throw BrainFailure(PlanWords.signedOut)
    }
    // Only a CLI that is there can be ready.
    guard let cli else { throw BrainFailure(PlanWords.missing) }
    return cli
  }

  /// The one set of checks, for the brain and for the settings window.
  private static func check(
    cli: String?, version: (String) async throws -> String, signIn: (String) async throws -> PlanSignIn
  ) async throws -> PlanState {
    guard let cli else { return .notInstalled }
    let version = try await version(cli)
    guard compareVersions(version, minimumVersion) >= 0 else { return .tooOld(version: version) }
    let signIn = try await signIn(cli)
    return signIn.signedIn ? .ready(plan: signIn.plan) : .signedOut
  }

  /// One folder for every settings check of a run, so they don't pile up.
  private static let checkFolder = BrainFolder()

  /// How the CLI stands, for the settings window. Nil when it is there but didn't answer, such as a slow start: that
  /// says nothing about the plan.
  static func state() async -> PlanState? {
    guard let directory = try? checkFolder.workingDirectory().path else { return nil }
    return try? await check(
      cli: find(), version: { try await version(of: $0, directory: directory) },
      signIn: { try await signIn($0, directory: directory) })
  }

  /// What `claude agents --json` gave.
  public enum SessionList: Sendable, Equatable {
    case notInstalled
    case listed(String)
    case failed
  }

  /// The owner's open sessions, as the CLI lists them (plan 87): its documented way for a program outside it. It starts
  /// nothing and uses no tokens. The text holds the owner's folders and names: never log it.
  public static func sessionList() async -> SessionList {
    guard let cli = find() else { return .notInstalled }
    guard let directory = try? checkFolder.workingDirectory().path else { return .failed }
    let parent = ProcessInfo.processInfo.environment
    let output = try? await ChildProcess.output(
      of: cli, ["agents", "--json"], environment: environment(parent: parent, cli: cli), directory: directory,
      timeout: .seconds(5))
    guard let output, output.status == 0 else { return .failed }
    return .listed(output.text)
  }

  /// The version of the CLI on this Mac, for saying which one couldn't be read.
  public static func installedVersion() async -> String? {
    guard let cli = find(), let directory = try? checkFolder.workingDirectory().path else { return nil }
    return try? await version(of: cli, directory: directory)
  }

  /// How the brain's process is started: the CLI, under the allowlist, in the empty working directory.
  struct Launch: Equatable {
    var executable: String
    var environment: [String: String]
    var directory: String
  }

  static func launch(
    cli: String, parent: [String: String], folder: BrainFolder, terminalTools: [String] = []
  ) throws -> Launch {
    Launch(
      executable: cli, environment: environment(parent: parent, cli: cli, terminalTools: terminalTools),
      directory: try folder.workingDirectory().path)
  }
}
