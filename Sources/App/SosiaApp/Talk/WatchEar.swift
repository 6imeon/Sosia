/// What the talk loop knows of a video that is followed (plan 119). Nothing here for a talk with none.
nonisolated struct WatchEar: Sendable {
  /// One is on: the microphone hears it, so only speech with Sosia's name is for Sosia, and Sosia says nothing aloud.
  var isOn: @Sendable () -> Bool = { false }
  /// Whose the words of a turn with the name in it are, and when that turn began.
  var whose: @Sendable (String, ContinuousClock.Instant) async -> WatchEcho.Whose = { said, _ in .owners(said) }
}

nonisolated extension WatchEar {
  init(_ words: VideoWords, calling: CallSetting) {
    self.init(
      isOn: { words.isOn },
      whose: { said, since in
        let names = [calling.current.matcher, CallName.sosia]
        return await words.whose(said, names: { CallName.places(of: names, in: $0) }, since: since)
      })
  }
}
