import Foundation

/// The 80 mel features WeSpeaker's model was trained on, as Kaldi computes them (plan 83): samples as 16-bit values, 25 ms
/// frames every 10 ms with none hanging over the end, each less its mean, pre-emphasis 0.97, a Hamming window, the power
/// spectrum of 512 points, 80 mels from 20 Hz to 8 kHz, and the log. Then each mel less its mean over the clip.
enum KaldiFeatures {
  static let mels = 80
  private static let fftLength = 512
  private static let windowLength = 400
  private static let hop = 160
  private static let preEmphasis = 0.97
  /// The least a log is taken of: the smallest step of a 32-bit float.
  private static let floor = Double(Float.ulpOfOne)

  // 512 = 2⁹: a compile-time constant the FFT always accepts.
  // swift-format-ignore: NeverUseForceTry
  private static let fft = try! Fft(length: fftLength)
  private static let window = (0..<windowLength).map { i in
    0.54 - 0.46 * cos(2 * Double.pi * Double(i) / Double(windowLength - 1))
  }
  /// Triangles even on the mel scale, each rising and falling between its neighbours' middles.
  private static let filters: [MelFilter] = {
    func mel(_ hz: Double) -> Double { 1127 * log(1 + hz / 700) }
    let (low, high) = (mel(20), mel(8_000))
    let step = (high - low) / Double(mels + 1)
    let width = 16_000 / Double(fftLength)
    return (0..<mels).map { m in
      let (left, centre, right) = (low + Double(m) * step, low + Double(m + 1) * step, low + Double(m + 2) * step)
      let weights = (0..<(fftLength / 2)).map { bin in
        let at = mel(width * Double(bin))
        return at <= left || at >= right ? 0 : at <= centre ? (at - left) / step : (right - at) / step
      }
      guard let first = weights.firstIndex(where: { $0 > 0 }), let last = weights.lastIndex(where: { $0 > 0 }) else {
        return MelFilter(first: 0, weights: [])
      }
      return MelFilter(first: first, weights: Array(weights[first...last]))
    }
  }()

  static func frameCount(samples: Int) -> Int { samples < windowLength ? 0 : 1 + (samples - windowLength) / hop }

  /// Frame by frame, 80 values each. Empty for under 25 ms.
  static func compute(_ audio: UnsafeBufferPointer<Float>) -> [Float] {
    let frames = frameCount(samples: audio.count)
    var features = [Double](repeating: 0, count: frames * mels)
    var frame = [Double](repeating: 0, count: fftLength)
    var power = [Double](repeating: 0, count: fftLength / 2 + 1)
    var scratch = [Double](repeating: 0, count: 3 * fftLength)
    frame.withUnsafeMutableBufferPointer { frame in
      power.withUnsafeMutableBufferPointer { power in
        scratch.withUnsafeMutableBufferPointer { scratch in
          for f in 0..<frames {
            var mean = 0.0
            for i in 0..<windowLength {
              frame[i] = Double(audio[f * hop + i]) * 32768
              mean += frame[i]
            }
            mean /= Double(windowLength)
            for i in 0..<windowLength { frame[i] -= mean }
            for i in stride(from: windowLength - 1, to: 0, by: -1) { frame[i] -= preEmphasis * frame[i - 1] }
            frame[0] -= preEmphasis * frame[0]
            for i in 0..<windowLength { frame[i] *= window[i] }
            for i in windowLength..<fftLength { frame[i] = 0 }
            fft.power(UnsafeBufferPointer(frame), into: power, scratch: scratch)
            let spectrum = UnsafeBufferPointer(power)
            for m in 0..<mels { features[f * mels + m] = log(max(filters[m].apply(spectrum), floor)) }
          }
        }
      }
    }
    for m in 0..<mels {
      var mean = 0.0
      for f in 0..<frames { mean += features[f * mels + m] }
      mean /= Double(max(frames, 1))
      for f in 0..<frames { features[f * mels + m] -= mean }
    }
    return features.map(Float.init)
  }
}
