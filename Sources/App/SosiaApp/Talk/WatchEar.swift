/// What the talk loop knows of a video that is followed (plan 119). Nothing here for a talk with none.
nonisolated struct WatchEar: Sendable {
  /// One is on: the microphone hears it, so only speech with Sosia's name is for Sosia, and Sosia says nothing aloud.
  var isOn: @Sendable () -> Bool = { false }
  /// It has been paused since then: nobody but the owner talks, so no name is needed.
  var isPaused: @Sendable (ContinuousClock.Instant) -> Bool = { _ in false }
  /// The words, whether they are a stop and nothing more, and when the turn began: whether the owner ends it with them.
  var isEnded: @Sendable (String, Bool, ContinuousClock.Instant) async -> Bool = { _, _, _ in false }
  /// Words without the name that the video didn't say.
  var isOthers: @Sendable (String, ContinuousClock.Instant) async -> Bool = { _, _ in false }
  /// Ends it: the note becomes the summary.
  var finish: @Sendable () async -> Void = {}
  /// Whose the words of a turn with the name in it are, and when that turn began.
  var whose: @Sendable (String, ContinuousClock.Instant) async -> WatchEcho.Whose = { said, _ in .owners(said) }
}

nonisolated extension WatchEar {
  init(_ words: VideoWords, calling: CallSetting, finish: @escaping @Sendable () async -> Void = {}) {
    self.init(
      isOn: { words.isOn }, isPaused: { words.isPaused(since: $0) },
      isEnded: { said, isStop, since in
        let names = [calling.current.matcher, CallName.sosia]
        return await words.isEnded(
          by: said, isStop: isStop, names: { CallName.places(of: names, in: $0) }, since: since)
      },
      isOthers: { await words.isOthers($0, since: $1) }, finish: finish,
      whose: { said, since in
        let names = [calling.current.matcher, CallName.sosia]
        return await words.whose(said, names: { CallName.places(of: names, in: $0) }, since: since)
      })
  }
}
