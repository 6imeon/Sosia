/// A voice: speakable text in, audio out as it is made.
public protocol TextToSpeech: Sendable {
  /// For logs and the settings: never what it says.
  var name: String { get }

  /// Gets the voice ready (loads its model, warms it up), so the first reply doesn't wait for that. Optional:
  /// `speak` does whatever is still needed.
  func prepare() async throws

  /// One chunk of speakable text as PCM16, little-endian, mono, at `Playback.sampleRate` (24 kHz), piece by piece as
  /// it's made. Cancelling the task that reads it stops the voice.
  func speak(_ text: String) -> AsyncThrowingStream<[UInt8], any Error>

  /// Something may be said within a second or two: a voice whose model rests after some quiet wakes it, silently. Optional.
  func warm() async
}

extension TextToSpeech {
  public func prepare() async throws {}
  public func warm() async {}
}

/// PCM16 little-endian bytes to and from Float samples in [-1, 1].
public enum PCM16 {
  public static func floats(_ bytes: [UInt8]) -> [Float] {
    var floats = [Float](repeating: 0, count: bytes.count / 2)
    for i in floats.indices {
      let sample = Int16(bitPattern: UInt16(bytes[2 * i]) | UInt16(bytes[2 * i + 1]) << 8)
      floats[i] = Float(sample) / 32_768
    }
    return floats
  }

  public static func bytes(_ floats: some Collection<Float>) -> [UInt8] {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(floats.count * 2)
    for value in floats {
      let sample = Int16(max(-32_768, min(32_767, (value * 32_768).rounded())))
      let bits = UInt16(bitPattern: sample)
      bytes.append(UInt8(truncatingIfNeeded: bits))
      bytes.append(UInt8(truncatingIfNeeded: bits >> 8))
    }
    return bytes
  }
}
