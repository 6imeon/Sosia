/// How long Sosia waits, with nobody speaking, before it goes to sleep by itself (plan 37,
/// docs/research/tasks-through-sleep.md). Never keeps it awake until the owner puts it to sleep.
nonisolated enum QuietSleep: String, CaseIterable, Codable, Sendable {
  case thirtySeconds = "thirty-seconds"
  case twoMinutes = "two-minutes"
  case tenMinutes = "ten-minutes"
  case never

  /// The quiet spell before sleep, or nil when Sosia never sleeps by itself.
  var duration: Duration? {
    switch self {
    case .thirtySeconds: .seconds(30)
    case .twoMinutes: .seconds(2 * 60)
    case .tenMinutes: .seconds(10 * 60)
    case .never: nil
    }
  }

  var name: String {
    switch self {
    case .thirtySeconds: "After 30 seconds"
    case .twoMinutes: "After 2 minutes"
    case .tenMinutes: "After 10 minutes"
    case .never: "Never (always on)"
    }
  }
}
