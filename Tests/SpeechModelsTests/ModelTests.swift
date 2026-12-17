// Ported from Spark: backend/tests/Spark.Speech.Tests/ModelTests.cs.
import Foundation
import SpeechTestSupport
import Testing

@testable import SpeechModels

// One model call at a time: the shared set isn't for concurrent use.
@Suite(.serialized, .enabled(if: RealModels.wanted, "set SOSIA_TEST_MODELS=1 and run scripts/fetch-fixtures.sh"))
struct ModelTests {
  @Test func theFilesAreThePinnedOnes() throws {
    try ModelStore.standard().verify(hashes: true)
  }

  @Test func sileroGivesPipecatsConfidenceWindowByWindow() throws {
    let audio = try Fixtures.samples("calendar")
    let expected = try Fixtures.expected().silero

    let confidences = try RealModels.with { models in
      let detector = try models.newVoiceDetector()
      return try audio.withUnsafeBufferPointer { audio in
        try expected.indices.map { i in
          try detector.confidence(UnsafeBufferPointer(rebasing: audio[(i * 512)..<(i * 512 + 512)]))
        }
      }
    }

    for (want, got) in zip(expected, confidences) { #expect(abs(want - got) <= 1e-3) }
  }

  @Test(arguments: Fixtures.clips)
  func smartTurnGivesPipecatsProbabilityAndDecision(clip: String) throws {
    let want = try #require(try Fixtures.expected().smartTurn[clip])
    let audio = try Fixtures.samples(clip)

    let finished = try RealModels.with { models in try audio.withUnsafeBufferPointer { try models.turnFinished($0) } }

    // Pipecat ran ONNX Runtime 1.24.4 and this runs 1.32.0; their int8 kernels differ in the third decimal place.
    #expect(abs(want - finished) <= 5e-3)
    #expect((want > 0.5) == (finished > 0.5))
  }

  /// The cut fragments aren't compared: their last word is on a knife edge, and onnx-asr itself hears "a reply to" on
  /// macOS and "a reply?" on Linux from the same features. Whole utterances come out the same everywhere.
  @Test(arguments: ["calendar", "meeting", "budget", "okay", "stop"])
  func parakeetGivesOnnxAsrsWords(clip: String) throws {
    let want = try #require(try Fixtures.expected().parakeet[clip])
    let audio = try Fixtures.samples(clip)

    let words = try RealModels.with { models in try audio.withUnsafeBufferPointer { try models.transcribe($0) } }

    #expect(words == want)
  }

  @Test func parakeetHearsNothingInSilenceOrUnder100ms() throws {
    let calendar = try Fixtures.samples("calendar")
    let silence = [Float](repeating: 0, count: 16_000)

    let heard = try RealModels.with { models in
      (
        try silence.withUnsafeBufferPointer { try models.transcribe($0) },
        try calendar.withUnsafeBufferPointer {
          try models.transcribe(UnsafeBufferPointer(rebasing: $0[16_000..<17_500]))
        }
      )
    }

    #expect(heard.0 == "")
    #expect(heard.1 == "")
  }

  @Test func timesAreRecorded() throws {
    let meeting = try Fixtures.samples("meeting")
    let calendar = try Fixtures.samples("calendar")
    let lines = try RealModels.with { models in
      var lines: [String] = []
      for (clip, audio) in [("calendar", calendar), ("meeting", meeting)] {
        let times = try Self.time(5) { _ = try audio.withUnsafeBufferPointer { try models.transcribe($0) } }
        lines.append("Parakeet, \(clip) (\(Double(audio.count) / 16_000) s): p50 \(Int(Fixtures.median(times))) ms")
      }
      let smartTurn = try Self.time(11) { _ = try meeting.withUnsafeBufferPointer { try models.turnFinished($0) } }
      lines.append("Smart Turn, 8 s window: p50 \(Fixtures.median(smartTurn)) ms")
      let detector = try models.newVoiceDetector()
      let silero = try Self.time(101) {
        _ = try meeting.withUnsafeBufferPointer { try detector.confidence(UnsafeBufferPointer(rebasing: $0[..<512])) }
      }
      lines.append("Silero, one window: p50 \(Fixtures.median(silero)) ms")
      return lines
    }
    lines.forEach { print($0) }
  }

  private static func time(_ runs: Int, _ run: () throws -> Void) throws -> [Double] {
    try (0..<runs).map { _ in
      let started = ContinuousClock.now
      try run()
      return (ContinuousClock.now - started).milliseconds
    }
  }
}

@Suite struct TextSpacingTests {
  @Test func parakeetsSpacingMatchesOnnxAsr() {
    #expect(
      Parakeet.spacing(" What is on my calendar tomorrow morning ?") == "What is on my calendar tomorrow morning?")
    #expect(Parakeet.spacing(" Okay .") == "Okay.")
    #expect(Parakeet.spacing(" Wait , stop") == "Wait, stop")
    #expect(Parakeet.spacing("") == "")
  }
}
