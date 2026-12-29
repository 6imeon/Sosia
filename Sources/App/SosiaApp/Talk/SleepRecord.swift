/// How Sosia went to sleep, for the note the model gets on the next wake (plan 36).
nonisolated enum SleepReason: Sendable, Equatable {
  /// Esc twice or the Stop control.
  case stop
  /// The wake shortcut again, or Sleep in the menu.
  case shortcut
  /// A quiet spell with nothing under way.
  case idle
  /// Anything else, such as no screen to show the island on.
  case other

  /// Whether background tasks run on through this sleep (plan 37): a quiet spell or the shortcut leaves them; Stop
  /// and anything else end them. After Stop the owner is asked about the jobs handed over (plan 104).
  var keepsTasks: Bool { self == .shortcut || self == .idle }
}

/// A sleep that kept the conversation (plan 36): when it came, why, and what it stopped. The next wake turns it into
/// the note for the model.
nonisolated struct SleepRecord: Sendable, Equatable {
  let at: ContinuousClock.Instant
  let why: SleepReason
  /// A reply or a step was under way.
  let stoppedTurn: Bool
  /// The open tasks sleeping stopped, by name.
  let tasks: [String]

  var stoppedAnything: Bool { stoppedTurn || !tasks.isEmpty }
}
