// Ported from Spark: backend/tests/Spark.App.Tests/Voice/SpeechTrimTests.cs.
import Testing

@testable import Speaker

@Suite struct SpeechTrimTests {
  private static let rate = 24_000  // Phonon's, and every Sosia voice's
  private static let loud: Int16 = 10_000

  private func bytes(_ ms: Int, rate: Int = rate) -> Int { rate / 1000 * ms * 2 }

  // A square wave at each amplitude for each length, so a part's RMS is exactly its amplitude; 0 is silence.
  private func pcm(_ parts: (ms: Int, amplitude: Int16)...) -> [UInt8] { pcm(at: Self.rate, parts) }

  private func pcm(at rate: Int, _ parts: [(ms: Int, amplitude: Int16)]) -> [UInt8] {
    var audio: [UInt8] = []
    for (ms, amplitude) in parts {
      for i in 0..<(rate / 1000 * ms) {
        let sample = i % 2 == 0 ? amplitude : -amplitude
        let bits = UInt16(bitPattern: sample)
        audio.append(UInt8(truncatingIfNeeded: bits))
        audio.append(UInt8(truncatingIfNeeded: bits >> 8))
      }
    }
    return audio
  }

  // What plays: each push's output in turn, then the end's.
  private func run(_ audio: [UInt8], firstOfTurn: Bool, piece: Int = .max, rate: Int = rate) throws -> (
    pushed: [[UInt8]], ended: [UInt8]
  ) {
    var trim = try SpeechTrim(sampleRate: rate, firstOfTurn: firstOfTurn)
    var pushed: [[UInt8]] = []
    var at = 0
    while at < audio.count {
      let end = at + min(piece, audio.count - at)
      pushed.append(try trim.push(audio[at..<end]))
      at = end
    }
    return (pushed, try trim.end())
  }

  private func played(_ audio: [UInt8], firstOfTurn: Bool, piece: Int = .max, rate: Int = rate) throws -> [UInt8] {
    let (pushed, ended) = try run(audio, firstOfTurn: firstOfTurn, piece: piece, rate: rate)
    return pushed.flatMap { $0 } + ended
  }

  @Test func aTurnsFirstRequestKeeps50msBeforeItsFirstSoundAnd150msAfterItsLast() throws {
    // Sound from 205 to 505 ms: the 10 ms frames 200-210 and 500-510 each hold half of it.
    let audio = pcm((205, 0), (300, Self.loud), (400, 0))

    #expect(try played(audio, firstOfTurn: true) == Array(audio[bytes(150)..<bytes(660)]))
  }

  @Test func aLaterRequestKeepsItsLeadInAndLosesItsTail() throws {
    let audio = pcm((205, 0), (300, Self.loud), (400, 0))

    #expect(try played(audio, firstOfTurn: false) == Array(audio[..<bytes(660)]))
  }

  @Test func aLeadInUnder50msIsKeptWhole() throws {
    let audio = pcm((30, 0), (100, Self.loud), (200, 0))

    #expect(try played(audio, firstOfTurn: true) == Array(audio[..<bytes(280)]))
  }

  @Test(arguments: [
    (104, true),  // -49.97 dBFS
    (103, false),  // -50.05 dBFS
  ])
  func soundStartsAtMinus50dBFS(amplitude: Int16, sound: Bool) throws {
    let audio = pcm((200, 0), (100, amplitude), (300, 0))

    let played = try played(audio, firstOfTurn: true)

    // Not sound: nothing to trim against, so it plays as it was.
    #expect(played == (sound ? Array(audio[bytes(150)..<bytes(450)]) : audio))
  }

  @Test func loudnessIsMeasuredOver10msFrames() throws {
    // 5 ms at -47 dBFS inside one 10 ms frame averages under -50 over the frame: no sound, so as it was.
    let audio = pcm((202, 0), (5, 146), (300, 0))

    #expect(try played(audio, firstOfTurn: true) == audio)
  }

