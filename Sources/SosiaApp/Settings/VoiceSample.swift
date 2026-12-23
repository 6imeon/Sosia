import AudioIO
import Foundation
import Observation
import Speaker

/// Plays a voice in Settings, so it can be heard before it is chosen (plan 46). The voice makes the sample itself, on
/// this Mac. One plays at a time; `stop` is at once, with playback's own short fade.
@Observable
final class VoiceSample {
  /// Why the sample isn't what the owner asked for.
  enum Problem: Equatable {
    /// Phonon isn't installed or failed, so Apple's voice spoke instead.
    case stoodIn(VoiceChoice)
    case failed(VoiceChoice)
    /// Sosia itself is speaking, and only one voice speaks (SPEC §6.4).
    case busy
  }

  /// Opens the speakers for a playback, and gives back how to close them.
  typealias Open = @Sendable (Playback) async throws -> @Sendable () async -> Void

  private(set) var playing: VoiceChoice?
  /// The first sound is out; until then the voice is loading.
  private(set) var speaking = false
  private(set) var problem: Problem?

  @ObservationIgnored private let make: (VoiceChoice) -> any TextToSpeech
  @ObservationIgnored private let open: Open
  /// Mutes the listener while a sample plays, and just after.
  @ObservationIgnored private let hush: (Bool) -> Void
  @ObservationIgnored private let mayPlay: () -> Bool
  @ObservationIgnored private let quietAfter: Duration
  @ObservationIgnored private var playback: Playback?
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var unhush: Task<Void, Never>?
  /// The last voice played, kept loaded while the window is open: a Phonon voice takes about a second to load.
  @ObservationIgnored private var loaded: (choice: VoiceChoice, voice: any TextToSpeech)?

  /// After the last sound, for the room and the microphone to go quiet before Sosia listens again.
  static let quietAfter = Duration.milliseconds(500)
  /// The most a sample is queued ahead, in seconds.
  private static let room = 20

  init(
    make: @escaping (VoiceChoice) -> any TextToSpeech = { $0.make() }, open: @escaping Open = VoiceSample.speakers,
    hush: @escaping (Bool) -> Void = { _ in }, mayPlay: @escaping () -> Bool = { true },
    quietAfter: Duration = VoiceSample.quietAfter
  ) {
    (self.make, self.open, self.hush, self.mayPlay) = (make, open, hush, mayPlay)
    self.quietAfter = quietAfter
  }

  nonisolated static let speakers: Open = { playback in
    let engine = AudioEngine(mode: .play, playback: playback)
    try await engine.start()
    return { await engine.stop() }
  }

  /// The words each voice says.
  static func words(name: String) -> String { "Hello. I'm \(name). What shall we do first?" }

  /// The sample's level now, for the orb.
  var level: Float { playback?.level.value ?? 0 }

  /// Plays `choice`, or stops it if it is the one playing.
  func toggle(_ choice: VoiceChoice, name: String) {
    if playing == choice { stop() } else { play(choice, name: name) }
  }

  func play(_ choice: VoiceChoice, name: String) {
    stop()
    problem = nil
    guard mayPlay() else {
      problem = .busy
      return
    }
    playing = choice
    unhush?.cancel()
    hush(true)
    let voice = loaded?.choice == choice ? loaded?.voice ?? make(choice) : make(choice)
    loaded = (choice, voice)
    let playback = Playback(seconds: Self.room)
    self.playback = playback
    let words = Self.words(name: name)
    task = Task { [open] in
      var failed = false
      do {
        let close = try await open(playback)
        do {
          for try await bytes in voice.speak(words) {
            guard await playback.play(PCM16.floats(bytes)) != nil else { break }
            if !speaking, !Task.isCancelled { began(choice, voice) }
          }
          failed = !(await Self.playedOut(playback))
        } catch {
          Self.log(error)
          failed = true
        }
        // The last sound, or a stop's fade, leaves the speakers.
        await Self.pause(Playback.fade + .milliseconds(100))
        await close()
      } catch {
        Self.log(error)
        failed = true
      }
      // Stopped, or another sample took over: they have set the state already.
      guard !Task.isCancelled else { return }
      if failed || !speaking { problem = .failed(choice) }
      ended(quiet: quietAfter)
    }
  }

  /// The first sound is out. A stand-in is said at once, so the owner knows whose voice it is as they hear it.
  private func began(_ choice: VoiceChoice, _ voice: any TextToSpeech) {
    speaking = true
    if (voice as? FallbackVoice)?.usingFallback == true { problem = .stoodIn(choice) }
  }

  /// Waits for what is queued to play. False when it doesn't in good time: the speakers went away, and nothing would
  /// ever say so.
  private static func playedOut(_ playback: Playback) async -> Bool {
    let end = playback.queued
    let left = Double(end - playback.played) / Double(Playback.sampleRate)
    let deadline = ContinuousClock.now + .seconds(left) + .seconds(2)
    while playback.played < end, playback.isPlaying, !Task.isCancelled {
      guard ContinuousClock.now < deadline else { return false }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return true
  }

  /// The kind of failure and its number, never its text, which could hold the owner's name for Sosia.
  private static func log(_ error: any Error) {
    guard !(error is CancellationError) else { return }
    let error = error as NSError
    Log.app.error("a voice sample failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
  }

  /// Silence at once, whatever the voice is doing.
  func stop() {
    guard playing != nil else { return }
    task?.cancel()
    playback?.interrupt()
    // Only the fade is left to hear, and the owner may be about to speak.
    ended(quiet: min(quietAfter, Playback.fade + .milliseconds(50)))
  }

  /// Something else is on show or was chosen: what went wrong with the last sample no longer matters.
  func forget() {
    if playing == nil { problem = nil }
  }

  /// The window closed: the voice's model needn't stay in memory.
  func close() {
    stop()
    loaded = nil
    problem = nil
  }

  private func ended(quiet: Duration) {
    task = nil
    playback = nil
    playing = nil
    speaking = false
    unhush?.cancel()
    unhush = Task { [weak self] in
      try? await Task.sleep(for: quiet)
      guard !Task.isCancelled else { return }
      self?.hush(false)
    }
  }

  /// A pause that a cancelled task still takes, so a stopped sample fades before the speakers close.
  private static func pause(_ time: Duration) async {
    await Task.detached { try? await Task.sleep(for: time) }.value
  }
}
