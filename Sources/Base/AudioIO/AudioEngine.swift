import AVFAudio
import os

/// The Mac's microphone and speakers, through one `AVAudioEngine` with Apple's voice processing on, so the echo
/// canceller hears exactly what Sosia plays (docs/research/speaking-and-audio.md §3).
///
/// - Input: channel 0, converted to 16 kHz off the audio thread (`Capture`). In a conversation it comes through a sink node,
///   in pieces of about 11 ms; a tap gives 100 ms, whatever is asked of it (plan 100). Should the sink give nothing, and to
///   hear a name while asleep, where that wait doesn't matter, it is a tap.
/// - Output: an `AVAudioSourceNode` at 24 kHz mono reading `Playback`.
/// - Other audio is ducked as little as voice processing allows.
/// - `listen` mode is the microphone alone, without voice processing or output, so other audio isn't ducked at all:
///   for hearing a name while asleep, when nothing plays (plan 35).
/// - A configuration change (headphones in or out, a new default device) rebuilds the way in (a sink, or a tap) and restarts. If that
///   fails, the next change tries again, and `running` says so in the meantime.
///
/// `stop()` is for good: it ends `frames` and `running`. Make a new engine to start again.
public actor AudioEngine: AudioIO {
  /// What the engine does.
  public enum Mode: Sendable {
    /// The microphone through voice processing, and the speakers: a conversation.
    case talk
    /// The microphone alone, with no voice processing and no output.
    case listen
    /// The speakers alone (development: no microphone, so no echo cancelling).
    case play
  }

  public nonisolated let frames: AsyncStream<[Float]>
  public nonisolated let playback: Playback
  public nonisolated let levels: VoiceLevels
  /// Whether audio is flowing, each time it changes: false when a device change leaves it stopped, true when it
  /// comes back.
  public nonisolated let running: AsyncStream<Bool>

  private let continuation: AsyncStream<[Float]>.Continuation
  private let runningSink: AsyncStream<Bool>.Continuation
  private let mode: Mode
  private let engine = AVAudioEngine()
  private var source: AVAudioSourceNode?
  private var capture: Capture?
  private var sink: AVAudioSinkNode?
  private var sinkCheck: Task<Void, Never>?
  /// The sink didn't work here: a tap from now on.
  private var needsTap = false
  /// How long the sink has to give its first sound: Bluetooth headphones take a second or two to switch to their microphone.
  private static let sinkLimit: Duration = .seconds(4)
  private var observer: (any NSObjectProtocol)?
  /// Started and not yet stopped: what the owner wants, whether or not the engine is running right now.
  private var wanted = false
  private let log = Logger(subsystem: "app.sosia", category: "audio")

  /// - Parameters:
  ///   - mode: A conversation, the microphone alone, or the speakers alone.
  ///   - inputLevel: Where the microphone's level goes; the owner may keep one across engines.
  public init(mode: Mode = .talk, playback: Playback = Playback(), inputLevel: Level = Level()) {
    (frames, continuation) = AsyncStream.makeStream(of: [Float].self, bufferingPolicy: .bufferingNewest(Self.waiting))
    (running, runningSink) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
    self.playback = playback
    levels = VoiceLevels(input: inputLevel, output: playback.level)
    self.mode = mode
  }

  /// The most pieces that wait for a busy reader: over 20 s of the smallest.
  private static let waiting = 2_048

  public func start() throws {
    if wanted { return }
    try startEngine()
    wanted = true
    if observer == nil {
      let id = ObjectIdentifier(engine)
      observer = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil
      ) { [weak self] note in
        guard let object = note.object as AnyObject?, ObjectIdentifier(object) == id else { return }
        Task { await self?.configurationChanged() }
      }
    }
    log.info("Audio started (\(String(describing: self.mode), privacy: .public)).")
  }

  public func stop() {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    stopEngine()
    wanted = false
    continuation.finish()
    runningSink.finish()
  }

  isolated deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    continuation.finish()
    runningSink.finish()
  }

  /// Configures and starts the engine; on any failure, leaves it stopped with no tap installed, so it can be tried
  /// again.
  private func startEngine() throws {
    do {
      try configure()
      engine.prepare()
      try engine.start()
      // It holds nothing while it waits: an old engine kept alive leaves the next one deaf.
      sinkCheck =
        sink == nil
        ? nil
        : Task { [weak self] in
          try? await Task.sleep(for: Self.sinkLimit)
          if !Task.isCancelled { await self?.checkSink() }
        }
    } catch {
      let usedSink = sink != nil
      stopEngine()
      guard usedSink else { throw error }
      log.error("Audio didn't start with a sink; trying a tap.")
      needsTap = true
      // Only when the tap starts where the sink didn't is it the sink's fault.
      do { try startEngine() } catch {
        needsTap = false
        throw error
      }
    }
  }

  private func stopEngine() {
    sinkCheck?.cancel()
    sinkCheck = nil
    engine.stop()
    if let sink {
      engine.disconnectNodeInput(sink)
      engine.detach(sink)
    } else if capture != nil {
      engine.inputNode.removeTap(onBus: 0)
    }
    sink = nil
    capture?.stop()
    capture = nil
  }

  /// Builds the graph, then turns voice processing on. The order matters: with voice processing turned on first, the
  /// output fails to initialise (-10875) whenever the microphone and speakers run at different rates, as a MacBook
  /// Pro's do (48 kHz in, 44.1 kHz out). Turned on last, it starts, and restarts, every time:
  /// docs/research/speaking-and-audio.md §3.
  private func configure() throws {
    if source == nil, mode != .listen {
      guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(Playback.sampleRate), channels: 1) else {
        throw AudioFailure.badFormat
      }
      let node = Self.sourceNode(format: format, playback: playback)
      engine.attach(node)
      engine.connect(node, to: engine.mainMixerNode, format: format)
      source = node
    }
    if mode != .play {
      let input = engine.inputNode
      if mode == .talk {
        if !input.isVoiceProcessingEnabled { try input.setVoiceProcessingEnabled(true) }
        input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
      }
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioFailure.noMicrophone }
      let capture = try Capture(rate: format.sampleRate, level: levels.input, continuation: continuation)
      // The sink reads floats, a buffer for each channel, which is what the node gives.
      if mode == .talk, !needsTap, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved {
        let node = Capture.sinkNode(capture)
        engine.attach(node)
        engine.connect(input, to: node, format: format)
        sink = node
      } else {
        input.installTap(onBus: 0, bufferSize: 1_024, format: nil, block: Capture.tapBlock(capture))
      }
      capture.start()
      self.capture = capture
    }
  }

  /// A sink that gives nothing would leave Sosia deaf: a tap instead.
  private func checkSink() {
    guard wanted, sink != nil, let capture, capture.ring.writePosition == 0 else { return }
    log.error("The microphone gave nothing through a sink; using a tap.")
    needsTap = true
    configurationChanged()
  }

  private func configurationChanged() {
    guard wanted else { return }
    log.info("Audio configuration changed; restarting.")
    stopEngine()
    do {
      try startEngine()
      runningSink.yield(true)
    } catch {
      // Still wanted: the next change (the device coming back) tries again.
      runningSink.yield(false)
      log.error("Audio didn't restart: \(error.localizedDescription, privacy: .public)")
    }
  }

  /// The output node, made outside the actor so its block carries no isolation onto the render thread. The block
  /// only fills the buffer from `Playback`: no allocation, locks or logging.
  private nonisolated static func sourceNode(format: AVAudioFormat, playback: Playback) -> AVAudioSourceNode {
    AVAudioSourceNode(format: format) { _, _, frameCount, bufferList in
      let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
      guard let buffer = buffers.first, let data = buffer.mData else { return noErr }
      let samples = data.assumingMemoryBound(to: Float.self)
      playback.render(into: UnsafeMutableBufferPointer(start: samples, count: Int(frameCount)))
      return noErr
    }
  }
}
