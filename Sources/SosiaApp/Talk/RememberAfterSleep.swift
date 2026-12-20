/// How long a conversation lasts after Sosia sleeps (plan 36, docs/research/remember-across-sleep.md). A wake within
/// it carries on with the same Claude; after it, the next wake is a new conversation.
nonisolated enum RememberAfterSleep: String, CaseIterable, Codable, Sendable {
  case off
  case tenMinutes = "ten-minutes"
  case hour
  case eightHours = "eight-hours"

  /// How long the conversation is kept, or nil when it isn't.
  var duration: Duration? {
    switch self {
    case .off: nil
    case .tenMinutes: .seconds(10 * 60)
    case .hour: .seconds(60 * 60)
    case .eightHours: .seconds(8 * 60 * 60)
    }
  }

  var name: String {
    switch self {
    case .off: "Off"
    case .tenMinutes: "10 minutes"
    case .hour: "1 hour"
    case .eightHours: "8 hours"
    }
  }
}
