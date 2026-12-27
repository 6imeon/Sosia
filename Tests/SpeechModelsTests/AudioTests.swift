// Ported from Spark: backend/tests/Spark.Speech.Tests/AudioTests.cs.
import Foundation
import SpeechTestSupport
import Testing

@testable import SpeechModels

/// Sosia's own signal processing against a direct DFT and the reference implementations' outputs.
@Suite struct AudioTests {
  @Test(arguments: [400, 512, 7 * 5 * 3, 1])
  func theFftMatchesADirectDft(length: Int) throws {
    var random = SplitMix64(seed: UInt64(length))
    let re = (0..<length).map { _ in random.nextDouble() - 0.5 }
    let im = (0..<length).map { _ in random.nextDouble() - 0.5 }

    let out = try Fft(length: length).forward(re: re, im: im)

    for k in 0..<length {
      var sumRe = 0.0
      var sumIm = 0.0
      for n in 0..<length {
        let angle = -2 * Double.pi * Double(k) * Double(n) / Double(length)
        sumRe += re[n] * cos(angle) - im[n] * sin(angle)
        sumIm += re[n] * sin(angle) + im[n] * cos(angle)
      }
      #expect(abs(sumRe - out.re[k]) <= 1e-9)
      #expect(abs(sumIm - out.im[k]) <= 1e-9)
    }
  }

  @Test func theFftRefusesALengthWithALargePrimeFactor() {
    #expect(throws: Fft.Failure.badLength(2 * 11)) { try Fft(length: 2 * 11) }
  }

  @Test(.enabled(if: Fixtures.available, "run scripts/fetch-fixtures.sh"))
  func whisperFeaturesMatchPipecatsForSmartTurn() throws {
    let audio = try Fixtures.samples("calendar")
    var padded = [Float](repeating: 0, count: WhisperFeatures.samples)
    padded.replaceSubrange((padded.count - audio.count)..., with: audio)
    var features = [Float](repeating: 0, count: WhisperFeatures.mels * WhisperFeatures.frames)

    padded.withUnsafeBufferPointer { input in
      features.withUnsafeMutableBufferPointer { WhisperFeatures.compute(input, into: $0) }
    }

    try expectClose(Fixtures.floats("calendar.whisper"), features, tolerance: 1e-4)
  }

  /// Plan 100: the zeros before a short turn are worked out once. A first sample too small to change anything makes them
  /// all be worked out, and every number is the same.
  @Test(arguments: [0, 1, 300, 16_000, 57_321, 128_000]) func theZerosBeforeAShortTurnMayBeCopied(_ length: Int) {
    func features(_ first: Float) -> [Float] {
      var audio = [Float](repeating: 0, count: WhisperFeatures.samples)
      for i in 0..<length { audio[audio.count - length + i] = Float(sin(Double(i * i % 7_919))) * 0.3 }
      if length < audio.count { audio[0] = first }
      var out = [Float](repeating: 0, count: WhisperFeatures.mels * WhisperFeatures.frames)
      audio.withUnsafeBufferPointer { audio in
        out.withUnsafeMutableBufferPointer { WhisperFeatures.compute(audio, into: $0) }
      }
      return out
    }
    #expect(features(0) == features(1e-30))
  }

  @Test(.enabled(if: Fixtures.available, "run scripts/fetch-fixtures.sh"))
  func parakeetsFeaturesMatchOnnxAsrs() throws {
    let audio = try Fixtures.samples("calendar")

    let features = try #require(audio.withUnsafeBufferPointer { NemoFeatures.compute($0) })

    #expect(NemoFeatures.frameCount(samples: audio.count) == (try Fixtures.expected().nemoFrames))
    try expectClose(Fixtures.floats("calendar.nemo"), features, tolerance: 1e-3)
  }

  @Test func parakeetsFeaturesNeedTwoFrames() {
    let audio = [Float](repeating: 0.1, count: 319)
    #expect(audio.withUnsafeBufferPointer { NemoFeatures.compute($0) } == nil)
  }

  @Test(.enabled(if: Fixtures.available, "run scripts/fetch-fixtures.sh"))
  func loudnessMatchesPipecatsWindowByWindow() throws {
    let audio = try Fixtures.samples("meeting")
    let expected = try Fixtures.expected().volume

    // The reference's windows end at 6400, 6912, …: each block is the 6400 samples before an end.
    let measured = expected.indices.map { i in
      audio.withUnsafeBufferPointer {
        Loudness.level(UnsafeBufferPointer(rebasing: $0[(i * 512)..<(i * 512 + Loudness.block)]))
      }
    }

    // libloudness reports the centre of a 0.1 LU histogram bin, so the reference is within half a bin, 0.0005 here.
    for (want, got) in zip(expected, measured) { #expect(abs(want - got) <= 0.0005 + 1e-6) }
    #expect(expected.contains { $0 > 0.6 })
    #expect(expected.contains { $0 < 0.6 })
  }

  @Test func digitalSilenceHasNoLoudness() {
    #expect(Loudness.level([Float](repeating: 0, count: Loudness.block)) == 0)
  }

  private func expectClose(_ expected: [Float], _ actual: [Float], tolerance: Double) {
    #expect(expected.count == actual.count)
    let worst = zip(expected, actual).map { abs(Double($0) - Double($1)) }.max() ?? 0
    #expect(worst <= tolerance, "The largest difference is \(worst), over \(tolerance).")
  }
}
