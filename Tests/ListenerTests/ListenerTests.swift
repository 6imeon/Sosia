// Ported from Spark: backend/tests/Spark.Speech.Tests/ListenerTests.cs. Same audio, scripts and assertions; the
// vocabulary name is a neutral stand-in.
import SpeechTestSupport
import Testing

@testable import Listener

/// The listener's rules with fake models: a tone is speech, and Smart Turn and Parakeet answer from scripts. Times are in
/// the audio heard, so they're exact to the 32 ms window.
@Suite struct ListenerTests {
  private let windowMs: Int64 = 32
  private let rate = Fixtures.rate
  private let models = FakeModels()

  private func call() throws -> TestCall { try TestCall(models, ["Ashford Lane"]) }

  private func silence(_ seconds: Double) -> [Int16] { Fixtures.silence(seconds) }
  private func tone(_ seconds: Double, amplitude: Double = 0.5) -> [Int16] {
    Fixtures.tone(seconds, amplitude: amplitude)
  }

  @Test func aTurnSmartTurnCallsFinishedEndsAtThePause() throws {
    models.words = ["What is on my calendar tomorrow morning?"]

    let call = try call().hear(Fixtures.join(silence(1), tone(1.5), silence(1)))

    #expect(call.types == ["speech_started", "speech_stopped", "words", "turn_decision", "turn_ended"])
    let ended = try call.onlyEnded()
    #expect(ended.text == "What is on my calendar tomorrow morning?")
    #expect(ended.reason == .smartTurn)
    #expect(ended.at == (try call.onlyStopped()))
    #expect(call.decisions == [true])
  }

  @Test func speechStartsAfter0_2sAndStopsAfter0_2sOfSilence() throws {
    let call = try call().hear(Fixtures.join(silence(1), tone(1.5), silence(1)))

    // The tone starts a quarter of the way into window 31. The smoothed loudness passes 0.6 in window 35, and six
    // windows of speech later (0.2 s) Listening begins: the end of window 40. The tone's last samples are in window 78,
    // and six windows of silence later (0.2 s) it stops: the end of window 84.
    #expect(call.started == [41 * windowMs])
    #expect(call.stopped == [85 * windowMs])
  }

