// Ported from Spark: backend/src/Spark.Speech/Models/SpeechModels.cs. Same threads and warm-up,
// but for Smart Turn's threads (plan 100).
import Foundation
import os

/// The three models, loaded once. Threads as speechy measured them: Parakeet four, the voice detector
/// one. Smart Turn has four too: the owner waits for it after every turn, and nothing else runs then (plan 100). Not shared between
/// threads: the listening loop owns it.
public final class SpeechModelSet: ListeningModels {
  private let silero: SileroVad
  private let smartTurn: SmartTurn
  private let parakeet: Parakeet
  private let store: ModelStore
  private static let log = Logger(subsystem: "app.sosia", category: "speech")

  private init(store: ModelStore, parakeetThreads: Int, turnThreads: Int, isPacked: Bool) throws {
    self.store = store
    silero = try SileroVad(model: store.silero)
    smartTurn = try SmartTurn(model: store.smartTurn, threads: turnThreads)
    parakeet = try Parakeet(
      folder: store.parakeet, threads: parakeetThreads, packed: isPacked ? store.packed : nil)
  }

  /// Fixed noise at ±0.01, the same every launch (Spark used .NET's Random(0); any fixed noise will do).
  private static let noise: [Float] = {
    var seed: UInt64 = 0
    return (0..<(16_000 * 8)).map { _ in
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return (Float(seed >> 40) / Float(1 << 24) - 0.5) * 0.02
    }
  }()

  /// Checks the files (sizes always, hashes once: `ModelStore.verifyOnce`), loads the models and runs each once, Parakeet on every length a turn has: the first run
  /// pages the weights in and each new input length is slow once (speechy measured 0.6–1.7 s, then 0.1–0.2 s), so no
  /// turn pays for it. Takes a few seconds: call it off the main thread.
  /// `isPacked`: Parakeet's weights come from a copy packed for this Mac, made at the first launch (plan 100).
  public static func load(
    store: ModelStore, parakeetThreads: Int = 4, turnThreads: Int = 4, isPacked: Bool = true
  ) throws -> SpeechModelSet {
    let started = ContinuousClock.now
    try store.verifyOnce()
    let models = try SpeechModelSet(
      store: store, parakeetThreads: parakeetThreads, turnThreads: turnThreads, isPacked: isPacked)
    let loaded = ContinuousClock.now
    try noise.withUnsafeBufferPointer { noise in
      for seconds in [0.5, 1, 1.5, 2, 2.5, 3, 4, 5, 6, 8] {
        _ = try models.parakeet.transcribe(UnsafeBufferPointer(rebasing: noise[..<Int(16_000 * seconds)]))
      }
      _ = try models.turnFinished(noise)
      _ = try models.newVoiceDetector().confidence(UnsafeBufferPointer(rebasing: noise[..<SileroVad.window]))
    }
    let warm = ContinuousClock.now
    log.info(
      "Speech models loaded in \(Int((loaded - started).milliseconds), privacy: .public) ms, warmed in \(Int((warm - loaded).milliseconds), privacy: .public) ms"
    )
    return models
  }

  public func newVoiceDetector() throws -> any VoiceDetector { try silero.newDetector() }

  public func turnFinished(_ audio: UnsafeBufferPointer<Float>) throws -> Float { try smartTurn.finished(audio) }

  /// Parakeet, with the quiet round the words cut off and a second try when it misses them (plan 83; not in Spark).
  public func transcribe(_ audio: UnsafeBufferPointer<Float>) throws -> String {
    try SecondTry.words(in: audio) { try parakeet.transcribe($0) }
  }

  /// One short pass each: about 40 ms with everything in memory.
  public func getReady() throws {
    try Self.noise.withUnsafeBufferPointer { noise in
      _ = try parakeet.transcribe(UnsafeBufferPointer(rebasing: noise[..<8_000]))
      _ = try smartTurn.finished(noise)
    }
  }

  public func newVoicePrinter() throws -> any VoicePrinter { try VoiceModel(store: store) }
}
