import Synchronization

/// What the video said, to tell it from the owner in the microphone (plan 119). The talk loop asks it from its own actor. In
/// memory only, until the video is over.
nonisolated final class VideoWords: Sendable {
  private struct State {
    var isOn = false
    var isSounding = false
    /// Since when it has been paused; nil while it sounds, and before its first sound.
    var pausedSince: ContinuousClock.Instant?
    var said: [(at: ContinuousClock.Instant, words: String)] = []
    var guess = ""
    /// The owner was asked to say it again: only what the video has said since can be taken for theirs.
    var askedAt: ContinuousClock.Instant?
  }
  private let state = Mutex(State())

  /// A pause is told once it has lasted three seconds.
  static let pause: Duration = .milliseconds(2_500)
  /// How long before a turn the video's words can still be on their way through the microphone.
  static let before: Duration = .seconds(20)

  /// A video is followed: while it plays, only words with Sosia's name are the owner's.
  var isOn: Bool { state.withLock { $0.isOn } }

  func begin() { state.withLock { $0 = State(isOn: true) } }
  func end() { state.withLock { $0 = State() } }

  func heard(_ heard: AppHeard, now: ContinuousClock.Instant = .now) {
    state.withLock { state in
      guard state.isOn else { return }
      switch heard {
      case .words(let words, _):
        state.said.append((now, words))
        state.guess = ""
      case .guess(let words): state.guess = words
      case .sound(let isOn):
        state.isSounding = isOn
        state.pausedSince = isOn ? nil : now - Self.pause
      }
    }
  }

  /// It has been paused since before `since`, so the microphone heard nothing of it.
  func isPaused(since: ContinuousClock.Instant = .now) -> Bool {
    state.withLock { state in state.pausedSince.map { $0 <= since } ?? false }
  }

  /// The owner says to stop watching, or just "stop" (`isStop`), and it isn't the video that said so.
  func isEnded(
    by said: String, isStop: Bool, names: @Sendable ([String]) -> [Range<Int>], since: ContinuousClock.Instant = .now,
    patience: Duration = .milliseconds(200), tries: Int = 3
  ) async -> Bool {
    let tokens = said.split(whereSeparator: \.isWhitespace).map(String.init)
    let places = names(tokens)
    var turn = 0
    while true {
      let (isPaused, video) = (isPaused(since: since), words(since: since))
      let heard = isPaused ? [] : WatchSieve.words(video.words)
      let isMeant =
        isStop
        ? !WatchEcho.has(WatchSieve.words(said), in: heard)
        : WatchEnding.isMeant(tokens, names: places, video: heard)
      guard isMeant, !isPaused, video.isSounding, turn < tries else { return isMeant }
      turn += 1
      try? await Task.sleep(for: patience)
    }
  }

  /// Somebody in the room said it, not the video. Its words come behind its sound, so they are waited for.
  func isOthers(
    _ said: String, since: ContinuousClock.Instant = .now, patience: Duration = .milliseconds(1_500)
  ) async -> Bool {
    try? await Task.sleep(for: patience)
    guard isOn else { return false }
    return WatchEcho.isOther(WatchSieve.words(said), than: WatchSieve.words(words(since: since).words))
  }

  private func words(since: ContinuousClock.Instant) -> (words: String, isSounding: Bool) {
    state.withLock { state in
      let since = max(since - Self.before, state.askedAt ?? since - Self.before)
      let said = state.said.reversed().prefix { $0.at >= since }.reversed().map(\.words)
      return ((said + [state.guess]).joined(separator: " "), state.isSounding)
    }
  }

  /// Whose the words of a turn are that has Sosia's name in it. `names` finds it in a text split into words. `since`: when the turn began, as the video's
  /// words count for as long as it lasted. They come a moment behind its sound, so this waits for them, unless it is paused.
  func whose(
    _ said: String, names: @Sendable ([String]) -> [Range<Int>], since: ContinuousClock.Instant = .now,
    patience: Duration = .milliseconds(200), tries: Int = 3
  ) async -> WatchEcho.Whose {
    let tokens = said.split(whereSeparator: \.isWhitespace).map(String.init)
    let places = names(tokens)
    var turn = 0
    while true {
      let video = words(since: since)
      let heard = WatchSieve.words(video.words)
      let whose = WatchEcho.whose(tokens, names: places, video: heard, videoNames: names(heard))
      guard whose != .videos, video.isSounding, turn < tries else {
        if whose == .unsure { state.withLock { $0.askedAt = .now } }
        return whose
      }
      turn += 1
      try? await Task.sleep(for: patience)
    }
  }
}
