import Foundation

/// A coding agent's own, unmodified program that Sosia drives by ACP (plan 94, docs/research/opencode-and-hermes.md):
/// OpenCode or Hermes. What one does in its own way is a value here or, where only one says it, read by its own name in `AcpJobReader`. Sosia never opens its
/// files of keys and sign-ins.
public struct AcpProgram: Sendable {
  /// What Sosia says when it can't go on. Short, because it is spoken.
  struct Words: Sendable {
    var missing, signedOut, tooOld, notAnswering, notStarting, ended, declined, limit: String
    /// A turn failed, and it doesn't say why.
    var failed: String
    /// Its program went without a word.
    var lost: String
  }

  /// How the owner's new words reach it while it works.
  enum Steering: Sendable {
    /// A request of its own, which says when there is no turn to read them.
    case request(String)
    /// A prompt that begins with this. It writes a line back that is nobody's, beginning with `echo`.
    case command(String, echo: String)
  }

  /// Where its installers put it.
  public let folders: [String]
  let name: String
  let arguments: [String]
  /// The only variables it inherits, beside `everyone`. An allowlist: a key among the rest would be used, and billed.
  let inherited: [String]
  /// What is set for every run.
  let fixedVariables: [String: String]
  let words: Words
  let steering: Steering
  /// Its list of steps, as the brief names it.
  let listTool: String
  /// How it may ask the owner.
  let asking: String
  /// More for its brief.
  let brief: [String]
  /// The brief goes as a file beside the words. For one that would show it as an attachment, it stands before them.
  let hidesBrief: Bool
  /// How it is set to work by itself, when it doesn't already.
  let mode: String?
  /// The command that names a conversation, for one that has no request for it.
  let naming: String?
  /// The tokens it tells are the whole conversation's. Otherwise they are the last turn's.
  let countsAll: Bool
  /// A no to a step ends its turn, and the job, unless it is told to go on.
  let stopsAtNo: Bool
  /// The work is another program's, which it only shows and which others may use: Stop asks that one to end the turn, and
  /// nothing more is killed.
  let worksElsewhere: Bool
  /// Throws `JobTrouble` for an answer to `initialize` from one that can't do what Sosia needs.
  let check: @Sendable (JSONValue, Words) throws -> Void
  /// Whether a failure says that the conversation isn't there any more.
  let isGone: @Sendable (AppServer.Failure) -> Bool

