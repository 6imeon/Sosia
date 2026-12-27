import Foundation
import Testing

@testable import SpeechModels

/// Plan 100: a model's packed copy answers as the model does, or isn't used. With Smart Turn, as it is small and in the app.
@Suite struct PackedModelTests {
  private static func answer(_ session: OrtSession) throws -> String {
    let input = try OrtTensor<Float>(shape: [1, WhisperFeatures.mels, WhisperFeatures.frames], filledWith: 0)
    for i in input.buffer.indices { input.buffer[i] = Float(i % 97) / 97 - 0.5 }
    return
      "\(try session.run([input], names: OrtNames(["input_features"]), outputs: OrtNames(["logits"]))[0].first(Float.self).bitPattern)"
  }

  /// A model in a folder of its own, and what loading it took: how many sessions had to answer.
  private final class Rig {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("packed-" + UUID().uuidString)
    let model: URL
    var answers: [String] = []
    /// What the next session answers, in place of its own.
    var pretend: String?

    init() throws { model = try ModelStore.standard().smartTurn }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func load() throws -> OrtSession {
      answers = []
      return try PackedModel(of: model, in: folder).session(threads: 2) {
        let answer = try pretend ?? PackedModelTests.answer($0)
        pretend = nil
        answers.append(answer)
        return answer
      }
    }

    func files() throws -> [URL] {
      let copies = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      return try copies.flatMap { try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
    }
    func copies() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }
    func weights() throws -> URL { try #require(try files().first { $0.pathExtension == "data" }) }
  }

  @Test func theCopyAnswersAsTheModelDoes() throws {
    let rig = try Rig()
    let own = try Self.answer(try OrtSession(model: rig.model, threads: 2))
    #expect(try Self.answer(try rig.load()) == own)
    #expect(try rig.files().count == 3)
    let made = try FileManager.default.attributesOfItem(atPath: rig.weights().path)[.modificationDate] as? Date
    // The second time it is the copy, made once.
    #expect(try Self.answer(try rig.load()) == own)
    #expect(rig.answers == [own])
    #expect(try FileManager.default.attributesOfItem(atPath: rig.weights().path)[.modificationDate] as? Date == made)
  }

  @Test func aCopyThatAnswersOtherwiseIsMadeAgain() throws {
    let rig = try Rig()
    _ = try rig.load()
    rig.pretend = "something else"
    let own = try Self.answer(try rig.load())
    // The bad one, then the model itself.
    #expect(rig.answers == ["something else", own])
    _ = try rig.load()
    #expect(rig.answers == [own])
  }

  @Test func damagedWeightsAreNotUsed() throws {
    let rig = try Rig()
    _ = try rig.load()
    let own = rig.answers
    let weights = try rig.weights()
    var data = try Data(contentsOf: weights)
    for i in stride(from: 0, to: data.count, by: 64) { data[i] ^= 0x55 }
    try data.write(to: weights)
    _ = try rig.load()
    #expect(rig.answers.last == own.first && rig.answers.count == 2)
    // Cut short: it isn't even opened.
    let handle = try FileHandle(forWritingTo: rig.weights())
    try handle.truncate(atOffset: 1_000)
    try handle.close()
    _ = try rig.load()
    #expect(rig.answers == own)
    #expect(try rig.copies().count == 1)
  }

  @Test func anOlderCopyGoes() throws {
    let rig = try Rig()
    let old = rig.folder.appendingPathComponent(
      rig.model.deletingPathExtension().lastPathComponent + "-0123456789abcdef")
    let other = rig.folder.appendingPathComponent("another-model-0123456789abcdef")
    for folder in [old, other] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    _ = try rig.load()
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: other.path))
  }
}
