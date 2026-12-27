// Ported from Spark: backend/tests/Spark.Speech.Tests/Fixtures.cs (FakeModels and TestCall).
import SpeechModels
import SpeechTestSupport
import Testing

@testable import Listener

/// Hand-written stand-ins for the three models: a window is speech when its RMS passes `speechAbove`, with confidence
/// `speechConfidence`; Smart Turn and Parakeet answer from scripts, and say what audio they got.
final class FakeModels: ListeningModels {
  var speechAbove = 1e-4
  var speechConfidence: Float = 1

  /// Smart Turn's answers in order; 0.9 (finished) once they run out.
  var finished: [Float] = []

  /// Parakeet's answers in order; "" once they run out.
  var words: [String] = []

  /// How many of Parakeet's next calls throw, before it answers again.
  var failTranscribing = 0
  /// How many of Smart Turn's next calls throw.
  var failJudging = 0

  struct Failure: Error {}

  /// The length of the audio each call got, in samples.
  var judged: [Int] = []
  var transcribed: [Int] = []

  func newVoiceDetector() -> any VoiceDetector { Detector(models: self) }

  func turnFinished(_ audio: UnsafeBufferPointer<Float>) throws -> Float {
    if failJudging > 0 {
      failJudging -= 1
      throw Failure()
    }
    judged.append(audio.count)
    return finished.isEmpty ? 0.9 : finished.removeFirst()
  }

  func transcribe(_ audio: UnsafeBufferPointer<Float>) throws -> String {
    if failTranscribing > 0 {
      failTranscribing -= 1
      throw Failure()
    }
    transcribed.append(audio.count)
    return words.isEmpty ? "" : words.removeFirst()
  }

  var readied = 0
  func getReady() { readied += 1 }

  /// Tells voices apart for "Only my voice"; none fails.
  var printer: (any VoicePrinter)?

  func newVoicePrinter() throws -> any VoicePrinter {
    guard let printer else { throw Failure() }
    return printer
  }

  private final class Detector: VoiceDetector {
    private let models: FakeModels

    init(models: FakeModels) { self.models = models }

    func confidence(_ window: UnsafeBufferPointer<Float>) -> Float {
      var sum = 0.0
      for x in window { sum += Double(x) * Double(x) }
      return (sum / Double(window.count)).squareRoot() > models.speechAbove ? models.speechConfidence : 0
    }

    func reset() {}
  }
}

/// A listener and everything it has said.
final class TestCall {
  private(set) var events: [ListenEvent] = []
  private(set) var listener: Listener!

  init(_ models: any ListeningModels, _ vocabulary: [String] = []) throws {
    listener = try Listener(models: models, vocabulary: Vocabulary(vocabulary)) { [unowned self] in
      self.events.append($0)
    }
  }

  /// Feeds the audio in frames, 20 ms unless said otherwise.
  @discardableResult
  func hear(_ audio: [Int16], frame: Int = Fixtures.rate / 50) throws -> TestCall {
    try audio.withUnsafeBufferPointer { all in
      var i = 0
      while i < all.count {
        try listener.hear(UnsafeBufferPointer(rebasing: all[i..<min(i + frame, all.count)]))
        i += frame
      }
    }
    return self
  }

  var types: [String] {
    events.map { event in
      switch event {
      case .speechStarted: "speech_started"
      case .speechStopped: "speech_stopped"
      case .words: "words"
      case .turnDecision: "turn_decision"
      case .turnEnded: "turn_ended"
      case .interrupted: "interrupted"
      case .speechIgnored: "speech_ignored"
      case .someoneElse: "someone_else"
      case .hearsEveryone: "hears_everyone"
      }
    }
  }

  var started: [Int64] { events.compactMap { if case .speechStarted(let at) = $0 { at } else { nil } } }
  var stopped: [Int64] { events.compactMap { if case .speechStopped(let at) = $0 { at } else { nil } } }
  var words: [String] { events.compactMap { if case .words(_, let text, _) = $0 { text } else { nil } } }
  var decisions: [Bool] {
    events.compactMap { if case .turnDecision(_, let finished, _, _) = $0 { finished } else { nil } }
  }
  var ended: [(at: Int64, text: String, reason: TurnEndReason)] {
    events.compactMap { if case .turnEnded(let at, let text, let reason) = $0 { (at, text, reason) } else { nil } }
  }
  var interrupted: Int { events.filter { if case .interrupted = $0 { true } else { false } }.count }
  var ignored: Int { events.filter { if case .speechIgnored = $0 { true } else { false } }.count }

  var someoneElse: [(text: String, mayBeOwner: Bool)] {
    events.compactMap { if case .someoneElse(_, let text, let near) = $0 { (text, near) } else { nil } }
  }

  /// The one turn that ended; records an issue otherwise.
  func onlyEnded() throws -> (at: Int64, text: String, reason: TurnEndReason) {
    try #require(ended.count == 1, "\(ended.count) turns ended")
    return ended[0]
  }

  func onlyStopped() throws -> Int64 {
    try #require(stopped.count == 1, "\(stopped.count) stops")
    return stopped[0]
  }
}
