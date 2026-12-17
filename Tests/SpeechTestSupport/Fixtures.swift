// Ported from Spark: backend/tests/Spark.Speech.Tests/Fixtures.cs (the fixture readers and generated audio).
import Foundation

/// Spark's fixture speech and the reference outputs, copied into `Tests/Fixtures/local/` by
/// `scripts/fetch-fixtures.sh` (git-ignored: some clips hold names). `SOSIA_FIXTURES` points elsewhere. Tests that need
/// them are skipped when they are absent.
public enum Fixtures {
  public static let rate = 16_000

  public static let clips = ["calendar", "meeting", "reply-start", "reply-end", "budget", "okay", "stop"]

  public static let folder: URL = {
    if let path = ProcessInfo.processInfo.environment["SOSIA_FIXTURES"] { return URL(fileURLWithPath: path) }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/local")
  }()

  public static var available: Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent("reference.json").path)
  }

  public static func expected() throws -> Reference {
    try JSONDecoder().decode(Reference.self, from: Data(contentsOf: folder.appendingPathComponent("reference.json")))
  }

  public static func pcm(_ clip: String) throws -> [Int16] {
    let data = try Data(contentsOf: folder.appendingPathComponent(clip + ".pcm"))
    return data.withUnsafeBytes { bytes in bytes.bindMemory(to: Int16.self).map { Int16(littleEndian: $0) } }
  }

  public static func samples(_ clip: String) throws -> [Float] {
    try pcm(clip).map { Float($0) / 32768 }
  }

  public static func floats(_ file: String) throws -> [Float] {
    let data = try Data(contentsOf: folder.appendingPathComponent(file))
    return data.withUnsafeBytes { bytes in
      bytes.bindMemory(to: UInt32.self).map { Float(bitPattern: UInt32(littleEndian: $0)) }
    }
  }

  public static func silence(_ seconds: Double) -> [Int16] {
    [Int16](repeating: 0, count: Int(seconds * Double(rate)))
  }

  /// A 220 Hz tone: loud enough for the loudness gate, and speech to the fake detector.
  public static func tone(_ seconds: Double, amplitude: Double = 0.5) -> [Int16] {
    (0..<Int(seconds * Double(rate))).map { i in
      Int16(amplitude * 32767 * sin(2 * Double.pi * 220 * Double(i) / Double(rate)))
    }
  }

  public static func join(_ parts: [Int16]...) -> [Int16] { parts.flatMap { $0 } }

  /// A quiet room under the speech, about −70 dBFS, the same every run: real silence is never exact zeros. Spark used
  /// .NET's `Random(7)`; this uses SplitMix64 seeded with 7, which is just as fixed.
  public static func withRoomNoise(_ audio: [Int16]) -> [Int16] {
    var random = SplitMix64(seed: 7)
    return audio.map { sample in
      Int16(clamping: Int(sample) + Int.random(in: -10...10, using: &random))
    }
  }

  public static func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }
}

/// `reference.json`: what the reference implementations gave for the fixture clips.
public struct Reference: Decodable, Sendable {
  public let parakeet: [String: String]
  public let nemoFrames: Int
  public let smartTurn: [String: Float]
  public let silero: [Float]
  public let volume: [Double]
}

/// A small seeded generator, so generated test data is the same every run.
public struct SplitMix64: RandomNumberGenerator, Sendable {
  private var state: UInt64

  public init(seed: UInt64) { state = seed }

  public mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  /// A double in [0, 1), as .NET's `NextDouble` gives.
  public mutating func nextDouble() -> Double { Double(next() >> 11) * 0x1p-53 }
}
