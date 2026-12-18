import AVFAudio
import Synchronization

/// Audio from a file instead of the microphone, and a recording instead of the speakers: for tests and the scenario
/// harness. `run` feeds the file as the microphone would and plays `playback` at the same pace, so what Sosia says
/// lines up in time with what it hears.
public final class FileAudioIO: AudioIO {
  /// 32 ms at 16 kHz: the listener's window.
  public static let frameSamples = 512
  private static let playSamples = Playback.sampleRate * 32 / 1000

  public let frames: AsyncStream<[Float]>
  public let playback: Playback
  public let levels: VoiceLevels
  private let continuation: AsyncStream<[Float]>.Continuation
  private let recording = Mutex<[Float]>([])

  public init(playback: Playback = Playback()) {
    (frames, continuation) = AsyncStream.makeStream(of: [Float].self)
    self.playback = playback
    levels = VoiceLevels(input: Level(), output: playback.level)
  }

  /// Feeds `samples` (16 kHz mono) as 32 ms frames, rendering 32 ms of playback alongside each, then `tail` more of
  /// playback. With `realTime`, each frame waits its 32 ms; otherwise it runs as fast as the reader takes them. Ends
  /// `frames` when done.
  public func run(samples: [Float], realTime: Bool = false, tail: Duration = .seconds(2)) async {
    var block = [Float](repeating: 0, count: Self.playSamples)
    var at = 0
    let tailBlocks = Int(tail / .milliseconds(32))
    var tailLeft = tailBlocks
    while (at < samples.count || tailLeft > 0) && !Task.isCancelled {
      if at < samples.count {
        let end = min(at + Self.frameSamples, samples.count)
        let frame = Array(samples[at..<end])
        frame.withUnsafeBufferPointer { levels.input.set(Level.rms($0)) }
        continuation.yield(frame)
        at = end
      } else {
        tailLeft -= 1
      }
      block.withUnsafeMutableBufferPointer { playback.render(into: $0) }
      recording.withLock { $0 += block }
      if realTime {
        try? await Task.sleep(for: .milliseconds(32))
      } else {
        await Task.yield()
      }
    }
    continuation.finish()
  }

  /// Reads `file` (any format AVAudioFile reads) and runs it.
  public func run(file: URL, realTime: Bool = false, tail: Duration = .seconds(2)) async throws {
    await run(samples: try Self.read(file), realTime: realTime, tail: tail)
  }

  /// Everything played so far, 24 kHz mono.
  public var recorded: [Float] { recording.withLock { $0 } }

  /// Writes the recording as a 24 kHz mono 16-bit WAV.
  public func writeRecording(to url: URL) throws {
    let samples = recorded
    guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(Playback.sampleRate), channels: 1),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, samples.count))),
      let channel = buffer.floatChannelData?[0]
    else { throw AudioFailure.badFormat }
    samples.withUnsafeBufferPointer { if let base = $0.baseAddress { channel.update(from: base, count: $0.count) } }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Playback.sampleRate, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    try file.write(from: buffer)
  }

  /// A file's first channel as 16 kHz mono.
  public static func read(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
      throw AudioFailure.unreadableFile
    }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else { throw AudioFailure.unreadableFile }
    let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
    if format.sampleRate == Double(listeningSampleRate) { return Array(samples) }
    let resampler = try Resampler(from: format.sampleRate, to: Double(listeningSampleRate))
    return try resampler.process(samples) + resampler.finish()
  }
}
