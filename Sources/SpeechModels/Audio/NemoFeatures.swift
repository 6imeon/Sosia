// Ported from Spark: backend/src/Spark.Speech/Audio/NemoFeatures.cs. Same steps and constants.
import Foundation

/// Parakeet's 128-mel features as onnx-asr 0.12.0's NumPy preprocessor computes them on CPU: pre-emphasis 0.97;
/// 512-point frames every 160 samples, centred with 256 zeros each side, under a 400-sample Hann window; the power
/// spectrum through 128 Slaney mels; log with a 2⁻²⁴ guard; then each mel normalised to zero mean and unit variance
/// over the clip. One frame per 160 samples, rounded down.
enum NemoFeatures {
  static let mels = 128
  private static let fftLength = 512
  private static let windowLength = 400
  private static let hop = 160
  private static let preEmphasis = 0.97
  private static let logGuard = pow(2.0, -24.0)

  // 512 = 2⁹: a compile-time constant the FFT always accepts.
  // swift-format-ignore: NeverUseForceTry
  private static let fft = try! Fft(length: fftLength)
  private static let filters = MelFilterbank.slaney(
    sampleRate: 16_000, fftLength: fftLength, mels: mels, minHz: 0, maxHz: 8_000)

  // NumPy's symmetric Hann window, centred in the 512-point frame.
  private static let window: [Double] = (0..<fftLength).map { index in
    let n = index - (fftLength - windowLength) / 2
    return n >= 0 && n < windowLength ? 0.5 - 0.5 * cos(2 * Double.pi * Double(n) / Double(windowLength - 1)) : 0
  }

  static func frameCount(samples: Int) -> Int { samples / hop }

  /// 128 × frames, mel by mel: the encoder's `audio_signal` [1, 128, frames]. Nil under two frames (20 ms), because the
  /// variance divides by frames − 1.
  static func compute(_ audio: UnsafeBufferPointer<Float>) -> [Float]? {
    let frames = frameCount(samples: audio.count)
    guard frames >= 2 else { return nil }

    var emphasised = [Double](repeating: 0, count: audio.count)
    emphasised[0] = Double(audio[0])
    for i in 1..<audio.count { emphasised[i] = Double(audio[i]) - preEmphasis * Double(audio[i - 1]) }

    var logs = [Double](repeating: 0, count: mels * frames)
    var frame = [Double](repeating: 0, count: fftLength)
    var power = [Double](repeating: 0, count: fftLength / 2 + 1)
    var scratch = [Double](repeating: 0, count: 3 * fftLength)
    frame.withUnsafeMutableBufferPointer { frame in
      power.withUnsafeMutableBufferPointer { power in
        scratch.withUnsafeMutableBufferPointer { scratch in
          for f in 0..<frames {
            // Frame f starts 256 samples before sample f·160, in the zero padding at the start.
            for j in 0..<fftLength {
              let i = f * hop + j - fftLength / 2
              frame[j] = i >= 0 && i < emphasised.count ? emphasised[i] * window[j] : 0
            }
            fft.power(UnsafeBufferPointer(frame), into: power, scratch: scratch)
            let spectrum = UnsafeBufferPointer(power)
            for m in 0..<mels { logs[m * frames + f] = log(filters[m].apply(spectrum) + logGuard) }
          }
        }
      }
    }

    var features = [Float](repeating: 0, count: mels * frames)
    for m in 0..<mels {
      let row = logs[(m * frames)..<((m + 1) * frames)]
      var mean = 0.0
      for x in row { mean += x }
      mean /= Double(frames)
      var variance = 0.0
      for x in row { variance += (x - mean) * (x - mean) }
      let deviation = (variance / Double(frames - 1)).squareRoot() + 1e-5
      for f in 0..<frames { features[m * frames + f] = Float((logs[m * frames + f] - mean) / deviation) }
    }
    return features
  }
}
