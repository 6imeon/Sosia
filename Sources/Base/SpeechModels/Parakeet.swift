// Ported from Spark: backend/src/Spark.Speech/Models/Parakeet.cs. Same trimming, features, TDT decoding and spacing.
// The encoder's weights may be mapped from a packed copy, with the same answers (plan 100; not in Spark).
import CryptoKit
import Foundation

/// Parakeet TDT 0.6B v3 (NVIDIA, CC-BY-4.0), int8, as istupakov exported it: our own 128-mel features into the encoder,
/// then our own TDT greedy decoder over the decoder-joint graph, as onnx-asr 0.12.0 decodes it. Exact zeros at either
/// end are cut first (padding a client added), and under 100 ms is nothing to recognise, as speechy's server did.
final class Parakeet {
  private static let minSamples = 16_000 / 10
  private static let maxTokensPerStep = 10
  private static let stateShape = [2, 1, 640]

  private let encoder: OrtSession
  private let decoder: OrtSession
  private let encoderInputs = OrtNames(["audio_signal", "length"])
  private let encoderOutputs = OrtNames(["outputs", "encoded_lengths"])
  private let decoderInputs = OrtNames([
    "encoder_outputs", "targets", "target_length", "input_states_1", "input_states_2",
  ])
  private let decoderOutputs = OrtNames(["outputs", "output_states_1", "output_states_2"])
  private let tokens: [String]
  private let blank: Int

  enum Failure: Error, CustomStringConvertible {
    case badVocabulary

    var description: String { "Parakeet's vocab.txt is malformed or has no <blk>." }
  }

  /// `packed` is where the encoder's packed copy is kept; nil loads it as it is.
  init(folder: URL, threads: Int, packed: URL?) throws {
    // vocab.txt: "<token> <id>" per line, ▁ marking a word's start; <blk> is the blank.
    let lines = try String(contentsOf: folder.appendingPathComponent("vocab.txt"), encoding: .utf8)
      .split(whereSeparator: \.isNewline)
    var tokens = [String](repeating: "", count: lines.count)
    for line in lines {
      let parts = line.split(separator: " ", omittingEmptySubsequences: false)
      guard parts.count == 2, let id = Int(parts[1]), tokens.indices.contains(id) else { throw Failure.badVocabulary }
      tokens[id] = parts[0].replacingOccurrences(of: "\u{2581}", with: " ")
    }
    guard let blank = tokens.firstIndex(of: "<blk>") else { throw Failure.badVocabulary }
    self.tokens = tokens
    self.blank = blank

    let model = folder.appendingPathComponent("encoder-model.int8.onnx")
    let (inputs, outputs) = (encoderInputs, encoderOutputs)
    encoder =
      if let packed {
        try PackedModel(of: model, in: packed).session(threads: threads) {
          try Self.answer(of: $0, inputs: inputs, outputs: outputs)
        }
      } else {
        try OrtSession(model: model, threads: threads)
      }
    decoder = try OrtSession(model: folder.appendingPathComponent("decoder_joint-model.int8.onnx"), threads: 1)
  }

  /// What the encoder makes of one second of fixed noise, as a hash.
  private static func answer(of encoder: OrtSession, inputs: OrtNames, outputs: OrtNames) throws -> String {
    let frames = 101
    let signal = try OrtTensor<Float>(shape: [1, NemoFeatures.mels, frames], filledWith: 0)
    var seed: UInt64 = 1
    for i in signal.buffer.indices {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      signal.buffer[i] = (Float(seed >> 40) / Float(1 << 24) - 0.5) * 2
    }
    let length = try OrtTensor<Int64>(shape: [1], filledWith: Int64(frames))
    let encoded = try encoder.run([signal, length], names: inputs, outputs: outputs)
    return try encoded[0].withData(Float.self) { values in
      SHA256.hash(data: UnsafeRawBufferPointer(values)).map { String(format: "%02x", $0) }.joined()
    }
  }

