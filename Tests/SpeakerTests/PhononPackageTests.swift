import Foundation
import Synchronization
import Testing

@testable import Speaker

/// Plan 78: the voice Sosia downloads itself.
@Suite struct PhononPackageTests {
  /// The app and `scripts/fetch-phonon.sh` take the same file.
  @Test func theAppAndTheScriptAgree() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let script = try String(contentsOf: root.appending(path: "scripts/fetch-phonon.sh"), encoding: .utf8)
    #expect(script.contains("version=\"\(PhononPackage.version)\""))
    #expect(script.contains("expected=\"\(PhononPackage.sha256)\""))
    #expect(PhononPackage.url?.absoluteString.hasSuffix("/\(PhononPackage.version)/phonon-31m-en-coreml.zip") == true)
  }

  @Test func aZipIsUnpackedInPlaceOfTheOldModel() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sosia-phonon-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let inside = root.appending(path: "made/phonon")
    try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
    try Data("new".utf8).write(to: inside.appending(path: "bundle.json"))
    let zip = root.appending(path: "model.zip")
    let ditto = try Process.run(
      URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k", root.appending(path: "made").path, zip.path])
    ditto.waitUntilExit()

    let models = root.appending(path: "Models/phonon")
    try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
    try Data("old".utf8).write(to: models.appending(path: "bundle.json"))
    // One that quitting cut short.
    try FileManager.default.createDirectory(
      at: root.appending(path: "Models/.phonon-old/half"), withIntermediateDirectories: true)
    try await PhononPackage.install(zip, to: models)
    #expect(try String(contentsOf: models.appending(path: "bundle.json"), encoding: .utf8) == "new")
    #expect(PhononVoice.isInstalled(at: models))
    let left = try FileManager.default.contentsOfDirectory(atPath: models.deletingLastPathComponent().path)
    #expect(left == ["phonon"])
  }

  @Test func somethingElseLeavesTheOldModelAlone() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "sosia-phonon-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let models = root.appending(path: "phonon")
    try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
    try Data("old".utf8).write(to: models.appending(path: "bundle.json"))
    let zip = root.appending(path: "bad.zip")
    try Data("not a zip".utf8).write(to: zip)
    await #expect(throws: (any Error).self) { try await PhononPackage.install(zip, to: models) }
    #expect(PhononVoice.isInstalled(at: models))
  }
}