  static let everyone = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "TZ"]

  /// `path` is the `PATH` of the owner's own shell: an app opened from Finder has none of their tools.
  func environment(parent: [String: String], cli: String, path: String? = nil) -> [String: String] {
    var environment = parent.filter { (Self.everyone + inherited).contains($0.key) && !$0.value.isEmpty }
      .merging(fixedVariables) { $1 }
    environment["PATH"] = path ?? (cli as NSString).deletingLastPathComponent + ":/usr/bin:/bin:/usr/sbin:/sbin"
    return environment
  }

  func candidates() -> [String] {
    folders.map { "\($0)/\(name)" }.filter(FileManager.default.isExecutableFile(atPath:))
  }

  /// One folder for a run, empty, for a program that is only asked something.
  private static let folder = BrainFolder()

  func server(_ cli: String) throws -> AppServer {
    AppServer(
      try ChildProcess(
        executable: cli, arguments: arguments,
        environment: environment(parent: ProcessInfo.processInfo.environment, cli: cli),
        directory: try Self.folder.workingDirectory().path),
      saysVersion: true)
  }

  /// Says hello, and throws `JobTrouble` for one that can't take a job. It may ask the owner by a form.
  func hello(_ server: AppServer) async throws {
    let answer = try await server.request(
      "initialize",
      [
        "protocolVersion": 1, "clientInfo": ["name": "sosia", "title": "Sosia", "version": "1"],
        "clientCapabilities": [
          "fs": ["readTextFile": false, "writeTextFile": false], "terminal": false, "elicitation": ["form": [:]],
        ],
      ])
    guard answer["protocolVersion"]?.whole == 1, answer["agentCapabilities"]?["sessionCapabilities"]?["resume"] != nil
    else { throw JobTrouble(words.tooOld, need: .update) }
    try check(answer, words)
  }

  /// The first program that can take a job, or why none can.
  func find() async -> Result<String, JobTrouble> {
    var trouble: JobTrouble?
    for cli in candidates() {
      do {
        let server = try server(cli)
        defer { server.kill() }
        try await hello(server)
        return .success(cli)
      } catch {
        trouble = trouble ?? error as? JobTrouble ?? JobTrouble(words.notAnswering)
      }
    }
    return .failure(trouble ?? JobTrouble(words.missing, need: .install))
  }

  /// Why it can't take a job now; nil when it can.
  public func jobTrouble() async -> JobTrouble? {
    if case .failure(let trouble) = await find() { trouble } else { nil }
  }

  /// The program a conversation opens in: the one that can run it.
  public func program() async -> String? { try? await find().get() }

  /// The conversations used in the last `span`, latest first. No model is asked and no message is read.
  public func conversations(within span: TimeInterval, now: Date = .now) async -> SavedListing {
    let programs = candidates()
    for cli in programs {
      guard let server = try? server(cli) else { continue }
      defer { server.kill() }
      if (try? await hello(server)) != nil,
        let all = try? await SavedConversation.list(server, since: now.addingTimeInterval(-span))
      {
        return .listed(all)
      }
    }
    return programs.isEmpty ? .notInstalled : .failed
  }

  /// Starts a job, or with `session` carries on the conversation of that number. `tokens` is what it has used so far; nil
  /// when Sosia no longer knows, and then none are told, as any count would be wrong.
  @concurrent public func start(
    session: ConversationNumber?, name: String, words: String, folder: URL, origin: ProjectOrigin, tokens: Int?
  ) async throws -> any AgentWork {
    let cli: String
    switch await find() {
    case .success(let found): cli = found
    case .failure(let trouble): throw BrainFailure(trouble.words)
    }
    let path = await LoginPath.shared.value
    // The owner may have pressed Stop meanwhile.
    try Task.checkCancellation()
    let child: ChildProcess
    do {
      child = try ChildProcess(
        executable: cli, arguments: arguments,
        environment: environment(parent: ProcessInfo.processInfo.environment, cli: cli, path: path),
        directory: folder.path)
    } catch { throw BrainFailure(self.words.notStarting) }
    if !worksElsewhere { child.followAll() }
    return try await AcpJob.open(
      child, self, session: session, name: name, words: words, folder: folder, origin: origin, tokens: tokens,
      end: ending(child))
  }

  /// Ends its program: with all it started, unless that isn't its own.
  func ending(_ child: ChildProcess) -> @Sendable () -> Void {
    guard worksElsewhere else { return { child.killAll() } }
    return {
      // It goes by itself once nothing more can come. What it was told last is on its way first.
      child.closeInputAtOnce()
      Task.detached {
        try? await Task.sleep(for: .seconds(10))
        if !child.hasExited { child.kill() }
      }
    }
  }

  func brief(_ origin: ProjectOrigin) -> String {
    ([
      JobBrief.opening + JobBrief.about(origin),
      "- First list the steps with \(listTool): three to eight, each a few plain words. Keep their state right as you go.",
      "- Ask only what you can't decide yourself, \(asking)", JobBrief.commits(origin),
    ] + brief + [JobBrief.closing]).joined(separator: "\n")
  }

  /// A message of the owner's. A conversation keeps the brief it was begun with.
  func prompt(_ text: String, brief: String? = nil) -> JSONValue {
    // Words that begin with a slash would be a command to it.
    let text = text.trimmingPrefix(while: \.isWhitespace).hasPrefix("/") ? "The owner says: " + text : text
    let block = { (text: String) -> JSONValue in ["type": "text", "text": .string(text)] }
    guard let brief else { return [block(text)] }
    guard hidesBrief else { return [block(brief + "\n\nThe job:\n" + text)] }
    let file: JSONValue = ["uri": "sosia://brief", "mimeType": "text/plain", "text": .string(brief)]
    return [["type": "resource", "resource": file], block(text)]
  }
}
