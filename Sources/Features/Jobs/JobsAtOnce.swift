import Synchronization

/// How many jobs handed over may be at work at once (plan 104): the owner's own number, in Settings.
nonisolated final class JobsAtOnce: Sendable {
  static let standard = 2
  /// As many as the board has cards.
  static let choices = 1...JobBoard.cap
  private let most: Mutex<Int>

  init(_ saved: Int = standard) { most = Mutex(Self.kept(saved)) }

  var current: Int { most.withLock { $0 } }
  func set(_ saved: Int) { most.withLock { $0 = Self.kept(saved) } }

  static func kept(_ saved: Int) -> Int { min(max(saved, choices.lowerBound), choices.upperBound) }
}
