// Ported from Spark: backend/src/Spark.App/Voice/SpeechTrim.cs. Same threshold, frame, lead-in, tail and wait.
import Foundation

/// Trims the near-silence a voice puts around its words, for one speech request's audio as it streams (speechy's
/// measured values: worth about 140 ms at a turn's start and 420 ms between chunks). Audio is PCM16, little-endian,
/// mono.
///
/// - A 10 ms frame is sound when its RMS reaches `soundDbfs`. Phonon's silence sits at -60 to -80 dBFS; soft openings
///   (f, th, h) rise from about -57 over the 50 ms before they reach -50.
/// - Lead-in, for a turn's first request only: what comes before the first sound is cut to `leadIn`. The pauses
///   between a reply's sentences stay as the voice makes them.
/// - Tail, for every request: quiet after the last sound is held, played if more sound follows, and cut to `tail` when
///   the request ends.
/// - No sound within `maxWait`, or none at all: the request plays as it was. The trim assumes a voice whose words reach
///   the threshold, and a voice that doesn't should be heard, not cut.
///
/// Pushes may split samples: only whole samples are ever returned. The voice streams several times faster than real
/// time, so holding a pause stays ahead of playback.
public struct SpeechTrim: Sendable {
  public enum Failure: Error, Equatable {
    /// Under 100 Hz a 10 ms frame has no whole sample.
    case sampleRateTooLow
    /// The request's audio has already ended.
    case ended
  }

  public static let soundDbfs = -50.0
  public static let frame = Duration.milliseconds(10)
  public static let leadIn = Duration.milliseconds(50)
  public static let tail = Duration.milliseconds(150)
  public static let maxWait = Duration.seconds(1)

  // Counted in whole frames, so every cut falls on the frame grid and a frame is never measured twice.
  private static let leadInFrames = Int(leadIn / frame)
  private static let tailFrames = Int(tail / frame)
  private static let maxWaitFrames = Int(maxWait / frame)

  private let trimLeadIn: Bool
  private let frameBytes: Int
  private let soundEnergy: Double
  private var held: [UInt8] = []
  private var measured = 0  // whole frames at the start of what's held already measured, all quiet
  private var heard = false
  private var asItWas = false
  private var ended = false

  /// - Parameter firstOfTurn: Trim the lead-in too: this request starts the turn's speech.
  public init(sampleRate: Int, firstOfTurn: Bool) throws(Failure) {
    if sampleRate < 100 { throw .sampleRateTooLow }
    trimLeadIn = firstOfTurn
    let samples = sampleRate * 10 / 1000
    frameBytes = samples * 2
    // A frame's summed squares at the threshold's RMS, so measuring needs no square root or logarithm.
    let amplitude = 32_768 * pow(10, Self.soundDbfs / 20)
    soundEnergy = Double(samples) * amplitude * amplitude
    held.reserveCapacity(4_096)
  }

  /// More of the request's audio; returns what may be played now (possibly nothing).
  public mutating func push(_ audio: some Collection<UInt8>) throws(Failure) -> [UInt8] {
    if ended { throw .ended }
    held.append(contentsOf: audio)
    if asItWas { return release(0, held.count & ~1) }

    var (from, to) = (0, 0)
    while (measured + 1) * frameBytes <= held.count {
      if isSound(measured * frameBytes) {
        if !heard && trimLeadIn { from = max(0, measured - Self.leadInFrames) * frameBytes }
        heard = true
        to = (measured + 1) * frameBytes
      } else if !heard && measured + 1 >= Self.maxWaitFrames {
        // A second with no sound: give up on trimming this request.
        asItWas = true
        return release(0, held.count & ~1)
      }
      measured += 1
    }
    return release(from, to)
  }

  /// The request's audio has ended: the rest, its tail cut, whole samples only.
  public mutating func end() throws(Failure) -> [UInt8] {
    if ended { throw .ended }
    ended = true
    let end = heard && !asItWas ? min(held.count, Self.tailFrames * frameBytes) : held.count
    return release(0, end & ~1)
  }

  // Returns [from, to) of what's held and lets go of everything before to; what's before from is dropped.
  private mutating func release(_ from: Int, _ to: Int) -> [UInt8] {
    if to <= 0 { return [] }
    let released = Array(held[from..<to])
    held.removeFirst(to)
    measured = max(0, measured - to / frameBytes)
    return released
  }

  private func isSound(_ offset: Int) -> Bool {
    var energy: Int64 = 0
    var i = offset
    while i < offset + frameBytes {
      let sample = Int64(Int16(bitPattern: UInt16(held[i]) | UInt16(held[i + 1]) << 8))
      energy += sample * sample
      i += 2
    }
    return Double(energy) >= soundEnergy
  }
}
