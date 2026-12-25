// Ported from Spark: backend/src/Spark.Speech/Audio/MelFilterbank.cs. Same filters.
import Foundation

/// One mel filter: its weights on the power spectrum's bins from `first` on (zero elsewhere).
struct MelFilter: Sendable {
  let first: Int
  let weights: [Double]

  func apply(_ power: UnsafeBufferPointer<Double>) -> Double {
    var sum = 0.0
    for i in 0..<weights.count { sum += weights[i] * power[first + i] }
    return sum
  }
}

/// Triangular filters on the Slaney mel scale with Slaney's area normalisation, as librosa's
/// `filters.mel(norm="slaney")` builds them. Whisper's features (Smart Turn) and NeMo's (Parakeet) both use them.
enum MelFilterbank {
  static func slaney(sampleRate: Int, fftLength: Int, mels: Int, minHz: Double, maxHz: Double) -> [MelFilter] {
    let bins = fftLength / 2 + 1
    let lowest = hzToMel(minHz)
    let highest = hzToMel(maxHz)
    let edges = (0..<(mels + 2)).map { i in melToHz(lowest + (highest - lowest) * Double(i) / Double(mels + 1)) }
    return (0..<mels).map { m in
      let norm = 2.0 / (edges[m + 2] - edges[m])
      let weights = (0..<bins).map { b in
        let hz = Double(b) * Double(sampleRate) / 2 / Double(bins - 1)
        let rising = (hz - edges[m]) / (edges[m + 1] - edges[m])
        let falling = (edges[m + 2] - hz) / (edges[m + 2] - edges[m + 1])
        return max(0, min(rising, falling)) * norm
      }
      guard let first = weights.firstIndex(where: { $0 > 0 }), let last = weights.lastIndex(where: { $0 > 0 }) else {
        return MelFilter(first: 0, weights: [])
      }
      return MelFilter(first: first, weights: Array(weights[first...last]))
    }
  }

  // Linear below 1 kHz, logarithmic above (Slaney's Auditory Toolbox).
  private static let linearStep = 200.0 / 3
  private static let logFromHz = 1000.0
  private static let logFromMel = logFromHz / linearStep
  private static let logStep = log(6.4) / 27

  private static func hzToMel(_ hz: Double) -> Double {
    hz >= logFromHz ? logFromMel + log(hz / logFromHz) / logStep : hz / linearStep
  }

  private static func melToHz(_ mel: Double) -> Double {
    mel >= logFromMel ? logFromHz * exp(logStep * (mel - logFromMel)) : mel * linearStep
  }
}
