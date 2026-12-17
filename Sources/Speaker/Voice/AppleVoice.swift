import AVFAudio
import AudioIO
import Synchronization

/// Apple's on-device voice (docs/research/speaking-and-audio.md §4): `AVSpeechSynthesizer` writing to buffers, never
/// playing them, converted to 24 kHz PCM16. Needs nothing installed, and speech stays on the Mac.
public struct AppleVoice: TextToSpeech {
  public enum Failure: Error, Equatable {
    /// No audio and no end came for `stallTimeout`.
    case stalled
  }

  /// How long a request may go without a buffer before it's given up.
  static let stallTimeout = Duration.seconds(10)

  public let name: String
  public let identifier: String?
  private let pool = Pool()

  /// - Parameter identifier: A voice's identifier; nil for the best British voice installed.
  public init(identifier: String? = nil) {
    let chosen = identifier ?? Self.bestBritishVoice()
    self.identifier = chosen
    name = chosen.flatMap { AVSpeechSynthesisVoice(identifier: $0)?.name } ?? "System voice"
  }

  /// The en-GB voice of the highest quality, Apple's own before Eloquence's, never a novelty voice.
  public static func bestBritishVoice() -> String? {
    let voices = AVSpeechSynthesisVoice.speechVoices().filter {
      $0.language == "en-GB" && !$0.voiceTraits.contains(.isNoveltyVoice)
    }
    return voices.max { rank($0) < rank($1) }?.identifier
  }

  private static func rank(_ voice: AVSpeechSynthesisVoice) -> (Int, Int, String) {
    (voice.quality.rawValue, voice.identifier.contains(".eloquence.") ? 0 : 1, voice.identifier)
  }

  /// Says a word into nothing, so the voice is loaded and the next request starts in milliseconds.
  public func prepare() async throws {
    for try await _ in speak("Ready.") {}
  }

  public func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error> {
    let (stream, continuation) = AsyncThrowingStream.makeStream(of: [UInt8].self, throwing: (any Error).self)
    let request = Request(continuation, pool: pool)
    request.start(text, identifier: identifier)
    let watchdog = Task { await request.watch(every: Self.stallTimeout) }
    continuation.onTermination = { reason in
      watchdog.cancel()
      if case .cancelled = reason { request.stop() }
    }
    return stream
  }

  /// Keeps a warm synthesiser between requests: a new one adds about 90 ms to first audio. One that was stopped is
  /// never reused, so a stop can't cut off a later request.
  private final class Pool: @unchecked Sendable {
    // @unchecked Sendable: `spare` is touched only on `queue`, and a synthesiser there belongs to no request.
    let queue = DispatchQueue(label: "app.sosia.voice.apple")
    private var spare: AVSpeechSynthesizer?

    /// On `queue` only.
    func take() -> AVSpeechSynthesizer {
      defer { spare = nil }
      return spare ?? AVSpeechSynthesizer()
    }

    /// On `queue` only: a synthesiser that finished its utterance.
    func give(_ synthesizer: AVSpeechSynthesizer) { spare = synthesizer }
  }

  /// One utterance.
  private final class Request: @unchecked Sendable {
    // @unchecked Sendable: `synthesizer` is touched only on the pool's queue. `converter` only by the synthesiser's
    // buffer callback, which it calls one buffer at a time, in order, for this one utterance. The rest is in
    // `state`, behind a mutex, as the watchdog reads it too.
    private let pool: Pool
    private var synthesizer: AVSpeechSynthesizer?
    private var converter = BufferConverter()
    private let continuation: AsyncThrowingStream<[UInt8], any Error>.Continuation
    private let state = Mutex(State())

    private struct State {
      var done = false
      /// Buffers taken, so the watchdog can tell a stall from progress.
      var buffers = 0
    }

    init(_ continuation: AsyncThrowingStream<[UInt8], any Error>.Continuation, pool: Pool) {
      self.continuation = continuation
      self.pool = pool
    }

    func start(_ text: String, identifier: String?) {
      pool.queue.async { [self] in
        let utterance = AVSpeechUtterance(string: text)
        if let identifier { utterance.voice = AVSpeechSynthesisVoice(identifier: identifier) }
        let synthesizer = pool.take()
        self.synthesizer = synthesizer
        synthesizer.write(utterance) { [self] buffer in take(buffer) }
      }
    }

    /// Stops the utterance; its synthesiser is dropped.
    func stop() {
      pool.queue.async { [self] in
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
      }
    }

    /// The utterance ended by itself: its synthesiser can serve the next request.
    private func finished() {
      pool.queue.async { [self] in
        if let synthesizer { pool.give(synthesizer) }
        synthesizer = nil
      }
    }

    /// Ends the request if a whole `interval` passes with no buffer.
    func watch(every interval: Duration) async {
      var seen = -1
      while !Task.isCancelled {
        try? await Task.sleep(for: interval)
        if Task.isCancelled { return }
        let stalled = state.withLock { state in
          if state.done { return false }
          if state.buffers != seen {
            seen = state.buffers
            return false
          }
          state.done = true
          return true
        }
        if stalled {
          continuation.finish(throwing: Failure.stalled)
          stop()
          return
        }
      }
    }

    private func take(_ buffer: AVAudioBuffer) {
      guard let pcm = buffer as? AVAudioPCMBuffer else { return }
      let alreadyDone = state.withLock { state in
        state.buffers += 1
        return state.done
      }
      if alreadyDone { return }
      let result = Result { () throws(Resampler.Failure) in try converter.take(pcm) }
      switch result {
      case .success(.end), .failure:
        // The watchdog may have ended it meanwhile; whoever sets `done` first finishes the stream.
        if state.withLock({ state in
          defer { state.done = true }; return state.done
        }) {
          return
        }
      case .success(.audio): break
      }
      switch result {
      case .success(.audio(let bytes)):
        if !bytes.isEmpty { continuation.yield(bytes) }
      case .success(.end(let bytes)):
        if !bytes.isEmpty { continuation.yield(bytes) }
        continuation.finish()
        finished()
      case .failure(let error):
        continuation.finish(throwing: error)
      }
    }
  }
}

/// Apple's synthesiser buffers to PCM16 at 24 kHz, whether they come as Float32 or Int16, at any rate. A buffer with
/// no frames ends the utterance.
struct BufferConverter {
  enum Output: Equatable {
    case audio([UInt8])
    /// The last of the audio: the utterance is over.
    case end([UInt8])
  }

  private var resampler: Resampler?

  mutating func take(_ buffer: AVAudioPCMBuffer) throws(Resampler.Failure) -> Output {
    if buffer.frameLength == 0 { return .end(PCM16.bytes(try resampler?.finish() ?? [])) }
    let samples = Self.floats(buffer)
    let rate = buffer.format.sampleRate
    if rate == Double(Playback.sampleRate) { return .audio(PCM16.bytes(samples)) }
    if resampler == nil { resampler = try Resampler(from: rate, to: Double(Playback.sampleRate)) }
    return .audio(PCM16.bytes(try resampler?.process(samples) ?? []))
  }

  /// Channel 0, as Float.
  static func floats(_ buffer: AVAudioPCMBuffer) -> [Float] {
    let count = Int(buffer.frameLength)
    if let channel = buffer.floatChannelData?[0] { return Array(UnsafeBufferPointer(start: channel, count: count)) }
    if let channel = buffer.int16ChannelData?[0] {
      return UnsafeBufferPointer(start: channel, count: count).map { Float($0) / 32_768 }
    }
    return []
  }
}
