// Ported from Spark: backend/src/Spark.Speech/Audio/WhisperFeatures.cs. Same steps and constants.
import Foundation

/// Whisper's log-mel features as Smart Turn v3 takes them, from Pipecat 1.12.0's `_whisper_features.py`: 8 s at
/// 16 kHz normalised to zero mean and unit variance; 400-point frames every 160 samples, centred with reflected edges,
/// under a periodic Hann window; 80 Slaney mels; log10, floored 8 below the loudest, then (x + 4) / 4.
enum WhisperFeatures {
  static let samples = 8 * 16_000
  static let mels = 80
  static let frames = 800
  private static let fftLength = 400
  private static let hop = 160

  // 400 = 2⁴·5²: a compile-time constant the FFT always accepts.
  // swift-format-ignore: NeverUseForceTry
  private static let fft = try! Fft(length: fftLength)
  private static let filters = MelFilterbank.slaney(
    sampleRate: 16_000, fftLength: fftLength, mels: mels, minHz: 0, maxHz: 8_000)
  private static let window: [Double] = (0..<fftLength).map { n in
    0.5 - 0.5 * cos(2 * Double.pi * Double(n) / Double(fftLength))
  }

  /// `audio` is exactly 8 s (Smart Turn pads a shorter turn with zeros at the start). `features` gets 80 × 800, mel by
  /// mel: the model's `input_features` [1, 80, 800].
  static func compute(_ audio: UnsafeBufferPointer<Float>, into features: UnsafeMutableBufferPointer<Float>) {
    precondition(audio.count == samples && features.count == mels * frames)

    var mean = 0.0
    for x in audio { mean += Double(x) }
    mean /= Double(audio.count)
    var variance = 0.0
    for x in audio { variance += (Double(x) - mean) * (Double(x) - mean) }
    let scale = 1 / (variance / Double(audio.count) + 1e-7).squareRoot()
    let normalised = audio.map { (Double($0) - mean) * scale }

    // A turn shorter than 8 s starts with zeros: the frames wholly inside them are all the same, so one is worked out and
    // the rest copied (plan 100; not in Spark).
    let quiet = audio.firstIndex { $0 != 0 } ?? audio.count
    // The reference makes 801 frames and drops the last.
    var logs = [Double](repeating: 0, count: mels * frames)
    var frame = [Double](repeating: 0, count: fftLength)
    var power = [Double](repeating: 0, count: fftLength / 2 + 1)
    var scratch = [Double](repeating: 0, count: 3 * fftLength)
    var loudest = -Double.infinity
    frame.withUnsafeMutableBufferPointer { frame in
      power.withUnsafeMutableBufferPointer { power in
        scratch.withUnsafeMutableBufferPointer { scratch in
          for f in 0..<frames {
            // The first two reach over the edge, which reflects, and the last of the zeros is before sample `quiet`.
            if f > 2, f * hop + fftLength / 2 <= quiet {
              for m in 0..<mels { logs[m * frames + f] = logs[m * frames + f - 1] }
              continue
            }
            for j in 0..<fftLength {
              frame[j] = normalised[reflect(f * hop + j - fftLength / 2, normalised.count)] * window[j]
            }
            fft.power(UnsafeBufferPointer(frame), into: power, scratch: scratch)
            let spectrum = UnsafeBufferPointer(power)
            for m in 0..<mels {
              let value = log10(max(1e-10, filters[m].apply(spectrum)))
              logs[m * frames + f] = value
              loudest = max(loudest, value)
            }
          }
        }
      }
    }
    for i in 0..<logs.count { features[i] = Float((max(logs[i], loudest - 8) + 4) / 4) }
  }

  // NumPy's "reflect" padding: the edge sample isn't repeated.
  private static func reflect(_ i: Int, _ length: Int) -> Int {
    i < 0 ? -i : i >= length ? 2 * (length - 1) - i : i
  }
}