  @Test func unfinishedWordsWaitAndTheNextSpeechJoinsTheTurn() throws {
    models.finished = [0.1, 0.9]
    models.words = ["Can you draft a reply to", "Can you draft a reply to ashford lane about the annual report?"]

    let call = try call().hear(Fixtures.join(silence(1), tone(1), silence(1), tone(1.5), silence(1)))

    #expect(call.decisions == [false, true])
    #expect(
      call.words == ["Can you draft a reply to", "Can you draft a reply to Ashford Lane about the annual report?"])
    #expect(try call.onlyEnded().text == "Can you draft a reply to Ashford Lane about the annual report?")
  }

  @Test func parakeetHearsTheWholeTurnAtEachPause() throws {
    models.finished = [0.1]

    try call().hear(Fixtures.join(silence(1), tone(1), silence(1), tone(1.5), silence(1)))

    // The second pass has the first stretch, the pause and the second stretch: what a fragment needs to be heard right.
    let grew = models.transcribed[1] - models.transcribed[0]
    #expect((Int(2.4 * Double(rate))...Int(2.6 * Double(rate))).contains(grew))
  }

  @Test func aTurnPast10sKeepsItsWordsAtTheNextPauseAndGoesOnFromThere() throws {
    models.finished = [0.1, 0.1]
    models.words = ["one", "one two", "three"]

    let call = try call().hear(
      Fixtures.join(silence(1), tone(6), silence(1), tone(6), silence(1), tone(2), silence(1)))

    #expect((2 * rate...3 * rate).contains(models.transcribed[2]))
    // Smart Turn hears at most the turn's last 8 s.
    #expect(models.judged[1] == 8 * rate)
    #expect(call.words == ["one", "one two", "one two three"])
    #expect(try call.onlyEnded().text == "one two three")
  }

  @Test func unfinishedButAFinishedSentenceEnds0_3sAfterThePause() throws {
    models.finished = [0.1]
    models.words = ["What is on my calendar tomorrow?"]

    let call = try call().hear(Fixtures.join(silence(1), tone(1.5), silence(1)))

    let ended = try call.onlyEnded()
    #expect(ended.reason == .finishedSentence)
    #expect((300...300 + windowMs).contains(ended.at - (try call.onlyStopped())))
  }

  @Test func unfinishedWordsEndTheTurnAfter3sOfSilenceAndNotBefore() throws {
    models.finished = [0.1]
    models.words = ["I need the budget numbers for the"]

    let call = try call().hear(Fixtures.join(silence(1), tone(1.5), silence(3)))
    #expect(call.ended.isEmpty)
    try call.hear(silence(1))

    let ended = try call.onlyEnded()
    #expect(ended.reason == .silence)
    #expect((3000...3000 + windowMs).contains(ended.at - (try call.onlyStopped())))
  }

  @Test func wordsAreSent0_15sBeforeTheStopFrom1sBeforeListeningBegan() throws {
    models.words = ["words"]

    let call = try call().hear(Fixtures.join(silence(2), tone(1.5), silence(1)))

    // Once, two windows into the pause (0.05 s, rounded up to windows), so four windows before the stop.
    #expect(models.transcribed.count == 1)
    let (started, stopped) = (call.started[0], try call.onlyStopped())
    #expect(Int64(models.transcribed[0]) == (stopped - 4 * windowMs - (started - 1000)) * Int64(rate) / 1000)
  }

  @Test func earlyWordsAreDroppedWhenSpeechResumesWithinThePause() throws {
    models.words = ["early words", "all the words"]

    let call = try call().hear(Fixtures.join(silence(1), tone(1), silence(0.12), tone(1), silence(1)))

    #expect(models.transcribed.count == 2)
    #expect(call.stopped.count == 1)
    #expect(try call.onlyEnded().text == "all the words")
  }

  @Test func smartTurnHearsTheTurnFrom0_7sBeforeSpeechStarted() throws {
    models.finished = [0.1]
    models.words = ["Can you draft a reply to", "Ashford Lane?"]

    let call = try call().hear(Fixtures.join(silence(2), tone(1), silence(1), tone(1), silence(1)))

    let started = call.started[0]
    let expected = call.stopped.map { Int(($0 - started + 700) * Int64(rate) / 1000) }
    #expect(models.judged == expected)
  }

  /// The name alone over its voice, as a stop does (plan 111); without a name to wait for it is dropped, as in Spark.
  @Test(arguments: [true, false]) func aNameAloneCutsInWhenItIsWaitedFor(_ waits: Bool) throws {
    models.words = ["Echo", "Echo", "Echo"]
    let call = try call()
    if waits { call.listener.waitForName { $0.contains("Echo") } }
    call.listener.assistantSpeaking(true)

    try call.hear(Fixtures.join(silence(1), tone(0.6), silence(1)))

    #expect(call.interrupted == (waits ? 1 : 0))
    #expect(call.ended.map(\.text) == (waits ? ["Echo"] : []))
  }

  /// "Echo", written as something else, then the question: heard again as one.
  @Test func aNameThatWasDroppedIsHeardWithTheQuestionAfterIt() throws {
    models.words = ["Eh", "Eh", "how long did it take", "how long did it take", "Echo, how long did it take"]
    let call = try call()
    call.listener.waitForName { $0.contains("Echo") }
    call.listener.assistantSpeaking(true)

    try call.hear(Fixtures.join(silence(1), tone(0.6), silence(0.8), tone(1.5), silence(1)))

    #expect(call.ignored == 1)
    #expect(try call.onlyEnded().text == "Echo, how long did it take")
    // From before the first sound: both of them and the pause.
    #expect((models.transcribed.last ?? 0) > Int(2.8 * Double(rate)))
  }

  @Test func twoWordsAfter0_4sOverTheAssistantsVoiceInterruptAndStartATurn() throws {
    models.words = ["Wait, stop there please."]
    let call = try call()
    call.listener.assistantSpeaking(true)

    // Listening begins about 0.31 s into the tone, so 0.6 s of it is still speech 0.2 s later.
    try call.hear(Fixtures.join(silence(1), tone(0.6), silence(1)))

    #expect(
      call.types == ["speech_started", "speech_stopped", "interrupted", "words", "turn_decision", "turn_ended"])
    #expect(call.listener.interruptions == 1)
  }

  @Test func aOneWordBackchannelOverTheAssistantsVoiceIsIgnored() throws {
    models.words = ["Okay."]
    let call = try call()
    call.listener.assistantSpeaking(true)

    try call.hear(Fixtures.join(silence(1), tone(1), silence(4)))

    #expect(call.types == ["speech_started", "speech_stopped", "speech_ignored"])
    #expect(models.judged.isEmpty)
  }

  /// "Stop" had to be said again and again over a story (plan 100).
  @Test(arguments: [0.3, 0.6]) func stopAloneOverTheAssistantsVoiceInterrupts(seconds: Double) throws {
    models.words = ["Stop."]
    let call = try call()
    call.listener.assistantSpeaking(true)
    try call.hear(Fixtures.join(silence(1), tone(seconds), silence(1)))
    #expect(call.interrupted == 1)
    #expect(try call.onlyEnded().text == "Stop.")
  }

  @Test func aStopLostInTheAssistantsOwnWordsIsHeardAgain() throws {
    models.words = ["upon a time stop green", "Stop."]
    let call = try call()
    call.listener.assistantSpeaking(true)
    try call.hear(Fixtures.join(silence(1), tone(0.6), silence(1)))
    #expect(try call.onlyEnded().text == "Stop.")
  }

  @Test func aSoundTooShortForSpeechCountsOnlyAsAStop() throws {
    for (said, turns) in [("Stop!", 1), ("wait", 0), ("Okay.", 0)] {
      models.words = [said]
      let call = try call()
      call.listener.assistantSpeaking(true)
      // It takes about 0.12 s of the tone for the level to count, so this is some four windows of speech.
      try call.hear(Fixtures.join(silence(1), tone(0.22), silence(1)))
      #expect(call.ended.count == turns, "\(said)")
      #expect(call.interrupted == turns, "\(said)")
    }
  }

  @Test func twoWordsOverTheAssistantsVoiceInUnder0_4sAreIgnored() throws {
    models.words = ["Yes please"]
    let call = try call()
    call.listener.assistantSpeaking(true)

    // Listening begins about 0.3 s into the tone, so 0.45 s of tone stops before it has lasted 0.2 s more.
    try call.hear(Fixtures.join(silence(1), tone(0.45), silence(4)))

    #expect(call.types == ["speech_started", "speech_stopped", "speech_ignored"])
  }

  @Test func theGateHoldsForSpeechThatBeganOverTheAssistantsVoiceAfterTheVoiceStops() throws {
    models.words = ["Okay."]
    let call = try call()
    call.listener.assistantSpeaking(true)

    try call.hear(Fixtures.join(silence(1), tone(0.5)))
    call.listener.assistantSpeaking(false)
    try call.hear(Fixtures.join(tone(0.5), silence(4)))

    #expect(call.ignored > 0)
    #expect(call.ended.isEmpty)
  }

  @Test(arguments: [(false, true), (true, false)])
  func theAssistantsVoiceRaisesTheConfidenceSpeechNeedsFrom0_7To0_85(assistantSpeaking: Bool, heard: Bool) throws {
    models.speechConfidence = 0.8
    let call = try call()
    call.listener.assistantSpeaking(assistantSpeaking)

    try call.hear(Fixtures.join(silence(1), tone(1), silence(1)))

    #expect(!call.started.isEmpty == heard)
  }

  @Test func aSoundUnderTheLoudnessGateIsntSpeechHoweverConfident() throws {
    // About −70 dBFS: confidently speech to the fake detector, and well under 0.6 (about −50 LUFS).
    let call = try call().hear(Fixtures.join(silence(1), tone(2, amplitude: 0.0005), silence(1)))

    #expect(call.events.isEmpty)
  }

  @Test func mutingDropsTheTurnAndHearsNothingUntilUnmuted() throws {
    models.finished = [0.1]
    models.words = ["I need the budget numbers for the"]
    let call = try call().hear(Fixtures.join(silence(1), tone(1.5), silence(0.5)))

    call.listener.mute(true)
    try call.hear(Fixtures.join(tone(1.5), silence(4)))
    call.listener.mute(false)
    try call.hear(silence(4))

    #expect(call.ended.isEmpty)
    #expect(call.started.count == 1)
  }

  // MARK: Hold-to-talk (plan 69; not in Spark)

  @Test func heldSpeechIsOneTurnHoweverSoftAndWhateverThePauses() throws {
    models.words = ["whispered words, then more"]
    let call = try call().hear(silence(1))
    try call.listener.hold(true)
    // Under the loudness gate, with a pause longer than the 3 s that ends any other turn.
    try call.hear(Fixtures.join(tone(0.5, amplitude: 0.002), silence(4), tone(0.5, amplitude: 0.002)))
    #expect(call.types == ["speech_started"])
    try call.listener.hold(false)
    #expect(call.types == ["speech_started", "words", "turn_ended"])
    let ended = try call.onlyEnded()
    #expect(ended.text == "whispered words, then more")
    #expect(ended.reason == .released)
    #expect(models.judged.isEmpty)
    // It has all of it, and the 0.3 s before the key went down.
    #expect(abs(models.transcribed[0] - rate * 53 / 10) <= 512)
    // Afterwards it listens as before.
    models.words = ["What time is it?"]
    try call.hear(Fixtures.join(silence(1), tone(1.5), silence(1)))
    #expect(call.ended.map(\.text) == ["whispered words, then more", "What time is it?"])
  }

  @Test func aHoldWithNoWordsIsNoTurn() throws {
    models.words = ["."]
    let call = try call().hear(silence(1))
    try call.listener.hold(true)
    try call.hear(silence(1))
    try call.listener.hold(false)
    // A tap of the key: too short to ask Parakeet about.
    try call.listener.hold(true)
    try call.listener.hold(false)
    #expect(call.ended.isEmpty)
    #expect(call.ignored == 2)
    #expect(models.transcribed.count == 1)
  }

  @Test func mutingEndsAHoldAndNothingOfItIsHeard() throws {
    models.words = ["secret"]
    let call = try call().hear(silence(1))
    try call.listener.hold(true)
    try call.hear(tone(1))
    call.listener.mute(true)
    try call.listener.hold(false)
    // Muted, it doesn't begin either.
    try call.listener.hold(true)
    try call.hear(tone(1))
    try call.listener.hold(false)
    #expect(call.ended.isEmpty)
    #expect(models.transcribed.isEmpty)
  }

  @Test func holdingTheKeyCutsIntoTheAssistantsVoice() throws {
    models.words = ["stop"]
    let call = try call().hear(silence(1))
    call.listener.assistantSpeaking(true)
    try call.listener.hold(true)
    #expect(call.interrupted == 1)
    try call.hear(tone(1))
    try call.listener.hold(false)
    #expect(try call.onlyEnded().text == "stop")
  }

  @Test func speechWithNoWordsIsNoTurn() throws {
    let call = try call().hear(Fixtures.join(silence(1), tone(1), silence(4)))

    #expect(call.words.isEmpty)
    #expect(call.ended.isEmpty)
    #expect(call.listener.turns == 0)
  }

  @Test func longSpeechIsTranscribedIn30sPieces() throws {
    models.words = ["first", "second"]

    let call = try call().hear(Fixtures.join(silence(1), tone(32), silence(1)))

    #expect((30 * rate...30 * rate + 512).contains(models.transcribed[0]))
    #expect(try call.onlyEnded().text == "first second")
  }

  @Test(arguments: [7, 512, 4096])
  func framesOfAnySizeGiveTheSameDecisions(frame: Int) throws {
    func run(_ frame: Int) throws -> [String] {
      let models = FakeModels()
      models.finished = [0.1]
      models.words = ["Can you draft a reply to", "Ashford Lane?"]
      let call = try TestCall(models).hear(
        Fixtures.join(silence(1), tone(1), silence(1), tone(1), silence(1)), frame: frame)
      return call.events.map { event in
        switch event {
        case .words(let at, let text, _): "\(at) words \(text)"
        case .turnDecision(let at, let finished, _, _): "\(at) decision \(finished)"
        default: event.description
        }
      }
    }

    #expect(try run(frame) == run(rate / 50))
  }

  @Test func secondsHeardAndTurnsAreCounted() throws {
    models.words = ["One.", "Two."]

    let call = try call().hear(Fixtures.join(silence(1), tone(1), silence(1), tone(1), silence(1)))

    #expect(call.listener.turns == 2)
    #expect(call.listener.heard == Int64(5 * rate / 512 * 512))
  }

  @Test func floatFramesGiveTheSameDecisionsAsPcm() throws {
    let audio = Fixtures.join(silence(1), tone(1.5), silence(1))
    let floats = audio.map { Float($0) / 32768 }
    models.words = ["One.", "One."]

    let pcm = try call().hear(audio)
    let float = try call()
    try floats.withUnsafeBufferPointer { try float.listener.hear($0) }

    #expect(pcm.types == float.types)
    #expect(pcm.ended.map(\.at) == float.ended.map(\.at))
  }

  @Test func aModelThatFailsAtThePauseDropsTheTurnAndListeningGoesOn() throws {
    models.failJudging = 1
    models.words = ["First try.", "Second try."]
    let call = try call()
    let first = Fixtures.join(silence(1), tone(1.5), silence(1))

    #expect(throws: FakeModels.Failure.self) { try call.hear(first, frame: first.count) }
    // The whole frame was heard, the turn was dropped, and nothing is left waiting.
    #expect(call.listener.heard == Int64(first.count / 512 * 512))
    #expect(call.types == ["speech_started", "speech_stopped", "words", "speech_ignored"])
    #expect(call.ended.isEmpty)

    try call.hear(Fixtures.join(tone(1.5), silence(1)))

    #expect(try call.onlyEnded().text == "Second try.")
  }

  @Test func eventDescriptionsLeaveTheWordsOut() {
    let words = ListenEvent.words(atMs: 10, text: "secret words", ms: 5)
    let ended = ListenEvent.turnEnded(atMs: 20, text: "secret words", reason: .smartTurn)

    #expect(!words.description.contains("secret"))
    #expect(!ended.description.contains("secret"))
  }
}
