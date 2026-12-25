import AudioIO
import Listener
import Synchronization

/// The microphone and speakers while awake. Each wake makes a fresh `AudioEngine` (its `stop` is final) and pumps
/// its frames into the long-lived listening loop. Asleep, the engine is usually gone, so the microphone is off and
/// the listener is muted. With call by name on, asleep has an engine of its own and the listener hears it: the
/// microphone alone, without voice processing, so the owner's audio isn't ducked (plan 35). The listener learns
/// when Sosia's voice starts and stops from the same pump, so the change lands next to the audio it belongs with.
actor Microphone {
  private let playback: Playback
  private let inputs: AsyncStream<ListenerInput>.Continuation
  private var engine: AudioEngine?
  /// What the engine running now does: `talk` awake, `listen` asleep with call by name on.
  private var mode: AudioEngine.Mode?
  /// The microphone's level, kept across engines so the overlay can read one object.
  nonisolated let level = Level()
  private var pump: Task<Void, Never>?
  private var watch: Task<Void, Never>?
  /// Also gets each frame while the owner reads for "Only my voice" (plan 83).
  private nonisolated let reader = Reader()
  /// The engine was turned on for that alone.
  private var onForReading = false

  private final class Reader: Sendable {
    let take = Mutex<(@Sendable ([Float]) -> Void)?>(nil)
  }

  init(playback: Playback, inputs: AsyncStream<ListenerInput>.Continuation) {
    self.playback = playback
    self.inputs = inputs
  }

  /// Turns the microphone on in `mode`, the listener muted or not. `running` hears when audio stops (a device
  /// gone) or comes back. The mute state goes first, before any audio, so a Mute pressed while the engine starts
  /// comes after it and holds. A start in another mode stops the engine running first, which drops any turn in
  /// progress; one in the same mode does nothing.
  func start(
    _ mode: AudioEngine.Mode = .talk, muted: Bool, running: @escaping @Sendable (Bool) async -> Void
  ) async throws {
    if engine != nil, self.mode == mode { return }
    await stop()
    inputs.yield(.mute(muted))
    let engine = AudioEngine(mode: mode, playback: playback, inputLevel: level)
    try await engine.start()
    self.engine = engine
    self.mode = mode
    let (inputs, playback, reader) = (inputs, playback, reader)
    pump = Task.detached {
      var speaking = false
      for await frame in engine.frames {
        let now = playback.isPlaying
        if now != speaking {
          speaking = now
          inputs.yield(.assistantSpeaking(now))
        }
        inputs.yield(.audio(frame))
        reader.take.withLock { $0 }?(frame)
      }
    }
    watch = Task.detached {
      for await isRunning in engine.running { await running(isRunning) }
    }
  }

  /// Gives each frame to `take` too, as in a conversation, through Apple's voice processing. The caller has muted the
  /// listener. An engine that wasn't on for a conversation is turned on, and off again by `stopReading`.
  func startReading(_ take: @escaping @Sendable ([Float]) -> Void) async throws {
    if mode != .talk {
      try await start(.talk, muted: true) { _ in }
      onForReading = true
    }
    reader.take.withLock { $0 = take }
  }

  /// True when it turned the microphone off: the caller may want it on another way.
  @discardableResult func stopReading() async -> Bool {
    reader.take.withLock { $0 = nil }
    guard onForReading else { return false }
    await stop()
    return true
  }

  /// Turns the microphone off and mutes the listener, which drops any turn in progress.
  func stop() async {
    guard let engine else { return }
    self.engine = nil
    mode = nil
    onForReading = false
    pump?.cancel()
    await pump?.value
    watch?.cancel()
    await engine.stop()
    inputs.yield(.assistantSpeaking(false))
    inputs.yield(.mute(true))
  }
}
