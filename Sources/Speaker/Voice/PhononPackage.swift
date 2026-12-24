import Foundation

/// The Phonon model as Gradium publishes it: the same release as `scripts/fetch-phonon.sh`, which a test keeps in step.
public enum PhononPackage {
  public static let version = "v0.8.4"
  /// The zip, and the unpacked model, in bytes.
  public static let bytes = 94_440_629
  public static let unpacked = 210_000_000
  public static let sha256 = "843f9b39bed2068861777b121f12b9a233c2595d0175317ed2f12c55ea78217f"
  public static var url: URL? {
    URL(string: "https://github.com/gradium-ai/xn-ptts/releases/download/\(version)/phonon-31m-en-coreml.zip")
  }

  public enum Failure: Error { case notAModel }

  /// Unpacks the zip, already checked, and moves the model into place whole, so a failure never leaves half of one.
  public static func install(_ zip: URL, to models: URL = PhononVoice.defaultModels) async throws {
    let files = FileManager.default
    let parent = models.deletingLastPathComponent()
    try files.createDirectory(at: parent, withIntermediateDirectories: true)
    // What an unpacking cut short by quitting left behind.
    for name in (try? files.contentsOfDirectory(atPath: parent.path)) ?? [] where name.hasPrefix(".phonon-") {
      try? files.removeItem(at: parent.appending(path: name))
    }
    // Beside its place, so the move at the end can't cross to another disk.
    let work = parent.appending(path: ".phonon-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? files.removeItem(at: work) }
    try await unpack(zip, to: work)
    guard let folder = model(in: work) else { throw Failure.notAModel }
    try Data(sha256.utf8).write(to: folder.appending(path: ".sosia-sha256"))
    if files.fileExists(atPath: models.path) { try files.removeItem(at: models) }
    try files.moveItem(at: folder, to: models)
  }

  private static func unpack(_ zip: URL, to folder: URL) async throws {
    let ditto = Process()
    ditto.executableURL = URL(filePath: "/usr/bin/ditto")
    ditto.arguments = ["-x", "-k", zip.path, folder.path]
    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
      ditto.terminationHandler = { process in
        if process.terminationStatus == 0 { done.resume() } else { done.resume(throwing: Failure.notAModel) }
      }
      do { try ditto.run() } catch {
        ditto.terminationHandler = nil
        done.resume(throwing: error)
      }
    }
  }

  /// The folder with the model's `bundle.json`: the zip's own, or one inside it.
  private static func model(in folder: URL) -> URL? {
    let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return ([folder] + inside).first {
      FileManager.default.fileExists(atPath: $0.appending(path: "bundle.json").path)
    }
  }
}
