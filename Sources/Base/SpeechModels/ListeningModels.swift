// Ported from Spark: backend/src/Spark.Speech/Listening/IListeningModels.cs.

/// The three listening models, shared by everything one listener does. The tests use fakes.
public protocol ListeningModels: AnyObject {
  /// Silero for one listener: it carries state from one window to the next.
  func newVoiceDetector() throws -> any VoiceDetector

  /// Smart Turn: the probability that the turn so far is finished, from its last 8 s.
  func turnFinished(_ audio: UnsafeBufferPointer<Float>) throws -> Float

  /// Parakeet: the words in the audio, or "" for none.
  func transcribe(_ audio: UnsafeBufferPointer<Float>) throws -> String

  /// What tells one voice from another, made when it is first wanted (plan 83; not in Spark).
  func newVoicePrinter() throws -> any VoicePrinter

  /// Brings back what the system took out of memory in a long quiet (plan 100; not in Spark).
  func getReady() throws
}

public protocol VoiceDetector: AnyObject {
  /// The confidence that one 32 ms window, 512 samples at 16 kHz, is speech.
  func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float

  func reset()
}
