import SpeechModels
import SpeechTestSupport
import Testing

@testable import Listener

/// The voice detector left alone while it is quiet (plan 123), with every answer that matters just as it was.
@Suite struct QuietWindowsTests {
  /// Its answer depends on every window since the reset, and on their order, as Silero's does.
  private final class Remembering: VoiceDetector {
    private(set) var asked = 0
    private var state: Float = 0
    struct Failure: Error {}
    var fails = false

    func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float {
      if fails { throw Failure() }
      asked += 1
      state = window.reduce(state) { ($0 * 0.75 + $1).truncatingRemainder(dividingBy: 1) }
      return state
    }

    func reset() { state = 0 }
  }

  private static func window(_ n: Int) -> [Float] { (0..<512).map { Float(($0 * 7 + n * 31) % 101) / 101 } }

  @Test func theAnswersThatMatterAreTheSameToTheLastBit() throws {
    let (always, behind) = (Remembering(), Remembering())
    let quiet = QuietWindows(behind)
    for n in 0..<400 {
      // Loud in stretches, with a reset now and then, in quiet and in speech.
      let isLoud = n % 50 >= 20 && n % 7 != 0
      let answer = try Self.window(n).withUnsafeBufferPointer { try always.confidence($0) }
      if isLoud {
        let late = try Self.window(n).withUnsafeBufferPointer { try quiet.confidence($0) }
        #expect(late.bitPattern == answer.bitPattern, "window \(n)")
      } else {
        Self.window(n).withUnsafeBufferPointer { quiet.passOver($0) }
      }
      if n % 90 == 89 || n % 131 == 0 {
        always.reset()
        quiet.reset()
      }
    }
    #expect(behind.asked < always.asked)
  }

  @Test func whatWasPassedOverIsLetGoAfterAFailure() throws {
    let detector = Remembering()
    let quiet = QuietWindows(detector)
    let ask = { () throws -> Float in try Self.window(1).withUnsafeBufferPointer { try quiet.confidence($0) } }
    Self.window(1).withUnsafeBufferPointer { quiet.passOver($0) }
    detector.fails = true
    #expect(throws: Remembering.Failure.self) { try ask() }
    detector.fails = false
    _ = try ask()
    #expect(detector.asked == 1)
  }

  private final class Models: ListeningModels {
    let detector = Remembering()
    func newVoiceDetector() -> any VoiceDetector { detector }
    func turnFinished(_ audio: UnsafeBufferPointer<Float>) -> Float { 0.9 }
    func transcribe(_ audio: UnsafeBufferPointer<Float>) -> String { "" }
    func getReady() {}
    func newVoicePrinter() throws -> any VoicePrinter { throw Remembering.Failure() }
  }

  @Test func aQuietRoomAsksItNothing() throws {
    let models = Models()
    let call = try TestCall(models)
    try call.hear(Fixtures.silence(60))
    #expect(models.detector.asked == 0)
    try call.hear(Fixtures.tone(1, amplitude: 0.5))
    // The second of tone, and at most the 5 s before it.
    #expect((20...190).contains(models.detector.asked))
  }
}
