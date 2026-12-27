// Not in Spark (plan 100). ONNX Runtime packs a model's weights for the processor at every load, on the heap: 850 MB for
// Parakeet's encoder. Packed once and kept in a file, they are mapped instead, so the system keeps in memory only what
// is used, and can let go of it when others need the room.
import CryptoKit
import Foundation
import os

/// One model's packed copy, made on this Mac for its processor and this ONNX Runtime. It is only a copy: anything wrong
/// with it, and the model itself is loaded as before.
struct PackedModel {
  /// What a copy must answer with, and how big its files are, written when it was made.
  struct Made: Codable, Equatable {
    let answer: String
    let bytes: [String: Int]
  }

  private static let modelName = "model.onnx"
  private static let madeName = "made.json"
  /// Left free on the disk after a copy is made: it is about twice the size of its model.
  private static let leavesFree = 5_000_000_000
  private static let log = Logger(subsystem: "app.sosia", category: "speech")

  let model: URL
  /// Holds the copies, each in a folder of its own.
  let folder: URL
  private let copy: URL

  init(of model: URL, in folder: URL) throws {
    self.model = model
    self.folder = folder
    let bytes = try Self.size(of: model)
    let modified = try FileManager.default.attributesOfItem(atPath: model.path)[.modificationDate] as? Date
    let parts = [
      model.lastPathComponent, "\(bytes)", "\(modified?.timeIntervalSince1970 ?? 0)", OrtRuntime.version,
      Self.processor,
    ]
    let key = SHA256.hash(data: Data(parts.joined(separator: "|").utf8)).prefix(8).map { String(format: "%02x", $0) }
    copy = folder.appendingPathComponent(model.deletingPathExtension().lastPathComponent + "-" + key.joined())
  }

  /// The model, from its packed copy if there is a good one. Else as it is, and a copy is made for the next launch.
  /// `answer` runs a session on a fixed input: the copy's must be the model's own, to the last bit.
  func session(threads: Int, answer: (OrtSession) throws -> String) throws -> OrtSession {
    if let made = made() {
      if let session = try? OrtSession(
        model: copy.appendingPathComponent(Self.modelName), threads: threads, as: .packed),
        (try? answer(session)) == made.answer
      {
        return session
      }
      Self.log.error("A packed speech model was no good; making it again.")
    }
    clear()
    guard hasRoom() else { return try OrtSession(model: model, threads: threads) }
    do { return try make(threads: threads, answer: answer) } catch {
      Self.log.error("A speech model couldn't be packed: \(String(describing: error), privacy: .private)")
      return try OrtSession(model: model, threads: threads)
    }
  }

  /// Loads the model as it is, writing its packed copy meanwhile. The copy takes its place whole, or not at all.
  private func make(threads: Int, answer: (OrtSession) throws -> String) throws -> OrtSession {
    let files = FileManager.default
    let making = folder.appendingPathComponent("making-" + UUID().uuidString)
    try files.createDirectory(at: making, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: making) }
    // It can always be made again.
    var folder = folder
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)

    let session = try OrtSession(
      model: model, threads: threads, as: .saving(making.appendingPathComponent(Self.modelName)))
    var bytes: [String: Int] = [:]
    for file in try files.contentsOfDirectory(at: making, includingPropertiesForKeys: nil) {
      bytes[file.lastPathComponent] = try Self.size(of: file)
    }
    try JSONEncoder().encode(Made(answer: try answer(session), bytes: bytes))
      .write(to: making.appendingPathComponent(Self.madeName))
    try files.moveItem(at: making, to: copy)
    return session
  }

  /// The copy's own note, if every file is there at its size.
  private func made() -> Made? {
    guard let data = try? Data(contentsOf: copy.appendingPathComponent(Self.madeName)),
      let made = try? JSONDecoder().decode(Made.self, from: data),
      made.bytes[Self.modelName] != nil,
      made.bytes.allSatisfy({ (try? Self.size(of: copy.appendingPathComponent($0.key))) == $0.value })
    else { return nil }
    return made
  }

  /// This copy, those of an older model, runtime or processor, and any left half made an hour ago or more.
  private func clear() {
    let files = FileManager.default
    let name = model.deletingPathExtension().lastPathComponent + "-"
    let there = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])
    for item in there ?? [] {
      let created = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
      let isLeft = item.lastPathComponent.hasPrefix("making-") && created < Date(timeIntervalSinceNow: -3_600)
      if isLeft || item.lastPathComponent.hasPrefix(name) { try? files.removeItem(at: item) }
    }
  }

  private func hasRoom() -> Bool {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard
      let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage, let bytes = try? Self.size(of: model)
    else { return false }
    return free > Int64(Self.leavesFree + 2 * bytes)
  }

  private static func size(of file: URL) throws -> Int {
    try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
  }

  /// Its name, as "Apple M3 Pro": the packing depends on what the processor can do.
  private static let processor: String = {
    var size = 0
    sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
    var name = [UInt8](repeating: 0, count: size)
    sysctlbyname("machdep.cpu.brand_string", &name, &size, nil, 0)
    return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
  }()
}
