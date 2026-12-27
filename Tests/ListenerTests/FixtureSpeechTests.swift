// Ported from Spark: backend/tests/Spark.Speech.Tests/FixtureSpeechTests.cs. The clips stay on this Mac (some hold
// names), so the assertions here compare with reference.json rather than quote the words.
import SpeechModels
import SpeechTestSupport
import Testing

@testable import Listener

/// Fixture speech through the listener with the real models: words, turn decisions and interruptions as a person would
/// meet them, in a quiet room. Skipped unless `SOSIA_TEST_MODELS` is set and the fixtures are there.
@Suite(.serialized, .enabled(if: RealModels.wanted, "set SOSIA_TEST_MODELS=1 and run scripts/fetch-fixtures.sh"))
struct FixtureSpeechTests {
  /// What a run heard, as plain values to carry out of the models' lock.
  struct Heard: Sendable {
    let types: [String]
    let stopped: [Int64]
    let ended: [Ended]
    let decisions: [Bool]
    let interrupted: Int
    let ignored: Int
    let record: [String]

    struct Ended: Sendable {
      let at: Int64
      let text: String
      let reason: TurnEndReason
    }
  }

  private func hear(_ audio: [Int16], assistantSpeaking: Bool = false) throws -> Heard {
    try RealModels.with { models in
      let call = try TestCall(models)
      call.listener.assistantSpeaking(assistantSpeaking)
      try call.hear(Fixtures.withRoomNoise(audio))
      return Heard(
        types: call.types, stopped: call.stopped,
        ended: call.ended.map { Heard.Ended(at: $0.at, text: $0.text, reason: $0.reason) },
        decisions: call.decisions, interrupted: call.interrupted, ignored: call.ignored,
        record: call.events.map { event in
          switch event {
          case .words(let at, _, let ms): "\(at) ms: words in \(Int(ms)) ms"
          case .turnDecision(let at, _, let probability, let ms):
            "\(at) ms: Smart Turn in \(Int(ms)) ms: \(probability)"
          default: event.description
          }
        })
    }
  }

  private func clip(_ name: String) throws -> [Int16] { try Fixtures.pcm(name) }

  @Test func aQuestionEndsItsTurnAtThePause() throws {
    let heard = try hear(Fixtures.join(Fixtures.silence(1), clip("calendar"), Fixtures.silence(1)))
    heard.record.forEach { print($0) }

    try #require(heard.ended.count == 1 && heard.stopped.count == 1)
    #expect(heard.ended[0].text == (try Fixtures.expected().parakeet["calendar"]))
    #expect((0...300 + 32).contains(heard.ended[0].at - heard.stopped[0]))
  }

  // Both use a fragment that can't be taken for a sentence. "Can you draft a reply to" can: Parakeet drops the "to" as
  // soon as the sound around it differs a little (plan 83).
  @Test func aPauseMidSentenceDoesntEndTheTurn() throws {
    let heard = try hear(
      Fixtures.join(
        Fixtures.silence(1), clip("budget"), Fixtures.silence(1), clip("reply-end"), Fixtures.silence(1)))
    heard.record.forEach { print($0) }

    #expect(heard.decisions.first == false)
    try #require(heard.ended.count == 1)
    #expect(heard.ended[0].text.hasPrefix("I need the budget numbers for "))
    #expect(heard.ended[0].text.contains(" about the annual report"))
  }

  @Test func trailingOffMidSentenceHoldsTheTurnFor3s() throws {
    let heard = try hear(Fixtures.join(Fixtures.silence(1), clip("budget"), Fixtures.silence(4)))
    heard.record.forEach { print($0) }

    // Smart Turn hears the unfinished prosody. Parakeet may make nothing of a fragment on its own, and then there's no
    // turn at all; any turn there is waits for the full 3 s of silence.
    #expect(heard.decisions == [false])
    try #require(heard.stopped.count == 1)
    for ended in heard.ended {
      #expect(ended.reason == .silence)
      #expect(ended.at - heard.stopped[0] >= 3000)
    }
  }

