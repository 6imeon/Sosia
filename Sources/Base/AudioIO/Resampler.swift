import AVFAudio

/// Mono Float32 from one sample rate to another, as it streams, with `AVAudioConverter`. One owner at a time: it is
/// not Sendable. Not for an audio thread: it allocates.
public final class Resampler {
  public enum Failure: Error {
    case badFormat
    /// `AVAudioConverter` failed, or a buffer couldn't be made.
    case conversion
  }

  public let from: Double
  public let to: Double
  private let input: AVAudioFormat
  private let output: AVAudioFormat
  private let converter: AVAudioConverter

  public init(from: Double, to: Double) throws(Failure) {
    guard let input = AVAudioFormat(standardFormatWithSampleRate: from, channels: 1),
      let output = AVAudioFormat(standardFormatWithSampleRate: to, channels: 1),
      let converter = AVAudioConverter(from: input, to: output)
    else { throw .badFormat }
    self.from = from
    self.to = to
    self.input = input
    self.output = output
    self.converter = converter
    // Good quality for speech, at a cost far below real time.
    converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue
  }

  /// More samples in; what the converter can give out so far.
  public func process(_ samples: UnsafeBufferPointer<Float>) throws(Failure) -> [Float] {
    if samples.isEmpty { return [] }
    guard let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(samples.count)),
      let channel = buffer.floatChannelData?[0], let base = samples.baseAddress
    else { throw .conversion }
    channel.update(from: base, count: samples.count)
    buffer.frameLength = AVAudioFrameCount(samples.count)
    return try convert(buffer, ending: false)
  }

  public func process(_ samples: [Float]) throws(Failure) -> [Float] {
    try samples.withUnsafeBufferPointer { (buffer) throws(Failure) in try process(buffer) }
  }

  /// No more input: what the converter still holds. The resampler can be used again afterwards.
  public func finish() throws(Failure) -> [Float] {
    defer { converter.reset() }
    return try convert(nil, ending: true)
  }

  private func convert(_ buffer: AVAudioPCMBuffer?, ending: Bool) throws(Failure) -> [Float] {
    var given = buffer == nil
    var result: [Float] = []
    let capacity = AVAudioFrameCount(Double(buffer?.frameLength ?? 0) * to / from) + 1_024
    while true {
      guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { throw .conversion }
      var error: NSError?
      let status = converter.convert(to: out, error: &error) { _, status in
        if given {
          status.pointee = ending ? .endOfStream : .noDataNow
          return nil
        }
        given = true
        status.pointee = .haveData
        return buffer
      }
      if let channel = out.floatChannelData?[0], out.frameLength > 0 {
        result.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
      }
      if status == .error || error != nil { throw .conversion }
      // `.haveData`: the output filled up and there may be more.
      if status != .haveData { return result }
    }
  }
}
