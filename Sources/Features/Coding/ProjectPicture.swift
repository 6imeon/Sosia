import Foundation
import ImageIO
import UniformTypeIdentifiers
import WidgetFacts

/// The newest picture in a project (plan 102): what an agent took of its own work, most often. It is the owner's own and is
/// only shown to them: never to the model, and never kept or logged.
nonisolated struct ProjectPicture: Sendable, Equatable {
  var name: String
  var data: Data
  /// Its width by its height.
  var shape: Double
  var made: Date

  var age: String {
    let seconds = Date.now.timeIntervalSince(made)
    return seconds < 60 ? "just now" : "\(AgentFace.length(seconds)) ago"
  }

  /// Where a project keeps what isn't its own work, or what is made again.
  private static let passed: Set = [
    ".git", "node_modules", ".build", "DerivedData", ".venv", "venv", ".next", "Pods", ".cache", "vendor",
  ]
  private static let kinds: Set = ["png", "jpg", "jpeg", "webp", "gif", "heic"]
  /// So that a huge folder doesn't hold up the answer.
  private static let mostFiles = 60_000
  private static let mostBytes = 60_000_000

  /// Its place and when it changed. Links aren't followed, so nothing outside the folder is found.
  @concurrent static func newest(in folder: URL) async -> (file: URL, made: Date)? {
    let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
    guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return nil }
    var newest: (file: URL, made: Date)?
    var seen = 0
    while seen < mostFiles, !Task.isCancelled, let file = all.nextObject() as? URL {
      seen += 1
      guard let facts = try? file.resourceValues(forKeys: Set(keys)) else { continue }
      if facts.isDirectory == true {
        if passed.contains(file.lastPathComponent) || file.pathExtension == "app" { all.skipDescendants() }
      } else if facts.isRegularFile == true, kinds.contains(file.pathExtension.lowercased()),
        let size = facts.fileSize, size > 0, size <= mostBytes, let made = facts.contentModificationDate,
        made > newest?.made ?? .distantPast
      {
        newest = (file, made)
      }
    }
    return newest
  }

  /// Read small enough for a card. Nil when it isn't a picture after all, or is half written.
  @concurrent static func read(_ file: URL, made: Date) async -> ProjectPicture? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1_600,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    let data = NSMutableData()
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), image.height > 0,
      let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(target, image, nil)
    guard CGImageDestinationFinalize(target) else { return nil }
    return ProjectPicture(
      name: DataWords.plain(file.lastPathComponent, 60), data: data as Data,
      shape: Double(image.width) / Double(image.height), made: made)
  }
}
