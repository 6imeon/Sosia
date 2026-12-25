import Foundation

/// Parakeet sometimes gives back nothing for speech that is plainly there: a short command with faint hiss around it, or
/// two voices at once (plan 83; research only-my-voice.md §5.4 and §5.6). So the quiet before and after the words is cut
/// off first, and when far fewer words come back than anybody speaks, it hears the sound again in two pieces. The fuller
/// answer wins.
enum SecondTry {
  typealias Recogniser = (UnsafeBufferPointer<Float>) throws -> String

  /// Nobody speaks fewer words than this in a second of speech.
  private static let fewestPerSecond = 1.5
  /// Less speech than this can be one slow word.
  private static let shortest = 0.8
  private static let rate = 16_000

  static func words(in whole: UnsafeBufferPointer<Float>, tries: Int = 2, _ hear: Recogniser) rethrows -> String {
    let audio = UnsafeBufferPointer(rebasing: whole[SoundFrames.loudPart(whole)])
    let first = try hear(audio)
    let frame = Double(SoundFrames.length) / Double(rate)
    let speech = Double(SoundFrames.quiet(audio).count { !$0 }) * frame
    let heard = count(first)
    guard speech >= shortest, Double(heard) < fewestPerSecond * speech else { return first }
    let again: String
    if tries == 0 || speech < 2 * shortest {
      // Too short to split. Another start is enough to make it hear.
      again = try hear(UnsafeBufferPointer(rebasing: audio[(rate / 10)...]))
    } else {
      let cut = quietest(audio)
      again = try [audio[..<cut], audio[cut...]]
        .map { try words(in: UnsafeBufferPointer(rebasing: $0), tries: tries - 1, hear) }
        .filter { !$0.isEmpty }.joined(separator: " ")
    }
    return count(again) > heard ? again : first
  }

  static func count(_ words: String) -> Int {
    words.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }.count
  }

  /// The quietest tenth of a second in the middle of the sound, to cut it at.
  private static func quietest(_ audio: UnsafeBufferPointer<Float>) -> Int {
    let (from, to) = (audio.count * 3 / 10, audio.count * 7 / 10)
    var best = (at: from, sum: Float.infinity)
    for start in stride(from: from, to: to, by: rate / 20) {
      var sum: Float = 0
      for sample in audio[start..<min(start + rate / 10, audio.count)] { sum += sample * sample }
      if sum < best.sum { best = (start, sum) }
    }
    return min(best.at + rate / 20, audio.count)
  }
}