  @Test func aWholeUtteranceWithNamesComesBackAsParakeetWritesIt() throws {
    let heard = try hear(Fixtures.join(Fixtures.silence(1), clip("meeting"), Fixtures.silence(1)))
    heard.record.forEach { print($0) }

    try #require(heard.ended.count == 1)
    #expect(heard.ended[0].text == (try Fixtures.expected().parakeet["meeting"]))
  }

  @Test func waitStopThereOverTheAssistantsVoiceInterrupts() throws {
    let heard = try hear(
      Fixtures.join(Fixtures.silence(1), clip("stop"), Fixtures.silence(1)), assistantSpeaking: true)
    heard.record.forEach { print($0) }

    #expect(heard.interrupted == 1)
    try #require(heard.ended.count == 1)
    #expect(heard.ended[0].text == (try Fixtures.expected().parakeet["stop"]))
  }

  @Test func okayOverTheAssistantsVoiceIsIgnored() throws {
    let heard = try hear(
      Fixtures.join(Fixtures.silence(1), clip("okay"), Fixtures.silence(4)), assistantSpeaking: true)
    heard.record.forEach { print($0) }

    #expect(heard.ignored == 1)
    #expect(heard.ended.isEmpty)
  }
}

/// The loop actor with fake models: inputs in, the same events out on its stream, in order.
@Suite struct ListeningLoopTests {
  @Test func theLoopStreamsTheListenersEventsAndEndsWithItsInput() async throws {
    let models = FakeModels()
    models.words = ["Wait, stop there please."]
    let loop = try ListeningLoop(models: models)
    let audio = Fixtures.join(Fixtures.silence(1), Fixtures.tone(0.6), Fixtures.silence(1)).map { Float($0) / 32768 }
    let (inputs, feed) = AsyncStream.makeStream(of: ListenerInput.self)

    // The speaking change goes in the same stream as the audio, so it lands at an exact point.
    feed.yield(.getReady)
    feed.yield(.assistantSpeaking(true))
    for start in stride(from: 0, to: audio.count, by: 320) {
      feed.yield(.audio(Array(audio[start..<min(start + 320, audio.count)])))
    }
    feed.finish()
    await loop.run(inputs)

    var types: [String] = []
    for await event in loop.events {
      switch event {
      case .turnEnded(_, let text, let reason):
        #expect(text == "Wait, stop there please.")
        #expect(reason == .smartTurn)
        types.append("turn_ended")
      case .speechStarted: types.append("speech_started")
      case .speechStopped: types.append("speech_stopped")
      case .interrupted: types.append("interrupted")
      case .words: types.append("words")
      case .turnDecision: types.append("turn_decision")
      case .speechIgnored: types.append("speech_ignored")
      case .someoneElse, .hearsEveryone: Issue.record("only my voice is off")
      }
    }
    #expect(types == ["speech_started", "speech_stopped", "interrupted", "words", "turn_decision", "turn_ended"])
    #expect(await loop.heard == Int64(audio.count / 512 * 512))
  }

  @Test func aFailingModelIsCountedAndListeningGoesOn() async throws {
    let models = FakeModels()
    models.failTranscribing = 1
    models.words = ["Two words."]
    let loop = try ListeningLoop(models: models)
    let audio = Fixtures.join(
      Fixtures.silence(1), Fixtures.tone(1), Fixtures.silence(1), Fixtures.tone(1), Fixtures.silence(1))
    let (inputs, feed) = AsyncStream.makeStream(of: ListenerInput.self)
    feed.yield(.pcm(audio))
    feed.finish()

    await loop.run(inputs)

    #expect(await loop.failureCount == 1)
    #expect(await loop.heard == Int64(audio.count / 512 * 512))
  }
}
