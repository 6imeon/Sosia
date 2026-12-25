import Foundation
import SpeechModels
import SpeechTestSupport
import Testing

@testable import Listener

/// Voices as tones: 220 Hz is the owner, 440 Hz somebody else, and 330 Hz somebody a little like the owner.
private final class TonePrinter: VoicePrinter {
  var fails = false
  private(set) var asked = 0

  static func voice(_ parts: [Float]) -> VoicePrint {
    // 256 numbers, and not all zero for silence.
    VoicePrint(parts + [Float](repeating: 0, count: VoicePrint.size - parts.count - 1) + [1e-6])!
  }
  static let owner = voice([1, 0, 0])

  struct Failure: Error {}

  func print(_ audio: UnsafeBufferPointer<Float>) throws -> VoicePrint {
    asked += 1
    if fails { throw Failure() }
    func strength(_ hz: Double) -> Float {
      var (re, im) = (0.0, 0.0)
      for (i, sample) in audio.enumerated() {
        let angle = 2 * Double.pi * hz * Double(i) / 16_000
        re += Double(sample) * cos(angle)
        im += Double(sample) * sin(angle)
      }
      return Float((re * re + im * im).squareRoot())
    }
    let near = strength(330)
    // Likeness 0.23: under the cut for a short stretch, by less than the margin.
    return Self.voice([strength(220) + 0.23 * near, strength(440), 0.973 * near])
  }
}

@Suite struct OwnerFilterTests {
  private let models = FakeModels()
  private let printer = TonePrinter()

  private func call(only voice: VoicePrint? = TonePrinter.owner) throws -> TestCall {
    models.printer = printer
    let call = try TestCall(models)
    call.listener.onlyVoice(voice)
    return call
  }

  private func quiet(_ seconds: Double) -> [Int16] { Fixtures.silence(seconds) }
  private func tone(_ hz: Double, _ seconds: Double) -> [Int16] {
    (0..<Int(seconds * 16_000)).map { Int16(16_000 * sin(2 * Double.pi * hz * Double($0) / 16_000)) }
  }
  private func owner(_ seconds: Double) -> [Int16] { tone(220, seconds) }
  private func other(_ seconds: Double) -> [Int16] { tone(440, seconds) }

  @Test func theOwnerAloneIsHeardJustAsBefore() throws {
    models.words = ["One.", "One."]
    let audio = Fixtures.join(quiet(1), owner(2), quiet(1))
    let plain = try call(only: nil).hear(audio)
    let mine = try call().hear(audio)
    #expect(mine.types == plain.types)
    #expect(mine.started == plain.started)
    #expect(mine.stopped == plain.stopped)
    #expect(mine.ended.map(\.at) == plain.ended.map(\.at))
  }

  @Test func somebodyElseAloneMakesNoTurn() throws {
    let call = try call().hear(Fixtures.join(quiet(1), other(4), quiet(4)))
    #expect(call.types.isEmpty)
    // Too long for a stop, and not like the owner: not even its words are asked for.
    #expect(models.transcribed.isEmpty)
  }

  @Test func somebodyElsesShortWordsAreOnlyReported() throws {
    models.words = ["Stop."]
    let call = try call().hear(Fixtures.join(quiet(1), other(0.7), quiet(4)))
    #expect(call.types == ["someone_else"])
    #expect(call.someoneElse.map(\.text) == ["Stop."])
    #expect(call.someoneElse.map(\.mayBeOwner) == [false])
  }

  @Test func aVoiceThatIsAlmostTheOwnersIsReportedSo() throws {
    models.words = ["Open my calendar."]
    let call = try call().hear(Fixtures.join(quiet(1), tone(330, 1), quiet(4)))
    #expect(call.types == ["someone_else"])
    #expect(call.someoneElse.map(\.mayBeOwner) == [true])
  }

  @Test func theTurnEndsWhenTheOwnerDoesThoughSomebodyElseGoesOn() throws {
    models.words = ["What is the time?"]
    let call = try call().hear(Fixtures.join(quiet(1), owner(2), quiet(0.4), other(5), quiet(1)))
    let ended = try call.onlyEnded()
    #expect(ended.text == "What is the time?")
    // In the pause after the owner, not five seconds later.
    #expect(ended.at < 3_500)
  }

  @Test func theOtherPartIsCutOutBeforeRecognising() throws {
    models.words = ["What is the time?"]
    // No pause between them: the turn's end comes a moment into the other's words.
    let call = try call().hear(Fixtures.join(quiet(1), owner(3), other(5), quiet(1)))
    #expect(call.ended.map(\.text) == ["What is the time?"])
    // Of the 4.5 s heard by then, about the owner's 3 s.
    #expect((Int(2.4 * 16_000)...Int(4 * 16_000)).contains(try #require(models.transcribed.last)))
  }

  @Test func theOwnerAfterSomebodyElseIsHeardFromTheirFirstWord() throws {
    models.words = ["What is the time?"]
    let call = try call().hear(Fixtures.join(quiet(1), other(4), owner(3), quiet(2)))
    #expect(call.ended.map(\.text) == ["What is the time?"])
    #expect((Int(2.2 * 16_000)...Int(3.8 * 16_000)).contains(try #require(models.transcribed.last)))
  }

  @Test func aShortAnswerOfTheOwnersCounts() throws {
    models.words = ["Yes."]
    let call = try call().hear(Fixtures.join(quiet(1), owner(0.45), quiet(2)))
    #expect(try call.onlyEnded().text == "Yes.")
  }