  @Test func soundWithinTheFirstSecondIsStillTrimmed() throws {
    let audio = pcm((990, 0), (100, Self.loud), (300, 0))

    #expect(try played(audio, firstOfTurn: true) == Array(audio[bytes(940)..<bytes(1_240)]))
  }

  @Test func afterASecondWithNoSoundTheRequestPlaysAsItWasAsItStreams() throws {
    let audio = pcm((1_000, 0), (100, Self.loud), (300, 0))

    let (pushed, ended) = try run(audio, firstOfTurn: true, piece: bytes(10))

    #expect(pushed[98].isEmpty)
    #expect(pushed[99].count == bytes(1_000))  // the 100th frame gives up and lets go of the second held
    #expect(pushed.flatMap { $0 } + ended == audio)
  }

  @Test func aShortRequestWithNoSoundPlaysAsItWas() throws {
    let audio = pcm((300, 30))

    #expect(try played(audio, firstOfTurn: false) == audio)
  }

  @Test func aPauseBetweenSoundsIsHeldThenPlayedWhenSoundFollows() throws {
    let audio = pcm((100, Self.loud), (400, 0), (100, Self.loud), (300, 0))

    let (pushed, ended) = try run(audio, firstOfTurn: false, piece: bytes(10))

    #expect(pushed.prefix(50).reduce(0) { $0 + $1.count } == bytes(100))  // through the pause: only the first sound
    #expect(pushed.prefix(51).reduce(0) { $0 + $1.count } == bytes(510))  // the next sound lets the pause go
    #expect(pushed.flatMap { $0 } + ended == Array(audio[..<bytes(750)]))
  }

  @Test func theFirstSoundPlaysAsSoonAsItsFrameIsComplete() throws {
    let audio = pcm((200, 0), (300, Self.loud), (200, 0))

    let (pushed, _) = try run(audio, firstOfTurn: true, piece: bytes(10))

    #expect(pushed.prefix(20).allSatisfy { $0.isEmpty })
    #expect(pushed[20] == Array(audio[bytes(150)..<bytes(210)]))
  }

  @Test(arguments: [true, false])
  func oddPushesPlayTheSameAndOnlyWholeSamples(firstOfTurn: Bool) throws {
    let audio = pcm((205, 0), (300, Self.loud), (150, 0), (200, Self.loud), (400, 0))

    let (pushed, ended) = try run(audio, firstOfTurn: firstOfTurn, piece: 7)
    let whole = try played(audio, firstOfTurn: firstOfTurn)

    #expect(pushed.allSatisfy { $0.count % 2 == 0 })
    #expect(pushed.flatMap { $0 } + ended == whole)
  }

  @Test func aStrayLastByteIsNeverPlayed() throws {
    let audio = pcm((100, Self.loud), (50, 0)) + [0x12]
    let quiet = pcm((300, 0)) + [0x12]

    #expect(try played(audio, firstOfTurn: false) == Array(audio[..<bytes(150)]))
    #expect(try played(quiet, firstOfTurn: false) == Array(quiet[..<bytes(300)]))
  }

  @Test func framesFollowTheSampleRate() throws {
    let audio = pcm(at: 16_000, [(205, 0), (100, Self.loud), (300, 0)])

    #expect(
      try played(audio, firstOfTurn: true, rate: 16_000)
        == Array(audio[bytes(150, rate: 16_000)..<bytes(460, rate: 16_000)]))
  }

  @Test func nothingIsPushedAfterTheEnd() throws {
    var trim = try SpeechTrim(sampleRate: Self.rate, firstOfTurn: false)
    _ = try trim.end()

    #expect(throws: SpeechTrim.Failure.ended) { try trim.push([0, 0]) }
    #expect(throws: SpeechTrim.Failure.ended) { try trim.end() }
  }

  @Test func aSampleRateTooLowForAFrameIsRefused() {
    #expect(throws: SpeechTrim.Failure.sampleRateTooLow) { try SpeechTrim(sampleRate: 99, firstOfTurn: true) }
  }
}
