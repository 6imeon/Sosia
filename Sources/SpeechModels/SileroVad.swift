// Ported from Spark: backend/src/Spark.Speech/Models/SileroVad.cs. Same inputs, context and state handling.
import Foundation

/// Silero VAD v6.1 (MIT), the file speechy's thresholds were tuned on. Each 512-sample window goes in after the previous
/// window's last 64 samples, with the [2, 1, 128] state the last run returned, as Pipecat 1.12.0's wrapper does.
final class SileroVad {
  static let window = 512
  private static let context = 64

  fileprivate let session: OrtSession
  fileprivate let inputs = OrtNames(["input", "state", "sr"])
  fileprivate let outputs = OrtNames(["output", "stateN"])

  init(model: URL) throws {
    session = try OrtSession(model: model, threads: 1)
  }

  func newDetector() throws -> any VoiceDetector { try Detector(vad: self) }

  private final class Detector: VoiceDetector {
    private let vad: SileroVad
    private let input: OrtTensor<Float>
    private let state: OrtTensor<Float>
    private let sampleRate: OrtTensor<Int64>

    init(vad: SileroVad) throws {
      self.vad = vad
      input = try OrtTensor(shape: [1, SileroVad.context + SileroVad.window], filledWith: 0)
      state = try OrtTensor(shape: [2, 1, 128], filledWith: 0)
      sampleRate = try OrtTensor(shape: [], filledWith: 16_000)
    }

    func confidence(_ window: UnsafeBufferPointer<Float>) throws -> Float {
      precondition(window.count == SileroVad.window, "Silero takes \(SileroVad.window) samples.")
      let buffer = input.buffer
      _ = UnsafeMutableBufferPointer(rebasing: buffer[SileroVad.context...]).update(fromContentsOf: window)

      let results = try vad.session.run([input, state, sampleRate], names: vad.inputs, outputs: vad.outputs)

      let confidence = try results[0].first(Float.self)
      try results[1].copy(into: state)
      // The last 64 samples of this window are the next one's context.
      for i in 0..<SileroVad.context { buffer[i] = buffer[SileroVad.window + i] }
      return confidence
    }

    func reset() {
      input.buffer.update(repeating: 0)
      state.buffer.update(repeating: 0)
    }
  }
}
