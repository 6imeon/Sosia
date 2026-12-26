import Foundation

/// What agents that speak ACP, the Agent Client Protocol, say alike: Grok Build (plan 91), OpenCode and Hermes (plan 94).
enum AcpReading {
  /// Where OpenCode says that something is a helper's, and whose.
  static let helper = "opencode/child-session"

  /// By the kinds of the protocol. An agent's list of steps and its questions are none of them.
  static func act(_ kind: String?, _ path: String) -> AgentAct? {
    switch kind {
    case "edit", "write", "delete", "move": .write(path)
    case "read": .read(path)
    case "search": .look
    case "execute": .run
    case "fetch": .readPage
    default: nil
    }
  }

  /// "2026-12-26T15:52:46.149512+00:00".
  static func date(_ text: String) -> Date? {
    try? Date(text.replacing(/\.[0-9]+/, with: ""), strategy: .iso8601)
  }

  /// A list of steps. One it gave up isn't in it.
  static func steps(_ rows: [JSONValue]?) -> [AgentStep] {
    (rows ?? []).enumerated().compactMap { index, row -> AgentStep? in
      guard let words = row["content"]?.string, !words.isEmpty else { return nil }
      let state: AgentStep.State
      switch row["status"]?.string {
      case "completed": state = .done
      case "in_progress": state = .doing
      case "cancelled": return nil
      default: state = .waiting
      }
      return AgentStep(id: String(index), name: words, state: state)
    }
  }

  /// What a step it asks about would do, whole: the command, or the step with all it was given. `plain` is what may stand
  /// beside a command without being shown.
  static func words(_ call: JSONValue?, plain: Set<String>) -> String? {
    guard let input = call?["rawInput"]?.object, !input.isEmpty else { return nil }
    if let command = input["command"]?.string, Set(input.keys).isSubset(of: plain.union(["command"])) { return command }
    return [call?["title"]?.string, JSONValue.object(input).line].compactMap { $0 }.joined(separator: " ")
  }
}
