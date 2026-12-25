import Foundation

/// How loud each 20 ms of a sound is, and which of it is quiet (plan 83). Not from Spark.
public enum SoundFrames {
  public static let length = 320

  /// Each whole frame's level, in decibels.
  public static func levels(_ audio: UnsafeBufferPointer<Float>) -> [Double] {
    (0..<(audio.count / length)).map { frame in
      var sum = 0.0
      for i in (frame * length)..<((frame + 1) * length) { sum += Double(audio[i]) * Double(audio[i]) }
      return 10 * log10(sum / Double(length) + 1e-10)
    }
  }

  /// The value `part` (0 to 1) of the way up the sorted values, between neighbours as NumPy's `percentile`.
  static func percentile(_ values: [Double], _ part: Double) -> Double {
    let sorted = values.sorted()
    guard let last = sorted.last else { return 0 }
    let at = part * Double(sorted.count - 1)
    let below = Int(at)
    guard below + 1 < sorted.count else { return last }
    return sorted[below] + (sorted[below + 1] - sorted[below]) * (at - Double(below))
  }

  /// Which frames are quiet: 28 dB or more below the loud ones.
  public static func quiet(_ audio: UnsafeBufferPointer<Float>) -> [Bool] {
    let levels = levels(audio)
    let limit = percentile(levels, 0.9) - 28
    return levels.map { $0 < limit }
  }

  /// The faintest a frame of speech is: 30 dB below the loud ones.
  static func faintest(_ levels: [Double]) -> Double { percentile(levels, 0.95) - 30 }

  /// The sound without the quiet before and after it: from 0.1 s before the first frame within 30 dB of the loud ones,
  /// to 0.3 s after the last. With less after it, Parakeet more often takes a sentence broken off in the middle for a
  /// finished one, and the turn would end. In whole frames, so what is cut lines up with the frames it was judged by.
  public static func loudPart(_ audio: UnsafeBufferPointer<Float>) -> Range<Int> {
    let levels = levels(audio)
    // Too short to tell.
    guard levels.count >= 6 else { return 0..<audio.count }
    let limit = faintest(levels)
    guard let first = levels.firstIndex(where: { $0 >= limit }), let last = levels.lastIndex(where: { $0 >= limit })
    else { return 0..<audio.count }
    let end = last + 1 + after
    return (max(0, first - before) * length)..<(end >= levels.count ? audio.count : end * length)
  }

  private static let before = 5
  private static let after = 15
}
