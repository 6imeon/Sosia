import CoreGraphics
import Eyes
import Foundation
import ImageIO

/// What the room sees at each line of a live product (plan 111): taken while its steps are checked, shown beside the script,
/// and in front of people when a page doesn't come. Beside the script, on this Mac only, and gone with it.
nonisolated struct ShowPictures: Sendable {
  let folder: URL

  static let width = 1_440

  private var lightsFile: URL { folder.appending(path: "lights.json") }
  func file(_ sight: String) -> URL { folder.appending(path: "\(sight).jpg") }

  /// `lit`: what was lit, by its words, and where in the picture, each from 0 to 1.
  func keep(_ image: CGImage, _ sight: String, lit: (on: String, area: CGRect)?) {
    let share = min(1, CGFloat(Self.width) / CGFloat(max(image.width, 1)))
    let size = CGSize(width: CGFloat(image.width) * share, height: CGFloat(image.height) * share)
    guard !sight.isEmpty, let small = ImageEncoder.scaled(image, to: size),
      let data = ImageEncoder.jpeg(small, quality: 0.8)
    else { return }
    let files = FileManager.default
    try? files.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard (try? data.write(to: file(sight), options: .atomic)) != nil else { return }
    try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(sight).path)
    guard let lit else { return }
    var all = lights
    let area = lit.area
    all[sight, default: [:]][lit.on] = [area.minX, area.minY, area.width, area.height].map(Double.init)
    guard let words = try? JSONEncoder().encode(all) else { return }
    try? words.write(to: lightsFile, options: .atomic)
    try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: lightsFile.path)
  }

  /// By picture, then by what is lit.
  var lights: [String: [String: [Double]]] {
    (try? Data(contentsOf: lightsFile)).flatMap {
      try? JSONDecoder().decode([String: [String: [Double]]].self, from: $0)
    }
      ?? [:]
  }

  func light(_ on: String, in sight: String) -> [Double]? {
    lights[sight]?[on].flatMap { $0.count == 4 ? $0 : nil }
  }

  func picture(_ sight: String) -> CGImage? {
    guard !sight.isEmpty, let source = CGImageSourceCreateWithURL(file(sight) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  /// After a whole check: what no line shows any more goes.
  func keepOnly(_ sights: Set<String>) {
    let files = FileManager.default
    for file in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    where file.pathExtension == "jpg" && !sights.contains(file.deletingPathExtension().lastPathComponent) {
      try? files.removeItem(at: file)
    }
  }
}
