import Foundation

/// Keeps the parts of a sound in which somebody speaks, as it comes in: a steady hiss is as loud as itself, so loudness
/// alone would learn the voice of an empty room (plan 83).
public final class SpeechOnly {
  /// The listener's own bar for speech.
  private static let sure: Float = 0.7
  private static let window = SileroVad.window

  public private(set) var samples: [Float] = []
  private var waiting: [Float] = []
  private let detector: any VoiceDetector

  public init(detector: any VoiceDetector) { self.detector = detector }

  /// A Silero of its own, so a reading never disturbs the listener's.
  public static func detector(store: ModelStore) throws -> any VoiceDetector {
    try SileroVad(model: store.silero).newDetector()
  }

  public func hear(_ sound: [Float]) throws {
    waiting += sound
    var at = 0
    while at + Self.window <= waiting.count {
      let window = waiting[at..<(at + Self.window)]
      if try window.withUnsafeBufferPointer({ try detector.confidence($0) }) >= Self.sure { samples += window }
      at += Self.window
    }
    waiting.removeFirst(at)
  }
}

/// What the owner reads out for "Only my voice" to learn their voice (plan 83). The sound is only ever in memory.
public enum VoiceReading {
  /// The least speech a voice is learned from, in seconds.
  public static let needed = 15.0
  private static let rate = 16_000

  /// How much of the sound is speech, in seconds.
  public static func speech(in samples: [Float]) -> Double {
    Double(speechOnly(samples).count) / Double(rate)
  }

  /// The reading's voice, from its speech alone; nil when there isn't enough of it.
  public static func print(of samples: [Float], with printer: any VoicePrinter) throws -> VoicePrint? {
    let speech = speechOnly(samples)
    guard Double(speech.count) >= needed * Double(rate) else { return nil }
    return try speech.withUnsafeBufferPointer { try printer.print($0) }
  }

  /// Whether each few seconds of the reading sound like the whole of it, so nobody else was talking too.
  public static func isOneVoice(
    _ samples: [Float], _ voice: VoicePrint, with printer: any VoicePrinter
  ) throws -> Bool { try pieces(samples, voice, with: printer).allSatisfy { $0 >= likeWhole } }

  /// How like the whole reading each 4 s of it is.
  public static func pieces(
    _ samples: [Float], _ voice: VoicePrint, with printer: any VoicePrinter
  ) throws -> [Float] {
    let speech = speechOnly(samples)
    let piece = 4 * rate
    guard speech.count >= piece else { return [] }
    // The last piece ends where the speech does, so none of it goes unheard.
    let starts = Array(stride(from: 0, to: speech.count - piece, by: piece)) + [speech.count - piece]
    return try starts.map { start in
      try speech[start..<(start + piece)].withUnsafeBufferPointer { try printer.print($0).likeness(voice) }
    }
  }

  /// All 64 readings by one person were above this; 61 of 66 by two people in turn, and all 66 with somebody joining in at
  /// the end, below (only-my-voice.md §5.7).
  private static let likeWhole: Float = 0.65

  /// Without its quiet frames: 30 dB or more below the loud ones.
  private static func speechOnly(_ samples: [Float]) -> [Float] {
    samples.withUnsafeBufferPointer { samples in
      let levels = SoundFrames.levels(samples)
      let limit = SoundFrames.faintest(levels)
      return levels.indices.filter { levels[$0] > limit }.flatMap { frame in
        samples[(frame * SoundFrames.length)..<((frame + 1) * SoundFrames.length)]
      }
    }
  }
}
