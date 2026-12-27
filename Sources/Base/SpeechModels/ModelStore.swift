import CryptoKit
import Foundation

/// Where the speech model files are, and whether they are the files `Models/manifest.json` pins. Silero, Smart Turn
/// and the voice model ship inside the app; Parakeet (about 670 MB) lives in `~/Library/Application Support/Sosia/Models/`.
/// Sosia downloads it there itself (plan 78), and so does `scripts/fetch-models.sh`.
public struct ModelStore: Sendable {
  public let bundleFolder: URL
  public let supportFolder: URL

  /// Where a file lives: inside the app, or in Application Support.
  public enum Place: String, Decodable, Sendable {
    case bundle
    case support
  }

  public struct Entry: Decodable, Sendable {
    public let path: String
    public let place: Place
    public let bytes: Int
    public let sha256: String
    /// Where it is downloaded from; nil only in a test's manifest.
    public let url: URL?
  }

  public enum Problem: Error, Equatable, CustomStringConvertible {
    case noManifest
    case missing(String)
    case wrongSize(String)
    case wrongHash(String)

    public var description: String {
      switch self {
      case .noManifest: "The model manifest isn't in the app."
      case .missing(let path): "The speech model file \(path) is missing. Run scripts/fetch-models.sh."
      case .wrongSize(let path), .wrongHash(let path):
        "The speech model file \(path) isn't the pinned one. Run scripts/fetch-models.sh."
      }
    }
  }

  public init(bundleFolder: URL, supportFolder: URL) {
    self.bundleFolder = bundleFolder
    self.supportFolder = supportFolder
  }

  /// The app's own models folder and the user's Application Support folder.
  public static func standard() throws -> ModelStore {
    guard let bundled = Bundle.module.url(forResource: "Models", withExtension: nil) else { throw Problem.noManifest }
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
    return ModelStore(bundleFolder: bundled, supportFolder: support.appendingPathComponent("Sosia/Models"))
  }

  public var silero: URL { bundleFolder.appendingPathComponent("silero_vad.onnx") }
  public var smartTurn: URL { bundleFolder.appendingPathComponent("smart-turn-v3.2-cpu.onnx") }
  /// Tells one voice from another (plan 83).
  public var voice: URL { bundleFolder.appendingPathComponent("voxceleb_resnet34_LM.onnx") }
  public var parakeet: URL { supportFolder.appendingPathComponent("parakeet-tdt-0.6b-v3-int8") }

  /// Copies of models with their weights packed for this Mac (plan 100). They can always be made again.
  public var packed: URL { supportFolder.appendingPathComponent("packed") }

  public func entries() throws -> [Entry] {
    struct Manifest: Decodable { let files: [Entry] }
    let url = bundleFolder.appendingPathComponent("manifest.json")
    guard let data = try? Data(contentsOf: url) else { throw Problem.noManifest }
    return try JSONDecoder().decode(Manifest.self, from: data).files
  }

  public func url(for entry: Entry) -> URL {
    (entry.place == .bundle ? bundleFolder : supportFolder).appendingPathComponent(entry.path)
  }

  /// Checks every file is there at its pinned size; with `hashes`, its SHA-256 too (about a second for all of them).
  public func verify(hashes: Bool) throws {
    for entry in try entries() {
      let url = url(for: entry)
      guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
        throw Problem.missing(entry.path)
      }
      guard (attributes[.size] as? Int) == entry.bytes else { throw Problem.wrongSize(entry.path) }
      if hashes, try Self.sha256(of: url) != entry.sha256 { throw Problem.wrongHash(entry.path) }
    }
  }

  /// Where `verifyOnce` remembers the files it has hashed.
  public var stamp: URL { supportFolder.appendingPathComponent("verified.json") }

  /// Checks every file's size, and its SHA-256 the first time it is seen: a file whose size and modification date match
  /// the stamp from an earlier check isn't hashed again. Hashing all of them takes about a second.
  public func verifyOnce() throws {
    let earlier = stamped()
    var seen: [String: Seen] = [:]
    for entry in try entries() { seen[entry.path] = try check(entry, against: earlier) }
    if seen != earlier { try remember(seen) }
  }

  private func remember(_ seen: [String: Seen]) throws {
    try FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true)
    try JSONEncoder().encode(seen).write(to: stamp, options: .atomic)
  }

  private struct Seen: Codable, Equatable {
    let bytes: Int
    let modified: Double
    let sha256: String
  }

  private func stamped() -> [String: Seen] {
    (try? JSONDecoder().decode([String: Seen].self, from: Data(contentsOf: stamp))) ?? [:]
  }

  /// One file's size, and its hash if it isn't the one checked earlier.
  private func check(_ entry: Entry, against earlier: [String: Seen]) throws -> Seen {
    let url = url(for: entry)
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
      throw Problem.missing(entry.path)
    }
    guard (attributes[.size] as? Int) == entry.bytes else { throw Problem.wrongSize(entry.path) }
    let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    let now = Seen(bytes: entry.bytes, modified: modified, sha256: entry.sha256)
    if earlier[entry.path] != now, try Self.sha256(of: url) != entry.sha256 { throw Problem.wrongHash(entry.path) }
    return now
  }

  /// The files outside the app that aren't there, or aren't the pinned ones: what is left to download. The right ones are
  /// remembered, so looking again is quick while others are still to come.
  public func toDownload() throws -> [Entry] {
    let earlier = stamped()
    var seen = earlier
    var left: [Entry] = []
    for entry in try entries() where entry.place == .support {
      if let now = try? check(entry, against: earlier) { seen[entry.path] = now } else { left.append(entry) }
    }
    // Not remembered, they are only hashed again.
    if seen != earlier { try? remember(seen) }
    return left
  }

  /// Moves a downloaded file, already checked, to its place.
  public func install(_ file: URL, as entry: Entry) throws {
    let target = url(for: entry)
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    try FileManager.default.moveItem(at: file, to: target)
  }

  static func sha256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hash = SHA256()
    while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hash.update(data: chunk) }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
