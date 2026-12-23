import Foundation

/// A coding program that runs hooks of the owner's, so it can tell Sosia when it waits or is done (plans 31 and 50).
/// To add one, add its case here; `HookNotice` reads its events, `CodingRecipe` names its apps and `SosiaSettings` keeps
/// the owner's answer.
nonisolated enum CodingTool: String, Sendable, CaseIterable, Identifiable {
  case claudeCode = "claude"
  case codex

  var id: Self { self }

  var name: String {
    switch self {
    case .claudeCode: "Claude Code"
    case .codex: "Codex"
    }
  }

  /// The owner's file that names the hooks. Both programs take the same shape of JSON.
  var settings: URL {
    switch self {
    case .claudeCode: .homeDirectory.appending(path: ".claude/settings.json")
    // Never `config.toml`, and nothing else in that folder: it holds the login too.
    case .codex: .homeDirectory.appending(path: ".codex/hooks.json")
    }
  }

  /// What Sosia calls that file.
  var file: String {
    switch self {
    case .claudeCode: "Claude Code's settings file"
    case .codex: "Codex's hooks file"
    }
  }

  /// The events Sosia's hook runs on: one for waiting, one for done, and for Codex one for a message sent, which says
  /// which conversation is a task's (plan 52).
  var events: [String] {
    switch self {
    case .claudeCode: ["Notification", "Stop"]
    case .codex: ["UserPromptSubmit", "PermissionRequest", "Stop"]
    }
  }

  var backupName: String {
    switch self {
    case .claudeCode: "settings-backup.json"
    case .codex: "codex-hooks-backup.json"
    }
  }

  /// What the owner does in the program before it runs a new hook. Until then it skips the hook.
  var approval: String? {
    switch self {
    case .claudeCode: nil
    case .codex:
      "In the ChatGPT app, open Settings → Hooks and press Trust on each of Sosia's hooks. Then quit the app and open it again."
    }
  }

  /// What else its hook reads, for the question that asks to add it.
  var alsoReads: String {
    switch self {
    case .claudeCode: ""
    case .codex: ", and checks each message sent there for ones Sosia typed; yours go nowhere"
    }
  }

  /// Its windows are titled with the project's folder, so a notice can be matched to one task and its words passed on.
  /// Codex titles a window with the conversation, so its notice may be about any conversation there, until
  /// `TaskConversations` knows the task's own.
  var noticesMatchOneTask: Bool {
    switch self {
    case .claudeCode: true
    case .codex: false
    }
  }
}
