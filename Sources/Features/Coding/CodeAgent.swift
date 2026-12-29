import AppKit
import Brain
import Foundation
import WidgetFacts

/// The coding agents Sosia hands jobs to and lists: the owner's own Claude Code (plan 87), Codex (plan 88), Grok Build
/// (plan 91), OpenCode and Hermes (plan 94). What is an agent's own is here, so another is another case.
nonisolated enum CodeAgent: String, Sendable, Codable, CaseIterable {
  case claudeCode = "claude"
  case codex
  case grok
  case openCode = "opencode"
  case hermes

  /// The only one there was at first: a job kept with no agent's name is its.
  static let original = CodeAgent.claudeCode

  var mark: WidgetCard.AgentMark {
    switch self {
    case .claudeCode: AgentLook.claudeCode
    case .codex: AgentLook.codex
    case .grok: AgentLook.grok
    case .openCode: AgentLook.openCode
    case .hermes: AgentLook.hermes
    }
  }

  var name: String { mark.name }

  /// Whose plan the work counts against, as its usage is told.
  var maker: String {
    switch self {
    case .claudeCode: ClaudeCli.maker
    case .codex: CodexCli.maker
    case .grok: GrokCli.maker
    case .openCode, .hermes: name
    }
  }

  /// What the starting card says it uses. Grok Build doesn't say when the owner gave a model a key of its own.
  var uses: String {
    switch self {
    case .claudeCode, .codex: "Your \(maker) plan"
    case .grok: "Your \(maker) plan, or your own key if you gave its model one"
    case .openCode: "The model you chose in OpenCode. Some of its free ones may keep what they’re given, to learn from"
    case .hermes: "The model you chose in Hermes"
    }
  }

  /// What the starting card says of how it works.
  /// How it is asked for its steps when it goes on with a conversation.
  var listAgain: String {
    switch self {
    // It keeps its list with the conversation, and Sosia reads it as it does.
    case .claudeCode: "look at your list with TaskList first, then add the steps of this with TaskCreate"
    case .codex, .grok, .openCode, .hermes: "first list the steps of this as you did at the start"
    }
  }

  var way: String {
    switch self {
    case .claudeCode: "By itself, in the background. It runs commands without asking about each"
    case .codex:
      "By itself, in the background. macOS keeps it to its folder, unless Codex’s own reviewer or a rule you saved in Codex allows more"
    case .grok:
      "By itself, in the background. It runs commands without asking about each. A check of its own stops those it finds risky"
    case .openCode: "By itself, in the background. It runs commands without asking about each, and nothing checks them"
    case .hermes:
      "By itself, in the background. It runs commands without asking about each. A check of its own asks you about those it finds risky"
    }
  }

  /// The one Sosia hears from, through its notices, when a session of the owner's waits for them. The others say
  /// nothing of whether one still waits.
  static let waiting = CodeAgent.claudeCode

  /// The same program, as one that runs Sosia's hook; nil for one that has none of Sosia's.
  var tool: CodingTool? {
    switch self {
    case .claudeCode: .claudeCode
    case .codex: .codex
    case .grok, .openCode, .hermes: nil
    }
  }

  /// Its list is of saved conversations, used lately. Claude Code's is of sessions that are open, each in its own window.
  var listsSaved: Bool {
    switch self {
    case .claudeCode: false
    case .codex, .grok, .openCode, .hermes: true
    }
  }

  /// Which of its conversations the list has. Hermes's aren't in it: see `AgentDesk.real`.
  var listed: String {
    switch self {
    case .claudeCode: "open"
    case .codex: "used in the last hour"
    case .grok: "open, or used in the last hour"
    case .openCode, .hermes: "used in the last hour"
    }
  }

  /// The one named, or the first that can take a job, or why none can. Of several, the first that is on this Mac, if one is.
  static func ready(
    _ wanted: CodeAgent?, trouble: (CodeAgent) async -> JobTrouble?
  ) async -> (agent: CodeAgent, trouble: JobTrouble?) {
    let all = wanted.map { [$0] } ?? allCases
    var troubles: [(CodeAgent, JobTrouble)] = []
    for agent in all {
      guard let why = await trouble(agent) else { return (agent, nil) }
      troubles.append((agent, why))
    }
    return troubles.first { $0.1.need == .signIn || $0.1.need == .update } ?? troubles[0]
  }

  /// Starts a run in its folder.
  func start(_ start: HandedStart) async throws -> any AgentWork {
    let resumed = start.isResumed ? start.session : nil
    return switch self {
    case .claudeCode:
      // Its number is given by Sosia.
      try await ClaudeJob.start(
        session: start.session.uuid ?? UUID(), name: start.name, words: start.wordsToSend, folder: start.folder,
        resuming: start.isResumed,
        origin: start.origin, steps: start.steps, tokens: start.tokens, checks: Self.checks)
    case .codex:
      try await CodexJob.start(
        thread: resumed?.uuid, name: start.name, words: start.wordsToSend, folder: start.folder,
        origin: start.origin)
    case .grok:
      try await GrokJob.start(
        session: resumed?.uuid, name: start.name, words: start.wordsToSend, folder: start.folder,
        origin: start.origin, tokens: start.tokens)
    case .openCode: try await run(.openCode, start)
    case .hermes: try await run(.hermes, start)
    }
  }

  private func run(_ program: AcpProgram, _ start: HandedStart) async throws -> any AgentWork {
    try await program.start(
      session: start.isResumed ? start.session : nil, name: start.name, words: start.wordsToSend, folder: start.folder,
      origin: start.origin, tokens: start.tokens)
  }

  /// Where a program is asked for its version.
  private static let checks = BrainFolder()

  /// Why it can't take a job now; nil when it can.
  func trouble() async -> JobTrouble? {
    switch self {
    case .claudeCode: await ClaudeCli.jobTrouble()
    case .codex: await CodexCli.jobTrouble()
    case .grok: await GrokCli.jobTrouble()
    case .openCode: await AcpProgram.openCode.jobTrouble()
    case .hermes: await AcpProgram.hermes.jobTrouble()
    }
  }

  /// Whether the owner has the conversation open: two at once on one lose messages. Codex and OpenCode can't
  /// say. Hermes has one program at work for every window, so nothing is lost there.
  func isOpen(_ session: ConversationNumber) async -> Bool {
    switch self {
    case .claudeCode:
      guard case .sessions(let all) = await AgentDesk.claudeCode.sessions() else { return false }
      return all.contains { session.isWritten($0.id) }
    case .codex, .openCode, .hermes: return false
    case .grok: return GrokCli.open().keys.contains(where: session.isWritten)
    }
  }

  /// It can write `.git`. For one whose fence stops that, Sosia keeps a version when a run ends.
  var commitsItself: Bool {
    switch self {
    case .claudeCode, .grok, .openCode, .hermes: true
    case .codex: false
    }
  }

  /// The app that opens a conversation by its number, when there is one. The others open in Terminal.
  var app: String? {
    guard self == .codex, let link = Self.codexLink(UUID().uuidString) else { return nil }
    return NSWorkspace.shared.urlForApplication(toOpen: link) == nil ? nil : "the ChatGPT app"
  }

  /// Opens a conversation: in the agent's own app when it has one that can, else in Terminal, in its folder. A job's only once
  /// it is over.
  @concurrent func open(_ session: String, in folder: URL) async throws {
    guard let session = ConversationNumber(session)?.text else { return }
    switch self {
    case .claudeCode:
      if let cli = ClaudeCli.find() { try Self.openInTerminal([cli, "--resume", session], in: folder) }
    case .codex:
      if app != nil, let link = Self.codexLink(session) {
        NSWorkspace.shared.open(link)
      } else if let cli = await CodexCli.program() {
        try Self.openInTerminal([cli, "resume", session], in: folder)
      }
    case .grok:
      if let cli = await GrokCli.program() { try Self.openInTerminal([cli, "--resume", session], in: folder) }
    case .openCode:
      if let cli = await AcpProgram.openCode.program() {
        try Self.openInTerminal([cli, "--session", session], in: folder)
      }
    case .hermes:
      if let cli = await AcpProgram.hermes.program() {
        try Self.openInTerminal([cli, "--resume", session], in: folder)
      }
    }
  }

  /// One conversation in the ChatGPT app. Nil for anything but a conversation's number.
  static func codexLink(_ id: String) -> URL? {
    UUID(uuidString: id).flatMap { URL(string: "codex://threads/\($0.uuidString.lowercased())") }
  }

  private static func openInTerminal(_ command: [String], in folder: URL) throws {
    try runInTerminal(
      "cd \(quoted(folder.path)) || exit 1\nexec \(command.map(quoted).joined(separator: " "))")
  }

  /// Runs lines of the shell in a window of Terminal's own, where the owner sees them.
  static func runInTerminal(_ lines: String) throws {
    let script = "#!/bin/zsh -l\nrm -f -- \"$0\"\n\(lines)\n"
    let file = FileManager.default.temporaryDirectory.appending(path: "Sosia \(UUID().uuidString).command")
    try Data(script.utf8).write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    guard NSWorkspace.shared.open(file) else { throw CocoaError(.fileReadUnknown) }
  }

  /// One word for the shell, whatever is in it.
  static func quoted(_ text: String) -> String { "'" + text.replacing("'", with: "'\\''") + "'" }
}
