import Dispatch
import Foundation
import SpeechModels
import os

/// What the listening loop takes, in one ordered stream: audio, and the changes that must land at an exact point in it.
public enum ListenerInput: Sendable {
  /// 16 kHz float samples in −1…1, any length.
  case audio([Float])
  /// 16 kHz PCM16, any length.
  case pcm([Int16])
  /// The assistant's voice started or stopped playing: speech then has to interrupt it.
  case assistantSpeaking(Bool)
  /// Muting drops the turn so far; nothing is heard until unmuted.
  case mute(Bool)
  /// The hold-to-talk key went down or up (plan 69): while it is down the turn doesn't end, and letting go ends it.
  case hold(Bool)
  /// Only this voice counts from here (plan 83); nil hears everybody.
  case onlyVoice(VoicePrint?)
  /// Words with a name in them cut in from here, however few (plan 111); nil: as always.
  case waitForName((@Sendable (String) -> Bool)?)
  /// Somebody is about to speak, perhaps after hours of quiet (plan 100).
  case getReady
}

/// The listener behind an actor: one ordered stream of inputs in, listen events out. Speaking and mute changes land at
/// the same audio position on every run, because they travel in the same stream as the audio. It runs on its own
/// serial queue, because the models take tens to hundreds of milliseconds and would otherwise hold one of Swift's shared
/// threads. The real-time audio callback must not feed the stream itself: plan 04's pump does.
public actor ListeningLoop {
  public nonisolated let events: AsyncStream<ListenEvent>
  private let continuation: AsyncStream<ListenEvent>.Continuation
  private let listener: Listener
  private let queue: DispatchSerialQueue
  private var failures = 0
  private static let log = Logger(subsystem: "app.sosia", category: "listening")

  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  public init(models: sending any ListeningModels, vocabulary: Vocabulary = Vocabulary([])) throws {
    let (events, continuation) = AsyncStream.makeStream(of: ListenEvent.self, bufferingPolicy: .unbounded)
    self.events = events
    self.continuation = continuation
    queue = DispatchSerialQueue(label: "app.sosia.listening", qos: .userInitiated)
    listener = try Listener(models: models, vocabulary: vocabulary) { continuation.yield($0) }
  }

  /// Takes the inputs in order until their stream ends, then ends the event stream. Run it once.
  public func run(_ inputs: AsyncStream<ListenerInput>) async {
    for await input in inputs { take(input) }
    continuation.finish()
  }

  /// Samples heard so far, not counting any while muted.
  public var heard: Int64 { listener.heard }

  /// How many model failures listening has gone on past.
  public var failureCount: Int { failures }

  private func take(_ input: ListenerInput) {
    do {
      switch input {
      case .audio(let samples): try samples.withUnsafeBufferPointer { try listener.hear($0) }
      case .pcm(let samples): try samples.withUnsafeBufferPointer { try listener.hear($0) }
      case .assistantSpeaking(let speaking): listener.assistantSpeaking(speaking)
      case .mute(let muted): listener.mute(muted)
      case .hold(let held): try listener.hold(held)
      case .onlyVoice(let voice): listener.onlyVoice(voice)
      case .waitForName(let isCalled): listener.waitForName(isCalled)
      case .getReady: try listener.getReady()
      }
    } catch {
      // The listener has already dropped the turn and heard the rest of the frame. The error names a model, never
      // audio or words, but it can hold a file path, so it stays private.
      failures += 1
      Self.log.error(
        "A speech model failed (\(self.failures, privacy: .public) so far): \(String(describing: error), privacy: .private)"
      )
    }
  }
}
