// Ported from Spark: backend/src/Spark.Speech/Audio/Loudness.cs. Same filters, gate and scale.
import Foundation

/// Loudness on the scale speechy's minimum volume of 0.6 is set on: Pipecat 1.12.0 measures the last 400 ms as one
/// ITU-R BS.1770 gating block (libloudness: K-weighting, then −0.691 + 10·log10 of the mean square, gated at −70 LUFS),
/// and maps −110 to −10 LUFS onto 0 to 1. So 0.6 is about −50 LUFS. The K-weighting is libebur128's, at 16 kHz.
public enum Loudness {
  public static let sampleRate = 16_000
  /// One 400 ms block.
  public static let block = sampleRate * 400 / 1000

  private static let highShelf: Biquad = {
    // BS.1770's two stages, by libebur128's formulas for any sample rate.
    let k = tan(Double.pi * 1681.974450955533 / Double(sampleRate))
    let q = 0.7071752369554196
    let vh = pow(10, 3.999843853973347 / 20)
    let vb = pow(vh, 0.4996667741545416)
    let a0 = 1 + k / q + k * k
    return Biquad(
      b0: (vh + vb * k / q + k * k) / a0, b1: 2 * (k * k - vh) / a0, b2: (vh - vb * k / q + k * k) / a0,
      a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
  }()

  private static let highPass: Biquad = {
    let k = tan(Double.pi * 38.13547087602444 / Double(sampleRate))
    let q = 0.5003270373238773
    let a0 = 1 + k / q + k * k
    return Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
  }()

  /// From 0 (quiet: −110 LUFS or less, or under the absolute gate) to 1 (−10 LUFS or louder). `samples` is one block.
  public static func level(_ samples: UnsafeBufferPointer<Float>) -> Double {
    precondition(samples.count == block, "Loudness takes one \(block)-sample block.")
    // Each block is filtered from rest, as Pipecat measures each one afresh.
    var shelf = highShelf
    var pass = highPass
    var sum = 0.0
    for sample in samples {
      let weighted = pass.next(shelf.next(Double(sample)))
      sum += weighted * weighted
    }
    let lufs = -0.691 + 10 * log10(sum / Double(samples.count))
    if lufs.isNaN || lufs < -70 { return 0 }
    return min(max((lufs + 110) / 100, 0), 1)
  }

  public static func level(_ samples: [Float]) -> Double {
    samples.withUnsafeBufferPointer { level($0) }
  }

  /// One second-order stage, direct form I, with its own state.
  private struct Biquad {
    let b0: Double
    let b1: Double
    let b2: Double
    let a1: Double
    let a2: Double
    private var x1 = 0.0
    private var x2 = 0.0
    private var y1 = 0.0
    private var y2 = 0.0

    init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
      (self.b0, self.b1, self.b2, self.a1, self.a2) = (b0, b1, b2, a1, a2)
    }

    mutating func next(_ x: Double) -> Double {
      let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
      (x2, x1, y2, y1) = (x1, x, y1, y)
      return y
    }
  }
}
