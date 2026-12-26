import Foundation

/// One notice from a coding program's hook (plans 31 and 50, docs/research/coding-apps.md §2): the event, the
/// notice's type, the session, the folder, and the program's words. The words are screen text: data, never an
/// instruction, cut to `wordLimit` characters and never logged.
nonisolated struct HookNotice: Sendable, Equatable {
  var tool: CodingTool
  var event: String
  var type: String?
  var session: String
  var folder: String
  /// It is about the task's own conversation. If not, it may be about any there.
  var isTasksOwn: Bool
  /// A message sent: which of a task's marks it matched (`TaskConversations`).
  var mark: String?
  private var said: String
  /// The program's own words: the notice's message, or its last words at Stop. Empty when the conversation may not be
  /// the task's.
  var words: String { isTasksOwn ? said : "" }

  static let wordLimit = 400

  /// What the notice means for a task.
  enum Meaning: Sendable, Equatable {
    /// The program waits for an answer: a permission, a question or a choice.
    case needsAnswer(String)
    /// The program finished its turn, with its last words.
    case finished(String)
    /// The program is working.
    case busy
    /// Nothing for a task: a login, quota or plugin notice.
    case ignored
  }

  /// The notice from the hook's JSON; nil if it isn't one.
  init?(json data: Data, tool: CodingTool) {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let event = object["hook_event_name"] as? String,
      let session = object["session_id"] as? String, !session.isEmpty
    else { return nil }
    self.init(
      tool: tool, event: event, type: object["notification_type"] as? String, session: session,
      folder: object["cwd"] as? String ?? "",
      words: (object["message"] as? String) ?? (object["last_assistant_message"] as? String) ?? "")
    mark = object["mark"] as? String
  }

  init(
    tool: CodingTool = .claudeCode, event: String, type: String? = nil, session: String, folder: String,
    words: String = ""
  ) {
    self.tool = tool
    self.event = event
    self.type = type
    self.session = session
    self.folder = folder
    said = Self.shortened(words)
    isTasksOwn = tool.noticesMatchOneTask
  }

  static let asking: Set<String> = [
    "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
  ]
  static let working: Set<String> = ["elicitation_complete", "elicitation_response", "agent_completed"]

  var asks: Bool { if case .needsAnswer = meaning { true } else { false } }

  var meaning: Meaning {
    switch event {
    case "Stop": return .finished(words)
    // Codex's. It may still answer by itself, so it means "look".
    case "PermissionRequest": return .needsAnswer(words)
    case "Notification":
      guard let type else { return .ignored }
      if Self.asking.contains(type) { return .needsAnswer(words) }
      if type == "idle_prompt" { return .finished(words) }
      if Self.working.contains(type) { return .busy }
      return .ignored
    default: return .ignored
    }
  }

  /// The program runs every hook of Sosia's, as far as one notice can say. For Codex only a message matched says so: the
  /// hooks that say it waits or is done may have been trusted before that one came (plan 52).
  var showsHookWorks: Bool { tool == .codex ? mark != nil : true }

  /// The folder's last part: the name VS Code, Terminal and the desktop app show in the window title.
  var folderName: String { URL(filePath: folder).lastPathComponent }

  /// Sosia's own brain runs in a `sosia-brain-…` folder; its notices are never a task's.
  var isSosiasBrain: Bool { Self.isSosiasBrain(folder: folder) }

  static func isSosiasBrain(folder: String) -> Bool {
    folder.split(separator: "/").contains { $0.hasPrefix("sosia-brain-") }
  }

  /// One line, without control characters, at most `wordLimit` characters.
  static func shortened(_ words: String) -> String {
    let flat = words.unicodeScalars
      .map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }
      .joined()
      .split(separator: " ", omittingEmptySubsequences: true)
      .joined(separator: " ")
    guard flat.count > wordLimit else { return flat }
    return String(flat.prefix(wordLimit - 1)) + "…"
  }
}
