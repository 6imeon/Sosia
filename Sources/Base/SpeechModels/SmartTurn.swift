// Ported from Spark: backend/src/Spark.Speech/Models/SmartTurn.cs. Same padding, features and output; four threads, not
// one, which answers the same and sooner (plan 100).
import Foundation

/// Smart Turn v3.2 (BSD-2-Clause), int8 for CPU: the last 8 s of the turn, zeros before a shorter one, as Whisper's
/// features; it answers the probability that the speaker has finished, as Pipecat 1.12.0's LocalSmartTurnAnalyzerV3 asks.
final class SmartTurn {
  private let session: OrtSession
  private let inputs = OrtNames(["input_features"])
  private let outputs = OrtNames(["logits"])
  private let features: OrtTensor<Float>
  private var padded = [Float](repeating: 0, count: WhisperFeatures.samples)

  init(model: URL, threads: Int) throws {
    session = try OrtSession(model: model, threads: threads)
    features = try OrtTensor(shape: [1, WhisperFeatures.mels, WhisperFeatures.frames], filledWith: 0)
  }

  func finished(_ audio: UnsafeBufferPointer<Float>) throws -> Float {
    let take = min(audio.count, padded.count)
    padded.withUnsafeMutableBufferPointer { padded in
      padded.update(repeating: 0)
      _ = UnsafeMutableBufferPointer(rebasing: padded[(padded.count - take)...])
        .update(fromContentsOf: UnsafeBufferPointer(rebasing: audio[(audio.count - take)...]))
      WhisperFeatures.compute(UnsafeBufferPointer(padded), into: features.buffer)
    }

    let results = try session.run([features], names: inputs, outputs: outputs)
    // Named logits, but the graph ends in a sigmoid: it's the probability.
    return try results[0].first(Float.self)
  }
}
