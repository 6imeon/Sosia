import CryptoKit
import Foundation
import Testing

@testable import SpeechModels

/// The model store against a made-up manifest in a temporary folder: no real models needed.
@Suite struct ModelStoreTests {
  let root: URL
  let store: ModelStore
  let small = Data("small model".utf8)
  let big = Data("a bigger support model".utf8)

  init() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent("sosia-store-\(UUID().uuidString)")
    store = ModelStore(
      bundleFolder: root.appendingPathComponent("bundle"), supportFolder: root.appendingPathComponent("support"))
    try FileManager.default.createDirectory(at: store.bundleFolder, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: store.supportFolder.appendingPathComponent("folder"), withIntermediateDirectories: true)
    let manifest = """
      {"files": [
        {"path": "small.onnx", "place": "bundle", "bytes": \(small.count), "sha256": "\(Self.hash(small))"},
        {"path": "folder/big.onnx", "place": "support", "bytes": \(big.count), "sha256": "\(Self.hash(big))"}
      ]}
      """
    try Data(manifest.utf8).write(to: store.bundleFolder.appendingPathComponent("manifest.json"))
    try small.write(to: store.bundleFolder.appendingPathComponent("small.onnx"))
    try big.write(to: store.supportFolder.appendingPathComponent("folder/big.onnx"))
  }

  static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  private func file(_ path: String) -> URL { store.supportFolder.appendingPathComponent(path) }

  @Test func filesAreFoundInTheirPlaces() throws {
    let entries = try store.entries()

    #expect(store.url(for: entries[0]) == store.bundleFolder.appendingPathComponent("small.onnx"))
    #expect(store.url(for: entries[1]) == store.supportFolder.appendingPathComponent("folder/big.onnx"))
  }

  @Test func pinnedFilesPass() throws {
    try store.verify(hashes: true)
    try store.verifyOnce()
  }

  @Test func aMissingFileIsNamed() throws {
    try FileManager.default.removeItem(at: file("folder/big.onnx"))

    #expect(throws: ModelStore.Problem.missing("folder/big.onnx")) { try store.verify(hashes: false) }
  }

  @Test func aFileOfTheWrongSizeIsRefused() throws {
    try Data("short".utf8).write(to: file("folder/big.onnx"))

    #expect(throws: ModelStore.Problem.wrongSize("folder/big.onnx")) { try store.verify(hashes: false) }
  }

  @Test func aFileWithTheRightSizeButOtherBytesIsRefusedByItsHash() throws {
    try Data(repeating: 0x41, count: big.count).write(to: file("folder/big.onnx"))

    try store.verify(hashes: false)
    #expect(throws: ModelStore.Problem.wrongHash("folder/big.onnx")) { try store.verify(hashes: true) }
    #expect(throws: ModelStore.Problem.wrongHash("folder/big.onnx")) { try store.verifyOnce() }
  }

  /// Plan 78: what is left to download, and putting it in place.
  @Test func onlyWhatIsMissingOrWrongIsLeftToDownload() throws {
    #expect(try store.toDownload().isEmpty)
    try Data(repeating: 0x41, count: big.count).write(to: file("folder/big.onnx"))
    let left = try store.toDownload()
    #expect(left.map(\.path) == ["folder/big.onnx"])
    let came = root.appendingPathComponent("came.part")
    try big.write(to: came)
    try store.install(came, as: try #require(left.first))
    #expect(try store.toDownload().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: came.path))
  }

  /// With one file still to come, the ones here aren't hashed at every look.
  @Test func aFileHereIsRememberedWhileAnotherIsToCome() throws {
    try FileManager.default.removeItem(at: file("folder/big.onnx"))
    #expect(try store.toDownload().map(\.path) == ["folder/big.onnx"])
    try big.write(to: file("folder/big.onnx"))
    #expect(try store.toDownload().isEmpty)
    let first = try Data(contentsOf: store.stamp)
    #expect(String(decoding: first, as: UTF8.self).contains("big.onnx"))
    try FileManager.default.removeItem(at: file("folder/big.onnx"))
    #expect(try store.toDownload().count == 1)
  }

  @Test func aCheckedFileIsHashedAgainOnlyWhenItChanges() throws {
    try store.verifyOnce()
    #expect(FileManager.default.fileExists(atPath: store.stamp.path))

    // Same size, other bytes, and a new modification date: the stamp no longer matches, so it is hashed and refused.
    try Data(repeating: 0x41, count: big.count).write(to: file("folder/big.onnx"))
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: file("folder/big.onnx").path)

    #expect(throws: ModelStore.Problem.wrongHash("folder/big.onnx")) { try store.verifyOnce() }
  }

  @Test func noManifestIsAProblem() throws {
    try FileManager.default.removeItem(at: store.bundleFolder.appendingPathComponent("manifest.json"))

    #expect(throws: ModelStore.Problem.noManifest) { try store.entries() }
  }

  @Test func theRealManifestListsFiveFilesWithKnownPlaces() throws {
    let entries = try ModelStore.standard().entries()

    #expect(entries.count == 5)
    #expect(entries.filter { $0.place == .bundle }.count == 2)
  }
}
