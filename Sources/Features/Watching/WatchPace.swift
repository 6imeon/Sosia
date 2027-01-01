/// How the checks of a video are spread over it (plan 119): about one a minute until half of them are used, then further and
/// further apart, so a long video slows down and never runs out.
nonisolated struct WatchPace: Sendable, Equatable {
  /// The most checks a video may have.
  let limit: Int

  /// Seconds of sound before the first one: enough to know what it is about.
  static let first = 20.0
  static let apart = 60.0
  /// After one that failed.
  static let again = 30.0

  /// Seconds of sound from one check to the next, once `used` have begun. Nil when none are left.
  func gap(after used: Int, failed: Bool = false) -> Double? {
    guard used < limit else { return nil }
    if used == 0 { return Self.first }
    if failed { return Self.again }
    let half = Double(limit) / 2
    let share = max(1, half / (Double(limit) - Double(used)))
    return Self.apart * share * share
  }
}
