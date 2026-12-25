import Foundation

/// AppleScript the model writes and the owner reads before it runs (plan 73).
public enum Scripts {
  /// As much as a question can show whole.
  public static let limit = 1_200
  static let time: Duration = .seconds(60)

  /// Why a script may not be asked about at all, or nil. Keys and clicks made by a script carry no mark of Sosia's, so they
  /// would pass for the owner's own: they could type in a password field, or answer a question.
  public static func refusal(_ source: String) -> String? {
    let plain = source.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let keys = [
      "keystroke", "key code", "key down", "key up", "cgevent", "run script", "load script",
    ]
    let presses = plain.firstMatch(of: /\b(click|perform)\b/).map { String($0.output.0) }
    if let found = keys.first(where: plain.contains) ?? presses {
      return "a script can't use \(found): press keys and click with your own tools"
    }
    // Filling a field through another app's controls is typing too, a password field's as well.
    if plain.contains(/system ?events/), plain.contains(/\b(value|focused|selected)\b/) {
      return "a script can't change a control's value: use your own tools"
    }
    // Commands by their raw codes, and lines broken to hide one.
    if source.contains(where: { "«»¬".contains($0) }) { return "a script can't use «», or ¬ to break a line" }
    return hasHidden(source) ? "a script is plain text, with no hidden characters" : nil
  }

  /// An invisible or odd character could make a question show something other than what is done.
  public static func hasHidden(_ source: String) -> Bool {
    source.unicodeScalars.contains {
      ($0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t")
        || $0.properties.generalCategory == .format
    }
  }

  /// Whether it runs a command outside AppleScript, so the question can say so.
  public static func runsCommands(_ source: String) -> Bool {
    let plain = source.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return plain.contains("do shell script") || plain.contains("do script")
  }

  public static func run(_ source: String, isStopped: @escaping @Sendable () -> Bool) async throws(HandsError) -> String
  {
    let end = try await ChildRun.run("/usr/bin/osascript", ["-e", source], limit: time, isStopped: isStopped)
    guard end.status == 0 else {
      if end.error.contains("-1743") {
        throw .failed(
          "macOS doesn't let Sosia control that app; the user can allow it in System Settings → Privacy & Security → "
            + "Automation")
      }
      throw .failed("the script ended with an error: \(end.error.prefix(400))")
    }
    return end.text
  }
}
