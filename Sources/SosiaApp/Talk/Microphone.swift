import AudioIO
import Listener

/// The microphone and speakers while awake. Each wake makes a fresh `AudioEngine` (its `stop` is final) and pumps
/// its frames into the long-lived listening loop; asleep, the engine is gone, so the microphone is off and the
/// listener is muted. The listener learns when Sosia's voice starts and stops from the same pump, so the change
/// lands next to the audio it belongs with.
actor Microphone {
  private let playback: Playback
  private let inputs: AsyncStream<ListenerInput>.Continuation
  private var engine: AudioEngine?
  private var pump: Task<Void, Never>?
  private var watch: Task<Void, Never>?

  init(playback: Playback, inputs: AsyncStream<ListenerInput>.Continuation) {
    self.playback = playback
    self.inputs = inputs
  }

  /// Turns the microphone on. `running` hears when audio stops (a device gone) or comes back.
  func start(running: @escaping @Sendable (Bool) async -> Void) async throws {
    guard engine == nil else { return }
    let engine = AudioEngine(voiceProcessing: true, playback: playback)
    try await engine.start()
    self.engine = engine
    let (inputs, playback) = (inputs, playback)
    inputs.yield(.mute(false))
    pump = Task.detached {
      var speaking = false
      for await frame in engine.frames {
        let now = playback.isPlaying
        if now != speaking {
          speaking = now
          inputs.yield(.assistantSpeaking(now))
        }
        inputs.yield(.audio(frame))
      }
    }
    watch = Task.detached {
      for await isRunning in engine.running { await running(isRunning) }
    }
  }

  /// Turns the microphone off and mutes the listener, which drops any turn in progress.
  func stop() async {
    guard let engine else { return }
    self.engine = nil
    pump?.cancel()
    await pump?.value
    watch?.cancel()
    await engine.stop()
    inputs.yield(.assistantSpeaking(false))
    inputs.yield(.mute(true))
  }
}
