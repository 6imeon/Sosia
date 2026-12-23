// Adapted from Lathe: shell/Sources/LatheCore/ClaudeCli.swift (find, version comparison, the environment
// allowlist, the empty working directory, the version and sign-in reads). Sosia's flags differ: one long-lived
// conversation with Sosia's tools over the in-process `sdk` channel, and no relay (docs/research/
// claude-code-brain.md, "Fixed flags for Path A").
import Foundation
import Synchronization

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
  static let maker = "Claude"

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
    let fixed = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    let onPath = (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/claude" }
    return (fixed + onPath).first(where: isExecutable)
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
  /// `webTools` is for a research session (plan 32): its only built-in tools are web search and web fetch, which
  /// `--restricted` leaves on only because `--tools` names them. It has no shell, files or screen.
  ///
  /// With no `effort`, no `--effort` is passed: some models have no effort setting (research model-list.md §1).
  public static func arguments(
    model: String, effort: Effort?, systemPromptFile: String, maxTurns: Int = 60, webTools: Bool = false
  ) -> [String] {
    let builtIn = webTools ? Self.webToolNames.joined(separator: ",") : ""
    let allowed = (webTools ? Self.webToolNames : []) + ["mcp__\(serverName)__*"]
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

  /// A research session's built-in tools (plan 32).
  public static let webToolNames = ["WebSearch", "WebFetch"]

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

  /// Runs the CLI for a short read (version, sign-in) under the allowlist, in `directory`. Gives up after
  /// `timeout`.
  static func read(
    _ cli: String, _ arguments: [String], environment: [String: String], directory: String, timeout: Duration
  ) async throws -> String {
    let child = try ChildProcess(
      executable: cli, arguments: arguments, environment: environment, directory: directory)
    let timer = Task {
      try await Task.sleep(for: timeout)
      child.kill()
    }
    defer { timer.cancel() }
    var output: [String] = []
    for await line in child.lines { output.append(line) }
    return output.joined(separator: "\n")
  }

  /// The CLI's version. Read under the same allowlist as the brain, so a CLI that needs `node` next to it finds it.
  public static func version(
    of cli: String, directory: String, parent: [String: String] = ProcessInfo.processInfo.environment
  ) async throws -> String {
    let output = try await read(
      cli, ["--version"], environment: environment(parent: parent, cli: cli), directory: directory,
      timeout: .seconds(15))
    guard let version = parseVersion(output) else { throw BrainFailure(PlanWords.missing) }
    return version
  }

  /// Whether the CLI is signed in. `auth status --json` exits with an error when signed out, so its output is read
  /// either way. Only `loggedIn` and the plan's kind are kept.
  public static func signIn(
    _ cli: String, directory: String, parent: [String: String] = ProcessInfo.processInfo.environment
  ) async -> PlanSignIn {
    let output = try? await read(
      cli, ["auth", "status", "--json"], environment: environment(parent: parent, cli: cli), directory: directory,
      timeout: .seconds(15))
    return PlanSignIn(statusOutput: output ?? "")
  }

  /// Everything that must hold before the brain starts: installed, new enough, signed in. Returns the CLI's path,
  /// or throws `BrainFailure` with the words to say.
  public static func verifiedPath(folder: BrainFolder) async throws -> String {
    let directory = try folder.workingDirectory().path
    return try await verify(
      cli: find(), version: { try await version(of: $0, directory: directory) },
      signedIn: { await signIn($0, directory: directory).signedIn })
  }

  /// The checks of `verifiedPath`, with the reads passed in so they can be tested.
  static func verify(
    cli: String?, version: (String) async throws -> String, signedIn: (String) async -> Bool
  ) async throws -> String {
    let state = try await check(
      cli: cli, version: version, signIn: { PlanSignIn(signedIn: await signedIn($0), plan: nil) })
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
    cli: String?, version: (String) async throws -> String, signIn: (String) async -> PlanSignIn
  ) async throws -> PlanState {
    guard let cli else { return .notInstalled }
    let version = try await version(cli)
    guard compareVersions(version, minimumVersion) >= 0 else { return .tooOld(version: version) }
    let signIn = await signIn(cli)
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
      signIn: { await signIn($0, directory: directory) })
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

/// The brain's folders for one app run: an empty working directory for the CLI, and a separate folder for the
/// system prompt file. The working directory stays the same all run, because the CLI writes it into every
/// request and a new one would change the cached prefix; it is replaced if anything lands in it.
public final class BrainFolder: Sendable {
  private let root: URL
  private let current = Mutex<URL?>(nil)

  public init(root: URL = FileManager.default.temporaryDirectory.appending(path: "sosia-brain-\(UUID().uuidString)")) {
    self.root = root
  }

  public func workingDirectory() throws -> URL {
    try current.withLock { current in
      let manager = FileManager.default
      if let directory = current, (try? manager.contentsOfDirectory(atPath: directory.path))?.isEmpty == true {
        return directory
      }
      let made = root.appending(path: "cwd-\(UUID().uuidString)", directoryHint: .isDirectory)
      try manager.createDirectory(at: made, withIntermediateDirectories: true)
      current = made
      return made
    }
  }

  /// Writes the system prompt to a file outside the working directory, and returns its path.
  public func writeSystemPrompt(_ text: String) throws -> String {
    let folder = root.appending(path: "prompt", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "system.md")
    try Data(text.utf8).write(to: file, options: .atomic)
    return file.path
  }

  /// The system prompt bundled with the brain.
  public static func bundledSystemPrompt() throws -> String {
    try bundledPrompt(named: "system")
  }

  /// A prompt bundled with the brain: `system` for the conductor, `task` for a background task (plan 30),
  /// `research` for a research session (plan 32).
  public static func bundledPrompt(named name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: "md") else {
      throw BrainFailure("The brain's system prompt is missing from the app.")
    }
    return try String(contentsOf: url, encoding: .utf8)
  }
}