  func transcribe(_ whole: UnsafeBufferPointer<Float>) throws -> String {
    guard let first = whole.firstIndex(where: { $0 != 0 }), let last = whole.lastIndex(where: { $0 != 0 }) else {
      return ""
    }
    let audio = UnsafeBufferPointer(rebasing: whole[first...last])
    guard audio.count >= Self.minSamples, let features = NemoFeatures.compute(audio) else { return "" }

    let frames = NemoFeatures.frameCount(samples: audio.count)
    let signal = try features.withUnsafeBufferPointer {
      try OrtTensor(shape: [1, NemoFeatures.mels, frames], copying: $0)
    }
    let length = try OrtTensor<Int64>(shape: [1], filledWith: Int64(frames))
    let encoded = try encoder.run([signal, length], names: encoderInputs, outputs: encoderOutputs)

    // outputs [1, 1024, T]: one 1024-wide column per encoder frame.
    let shape = try encoded[0].shape()
    guard shape.count == 3, shape[0] == 1 else {
      throw OrtError(description: "Parakeet's encoder gave an unexpected shape.")
    }
    let (width, steps) = (shape[1], shape[2])
    let valid = Int(max(0, min(try encoded[1].first(Int64.self), Int64(steps))))
    let ids = try encoded[0].withData(Float.self) { try decode($0, width: width, steps: steps, valid: valid) }
    return text(ids)
  }

  /// Greedy TDT: at each encoder frame the joint gives a token (the argmax of the vocabulary's outputs) and a duration
  /// (the argmax of the last five). A token that isn't blank is kept with the decoder state it produced; the duration
  /// moves on that many frames; a zero duration stays on the frame unless the token was blank or ten came from it.
  private func decode(_ encoded: UnsafeBufferPointer<Float>, width: Int, steps: Int, valid: Int) throws -> [Int] {
    var ids: [Int] = []
    let column = try OrtTensor<Float>(shape: [1, width, 1], filledWith: 0)
    let target = try OrtTensor<Int32>(shape: [1, 1], filledWith: 0)
    let targetLength = try OrtTensor<Int32>(shape: [1], filledWith: 1)
    let state1 = try OrtTensor<Float>(shape: Self.stateShape, filledWith: 0)
    let state2 = try OrtTensor<Float>(shape: Self.stateShape, filledWith: 0)
    var t = 0
    var emitted = 0
    while t < valid {
      for d in 0..<width { column.buffer[d] = encoded[d * steps + t] }
      target.buffer[0] = Int32(ids.last ?? blank)

      let joint = try decoder.run(
        [column, target, targetLength, state1, state2], names: decoderInputs, outputs: decoderOutputs)

      let (token, step) = try joint[0].withData(Float.self) { outputs in
        // The vocabulary's outputs, then at least one duration: anything else means vocab.txt doesn't match the model.
        guard outputs.count > tokens.count else {
          throw OrtError(description: "Parakeet's joint output doesn't match vocab.txt.")
        }
        return (
          Self.argMax(UnsafeBufferPointer(rebasing: outputs[..<tokens.count])),
          Self.argMax(UnsafeBufferPointer(rebasing: outputs[tokens.count...]))
        )
      }
      if token != blank {
        try joint[1].copy(into: state1)
        try joint[2].copy(into: state2)
        ids.append(token)
        emitted += 1
      }
      if step > 0 {
        t += step
        emitted = 0
      } else if token == blank || emitted == Self.maxTokensPerStep {
        t += 1
        emitted = 0
      }
    }
    return ids
  }

  // onnx-asr's spacing: none at the start, none before a character that isn't part of a word (punctuation). Spark's
  // regex is `\A\s|\s\B|(\s)\b`, replaced by " " when the group matched and "" otherwise.
  private func text(_ ids: [Int]) -> String {
    let joined = ids.map { tokens[$0] }.joined()
    return Self.spacing(joined)
  }

  static func spacing(_ text: String) -> String {
    let source = text as NSString
    let range = NSRange(location: 0, length: source.length)
    let output = NSMutableString()
    var at = 0
    for match in spacingPattern.matches(in: text, range: range) {
      output.append(source.substring(with: NSRange(location: at, length: match.range.location - at)))
      if match.range(at: 1).location != NSNotFound { output.append(" ") }
      at = match.range.location + match.range.length
    }
    output.append(source.substring(from: at))
    return output as String
  }

  // A literal pattern, checked by the tests: it always compiles.
  // swift-format-ignore: NeverUseForceTry
  private static let spacingPattern = try! NSRegularExpression(pattern: #"\A\s|\s\B|(\s)\b"#)

  /// The first index of the largest value, as Spark's loop finds it.
  private static func argMax(_ values: UnsafeBufferPointer<Float>) -> Int {
    var best = 0
    guard values.count > 1 else { return best }
    for i in 1..<values.count where values[i] > values[best] { best = i }
    return best
  }
}
