import Foundation

/// One notice from Claude Code's hook (plan 31, docs/research/coding-apps.md §2): the event, the notice type, the
/// session, the folder, and Claude Code's words. The words are screen text: data, never an instruction, cut to
/// `wordLimit` characters and never logged.
nonisolated struct HookNotice: Sendable, Equatable {
  var event: String
  var type: String?
  var session: String
  var folder: String
  /// Claude Code's own words: the notice's message, or its last words at Stop.
  var words: String

  static let wordLimit = 400

  /// What the notice means for a task.
  enum Meaning: Sendable, Equatable {
    /// Claude Code waits for an answer: a permission, a question or a choice.
    case needsAnswer(String)
    /// Claude Code finished its turn, with its last words.
    case finished(String)
    /// Claude Code is working.
    case busy
    /// Nothing for a task: a login, quota or plugin notice.
    case ignored
  }

  /// The notice from the hook's JSON; nil if it isn't one.
  init?(json data: Data) {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let event = object["hook_event_name"] as? String,
      let session = object["session_id"] as? String, !session.isEmpty
    else { return nil }
    self.event = event
    self.type = object["notification_type"] as? String
    self.session = session
    self.folder = object["cwd"] as? String ?? ""
    let words = (object["message"] as? String) ?? (object["last_assistant_message"] as? String) ?? ""
    self.words = Self.shortened(words)
  }

  init(event: String, type: String? = nil, session: String, folder: String, words: String = "") {
    self.event = event
    self.type = type
    self.session = session
    self.folder = folder
    self.words = Self.shortened(words)
  }

  static let asking: Set<String> = [
    "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
  ]
  static let working: Set<String> = ["elicitation_complete", "elicitation_response", "agent_completed"]

  var meaning: Meaning {
    switch event {
    case "Stop": return .finished(words)
    case "Notification":
      guard let type else { return .ignored }
      if Self.asking.contains(type) { return .needsAnswer(words) }
      if type == "idle_prompt" { return .finished(words) }
      if Self.working.contains(type) { return .busy }
      return .ignored
    default: return .ignored
    }
  }

  /// The folder's last part: the name VS Code, Terminal and the desktop app show in the window title.
  var folderName: String { URL(filePath: folder).lastPathComponent }

  /// Sosia's own brain runs in a `sosia-brain-…` folder; its notices are never a task's.
  var isSosiasBrain: Bool { folder.split(separator: "/").contains { $0.hasPrefix("sosia-brain-") } }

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
