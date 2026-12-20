import Foundation

/// How a background task works in a coding app (plan 31, docs/research/coding-apps.md): where to look, how to send,
/// and how the app looks when busy, asking or finished. Plain lines for the task's first message; the task still
/// looks before it acts. To be checked against the real apps by hand (plan 31).
nonisolated struct CodingRecipe: Sendable, Equatable {
  /// The apps it is for.
  var bundleIDs: Set<String>
  var name: String
  /// The lines the task reads.
  var lines: [String]
  /// Claude Code runs here, so its own hook can say when it waits or is done.
  var claudeCode: Bool
  /// The app's own names as its window titles show them, taken out before a title is matched with a folder.
  var titleNames: [String] = []

  /// The recipe for an app, if there is one.
  static func forApp(_ bundleID: String?) -> CodingRecipe? {
    guard let bundleID else { return nil }
    return all.first { $0.bundleIDs.contains(bundleID) }
  }

  /// Whether Claude Code runs in this app, so its hook applies.
  static func runsClaudeCode(_ bundleID: String?) -> Bool { forApp(bundleID)?.claudeCode == true }

  /// The lines for the task's first message.
  var text: String {
    "How \(name) works:\n" + lines.map { "- \($0)" }.joined(separator: "\n")
  }

  static let all = [vsCode, claudeDesktop, terminal, codex, chatGPT]

  static let vsCode = CodingRecipe(
    bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"], name: "VS Code with Claude Code",
    lines: [
      "If VS Code doesn't show the project, open its folder with open (the user is asked first).",
      "Open the Claude Code panel from the Claude icon at the top right of an editor, or in the side bar.",
      "The prompt box is at the foot of the panel. Type the user's request there, then press Return to send.",
      "Busy: the panel shows its progress and a stop button. Asking: it shows choices such as Yes and No in the "
        + "panel. Done: the prompt box is empty and ready.",
    ], claudeCode: true, titleNames: ["Visual Studio Code - Insiders", "Visual Studio Code", "Code"])

  static let claudeDesktop = CodingRecipe(
    bundleIDs: ["com.anthropic.claudefordesktop"], name: "the Claude app",
    lines: [
      "Use the Code tab. Pick the project with the folder control by the prompt box.",
      "Type the user's request in the prompt box, then press Return to send.",
      "Busy: the thread shows its progress and a stop button by the box. Asking: permission requests show buttons "
        + "in the thread. Done: the prompt box is ready again.",
    ], claudeCode: true, titleNames: ["Claude"])

  static let terminal = CodingRecipe(
    bundleIDs: ["com.apple.Terminal", "com.googlecode.iterm2"], name: "Claude Code in a terminal",
    lines: [
      "Use a window where claude already runs in the project. If there is none, report needs_you and ask the user "
        + "to start it: a shell command isn't the user's words.",
      "Type the user's request at claude's prompt, then press Return to send.",
      "Busy: claude shows a moving status line and \"esc to interrupt\". Asking: it lists numbered choices; answer "
        + "with the digit. Done: claude shows its prompt again.",
    ], claudeCode: true, titleNames: ["Terminal", "iTerm2", "iTerm"])

  static let codex = CodingRecipe(
    bundleIDs: ["com.openai.codex"], name: "the Codex app",
    lines: [
      "Pick the project, then type the user's request in the prompt box and press Return to send.",
      "Busy: the thread shows it working, with a stop button. Asking: approvals show as buttons on the thread. "
        + "Done: the thread shows its summary and the box is ready.",
    ], claudeCode: false, titleNames: ["Codex"])

  static let chatGPT = CodingRecipe(
    bundleIDs: ["com.openai.chat"], name: "ChatGPT",
    lines: [
      "Type the user's request in the message box, then press Return to send.",
      "Busy: a stop button shows by the box while it writes. Asking: it rarely asks for permission; if it shows "
        + "buttons, they are a question. Done: the box is ready again.",
    ], claudeCode: false, titleNames: ["ChatGPT"])
}
