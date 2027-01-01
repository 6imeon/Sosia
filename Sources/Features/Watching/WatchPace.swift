/// How soon what a video says is checked (plan 119), in seconds of its sound: as soon as there is something to check, and no more
/// often than it takes to say a few sentences. There is no most: the owner wants none.
nonisolated enum WatchPace {
  /// Before the first: enough to know what it is about.
  static let first = 8.0
  /// From one check to the next, when what was said since has a number, a year or the like in it.
  static let apart = 15.0
  /// With only a hint of a claim in it, or a sentence that hasn't ended.
  static let slight = 45.0
  /// After one that failed.
  static let again = 30.0
  /// With nothing telling in a long stretch: the pass on this Mac knows English words and numbers, so it may have missed a claim.
  static let blind = 180.0
  /// How many checks may be under way, so a slow search doesn't hold up the next claim.
  static let atOnce = 2
}
