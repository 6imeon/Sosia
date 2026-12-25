import Foundation

/// What a voice sounds like: 256 numbers, of length 1 together (plan 83). They describe a person's body, so they stay on
/// this Mac and are never logged.
public struct VoicePrint: Sendable, Equatable, Codable, CustomStringConvertible {
  public static let size = 256
  let values: [Float]

  /// Nil unless there are 256 real numbers that aren't all zero.
  public init?(_ values: [Float]) {
    let length = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
    guard values.count == Self.size, length.isFinite, length > 0 else { return nil }
    self.values = values.map { $0 / length }
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.singleValueContainer().decode([Float].self)
    guard let print = Self(values) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a voice."))
    }
    self = print
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(values)
  }

  /// One voice from several readings of it; nil without any.
  public static func mean(_ readings: [VoicePrint]) -> VoicePrint? {
    VoicePrint((0..<size).map { i in readings.reduce(0) { $0 + $1.values[i] } })
  }

  /// How alike two voices are: 1 is the same, and strangers are about 0.
  public func likeness(_ other: VoicePrint) -> Float {
    var sum: Float = 0
    for i in 0..<Self.size { sum += values[i] * other.values[i] }
    return sum
  }

  public var description: String { "a voice" }
}

/// Tells what a voice sounds like. The tests use a fake.
public protocol VoicePrinter: AnyObject {
  func print(_ audio: UnsafeBufferPointer<Float>) throws -> VoicePrint
}

/// WeSpeaker's ResNet34-LM, trained on VoxCeleb (CC BY 4.0): any length of speech at 16 kHz to a `VoicePrint`. Not for use
/// from two threads at once.
public final class VoiceModel: VoicePrinter {
  private let session: OrtSession
  private let inputs = OrtNames(["feats"])
  private let outputs = OrtNames(["embs"])

  /// It takes 1.5 s of sound in about 25 ms on four threads.
  init(model: URL, threads: Int = 4) throws { session = try OrtSession(model: model, threads: threads) }

  public convenience init(store: ModelStore) throws { try self.init(model: store.voice) }

  struct NoVoice: Error {}

  public func print(_ audio: UnsafeBufferPointer<Float>) throws -> VoicePrint {
    let frames = KaldiFeatures.frameCount(samples: audio.count)
    guard frames > 0 else { throw NoVoice() }
    let features = try KaldiFeatures.compute(audio).withUnsafeBufferPointer {
      try OrtTensor(shape: [1, frames, KaldiFeatures.mels], copying: $0)
    }
    let result = try session.run([features], names: inputs, outputs: outputs)[0].withData(Float.self) { Array($0) }
    guard let print = VoicePrint(result) else { throw NoVoice() }
    return print
  }
}
