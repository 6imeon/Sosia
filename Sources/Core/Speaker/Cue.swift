import AudioIO
import Foundation

/// A short sound in place of words (docs/research/quiet-replies.md §2). Made in code at `Playback`'s rate, so there
/// is no file to ship, and played through Sosia's own output, so the echo canceller hears it like Sosia's voice.
public enum Cue: Sendable {
  /// A soft, low knock: the thing asked for is done.
  case done
  /// A small, high tick, softer than the knock: a remark is written down (plan 106).
  case noted

  /// Mono samples at `Playback.sampleRate`.
  public var samples: [Float] {
    switch self {
    case .done: Self.thump
    case .noted: Self.tick
    }
  }

  /// How long the thump lasts, in seconds.
  static let length = 0.18
  /// Its loudest sample: well under Sosia's voice.
  static let peak: Float = 0.25

  /// A tone gliding from 150 Hz down to 75 Hz, with its octave, under a 4 ms rise and a fast fall. A laptop's
  /// speakers can't play much below 100 Hz, so the octave carries the knock and the fundamental gives it weight.
  private static let thump: [Float] = {
    let rate = Double(Playback.sampleRate)
    let count = Int(rate * length)
    let rise = rate * 0.004
    let fall = 0.045
    var phase = 0.0
    var out = [Float](repeating: 0, count: count)
    for index in 0..<count {
      let time = Double(index) / rate
      let progress = Double(index) / Double(count)
      // Exponential glide: an octave down over the sound.
      let frequency = 150 * pow(0.5, progress)
      phase += 2 * Double.pi * frequency / rate
      let envelope = min(1, Double(index) / rise) * exp(-time / fall)
      // The last 10 ms fade to silence, so it ends without a click.
      let tail = min(1, Double(count - index) / (rate * 0.01))
      let tone = sin(phase) + 0.45 * sin(2 * phase)
      out[index] = Float(tone * envelope * tail)
    }
    // Scaled so the loudest sample is exactly `peak`.
    let loudest = out.map(abs).max() ?? 0
    return loudest > 0 ? out.map { $0 / loudest * peak } : out
  }()

  static let tickPeak: Float = 0.09

  /// Two short partials, as a pencil's tap on wood: gone in 40 ms, so it can come between two words.
  private static let tick: [Float] = {
    let rate = Double(Playback.sampleRate)
    let count = Int(rate * 0.04)
    let rise = rate * 0.002
    var out = [Float](repeating: 0, count: count)
    for index in 0..<count {
      let time = Double(index) / rate
      let envelope = min(1, Double(index) / rise) * exp(-time / 0.008) * min(1, Double(count - index) / (rate * 0.005))
      out[index] = Float((sin(2 * .pi * 1_180 * time) + 0.35 * sin(2 * .pi * 2_630 * time)) * envelope)
    }
    let loudest = out.map(abs).max() ?? 0
    return loudest > 0 ? out.map { $0 / loudest * tickPeak } : out
  }()
}
