import Synchronization

/// A loudness that one thread writes and others read, with no lock: an RMS in [0, 1], stored as its bits.
public final class Level: Sendable {
  private let bits = Atomic<UInt32>(0)

  public init() {}

  public var value: Float { Float(bitPattern: bits.load(ordering: .relaxed)) }

  /// Clamped to [0, 1], so a loud clip can't push the overlay past full.
  func set(_ value: Float) { bits.store(min(max(value, 0), 1).bitPattern, ordering: .relaxed) }

  /// The RMS of `samples`: no allocation, so it can run on an audio thread.
  static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
    if samples.isEmpty { return 0 }
    var sum: Float = 0
    for sample in samples { sum += sample * sample }
    return (sum / Float(samples.count)).squareRoot()
  }
}

/// The two levels the overlay draws: what the microphone hears and what Sosia is saying. AudioIO owns and writes
/// them; the overlay (plan 07) only reads. This replaces the overlay-side `VoiceLevels` sketched in
/// docs/research/edge-look.md §3.5, with `input` and `output` for its `mic` and `playback`.
public final class VoiceLevels: Sendable {
  public let input: Level
  public let output: Level

  init(input: Level, output: Level) {
    self.input = input
    self.output = output
  }
}