  @Test func onlyTheOwnerInterrupts() throws {
    models.words = ["Wait, stop there please."]
    let call = try call()
    call.listener.assistantSpeaking(true)
    try call.hear(Fixtures.join(quiet(1), other(3), quiet(2)))
    #expect(call.interrupted == 0)
    #expect(call.ended.isEmpty)
    try call.hear(Fixtures.join(owner(1.5), quiet(2)))
    #expect(call.interrupted == 1)
  }

  @Test func smartTurnHearsSilenceInPlaceOfTheOther() throws {
    models.finished = [0.1, 0.9]
    models.words = ["What is", "What is the time?"]
    let call = try call().hear(
      Fixtures.join(quiet(1), owner(2), quiet(0.5), other(1.8), quiet(0.5), owner(2), quiet(2)))
    #expect(call.ended.map(\.text) == ["What is the time?"])
  }

  @Test func somebodyTalkingOverTheOwnerDoesntEndTheirTurn() throws {
    models.words = ["What is the time?"]
    // Likeness 0.2 for two seconds: below the cut-off, but it was the owner a moment ago.
    let both = zip(tone(220, 2), tone(440, 2)).map { Int16(Double($0) * 0.2 + Double($1) * 0.97) }
    let call = try call().hear(Fixtures.join(quiet(1), owner(2), both, owner(1), quiet(2)))
    #expect(call.started.count == 1)
    #expect(call.stopped.count == 1)
    #expect(try call.onlyEnded().text == "What is the time?")
  }

  @Test(arguments: [0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.6, 0.8])
  func theOwnersQuickStopInterruptsAsItWouldWithoutTheFilter(length: Double) throws {
    // Somebody else's sound under the first 0.2 s hides whose it is until the word is nearly over.
    let start = zip(tone(220, 0.2), tone(440, 0.2)).map { Int16(Double($0) * 0.05 + Double($1) * 0.97) }
    let interrupted = try [nil, TonePrinter.owner].map { voice in
      models.words = ["Stop it."]
      let call = try call(only: voice)
      call.listener.assistantSpeaking(true)
      return try call.hear(Fixtures.join(quiet(1), start, owner(length), quiet(2))).interrupted
    }
    #expect(interrupted[0] == interrupted[1])
  }

  @Test func somebodyElsesStopOverSosiasVoiceIsReported() throws {
    models.words = ["Stop that."]
    let call = try call()
    call.listener.assistantSpeaking(true)
    try call.hear(Fixtures.join(quiet(1), other(0.7), quiet(2)))
    #expect(call.interrupted == 0)
    #expect(call.someoneElse.map(\.text) == ["Stop that."])
  }

  @Test func theOwnersPauseIsKeptWhenNoWordsCameOfIt() throws {
    // Parakeet can make nothing of a fragment: with Smart Turn saying unfinished, the sound waits for the rest.
    models.words = ["", "Reply to the message."]
    models.finished = [0.1, 0.9]
    let call = try call().hear(Fixtures.join(quiet(1), owner(1), quiet(1), owner(1), quiet(2)))
    #expect(call.ended.map(\.text) == ["Reply to the message."])
  }

  @Test func holdingTheKeyMidTurnKeepsOthersFromBeforeOut() throws {
    models.finished = [0.1]
    models.words = ["What is", "What is the time?"]
    let call = try call().hear(Fixtures.join(quiet(1), owner(1.5), other(2.5), quiet(0.3)))
    try call.listener.hold(true)
    try call.hear(owner(1))
    try call.listener.hold(false)
    #expect(call.ended.last?.text == "What is the time?")
    // The owner's 2.5 s and a little, without the other's 2.5 s.
    #expect(try #require(models.transcribed.last) < Int(4 * 16_000))
  }

  @Test func holdingTheKeyHearsAnyone() throws {
    models.words = ["What is the time?"]
    let call = try call().hear(quiet(1))
    try call.listener.hold(true)
    try call.hear(other(2))
    try call.listener.hold(false)
    #expect(try call.onlyEnded().text == "What is the time?")
    #expect(printer.asked == 0)
  }

  @Test func aModelThatFailsHearsEveryoneAndSaysSoOnce() throws {
    models.words = ["One.", "Two."]
    printer.fails = true
    let call = try call().hear(Fixtures.join(quiet(1), other(1.5), quiet(2), other(1.5), quiet(2)))
    #expect(call.types.count { $0 == "hears_everyone" } == 1)
    #expect(call.ended.map(\.text) == ["One.", "Two."])
  }

  @Test func turnedOffEveryoneCountsAgain() throws {
    models.words = ["Hello.", "Hello again."]
    let call = try call()
    try call.hear(Fixtures.join(quiet(1), other(1.5), quiet(2)))
    #expect(call.ended.isEmpty)
    call.listener.onlyVoice(nil)
    models.words = ["Hello again."]
    try call.hear(Fixtures.join(other(1.5), quiet(2)))
    #expect(call.ended.map(\.text) == ["Hello again."])
  }

  @Test func thePathKeepsAWordlessDipAndChangesInTheQuiet() {
    let loud = [Bool](repeating: false, count: 200)
    // A dip too short to be somebody else.
    var likeness = [Float](repeating: 0.6, count: 200)
    for i in 100..<104 { likeness[i] = 0 }
    #expect(OwnerFilter.path(likeness, quiet: loud).allSatisfy { $0 })
    // Somebody else from the middle on, after a short quiet.
    var quiet = loud
    for i in 95..<100 { quiet[i] = true }
    likeness = (0..<200).map { $0 < 100 ? 0.6 : 0 }
    let path = OwnerFilter.path(likeness, quiet: quiet)
    #expect(path[..<95].allSatisfy { $0 })
    #expect(path[100...].allSatisfy { !$0 })
  }
}
