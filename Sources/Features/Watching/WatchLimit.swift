/// How many checks a video may have (plan 119): the owner's own number, in Settings.
nonisolated enum WatchLimit {
  static let standard = 20
  static let choices = [5, 10, 20, 40, 60, 100]

  /// A saved number that isn't one of them is the standard one.
  static func kept(_ saved: Int) -> Int { choices.contains(saved) ? saved : standard }
}
