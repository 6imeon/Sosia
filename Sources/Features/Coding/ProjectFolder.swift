import Foundation
import Hands
import Synchronization

/// Where new projects go: the owner's choice in Settings, or the folder macOS has an icon for. Read at each start.
nonisolated final class ProjectHome: Sendable {
  static let standard = URL.homeDirectory.appending(path: "Developer", directoryHint: .isDirectory)
  private let place: Mutex<URL>

  init(_ saved: String? = nil) { place = Mutex(Self.url(saved)) }

  var current: URL { place.withLock { $0 } }
  func set(_ saved: String?) { place.withLock { $0 = Self.url(saved) } }

  static func url(_ saved: String?) -> URL { saved.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? standard }
}

/// Where a new project goes: a folder that wasn't there before (plan 87). The agent skips its own "do you trust this
/// folder?" when it is run this way, so it is only run in one Sosia made, or one the owner's click trusts (plan 89).
nonisolated enum ProjectFolder {
  static let nameLimit = 50

  struct Failure: Error, Equatable { var words: String }

  /// A name that is safe as a folder's: letters, digits, spaces and a little more. Nil when nothing is left of it.
  static func name(_ given: String) -> String? {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_.'’&+"))
    let kept = String(String.UnicodeScalarView(given.unicodeScalars.map { allowed.contains($0) ? $0 : " " }))
    let words = kept.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    let trimmed = String(words.prefix(nameLimit)).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// The folder's place: `name`, or the first of "name 2", "name 3" that nothing is at.
  static func place(_ name: String, in home: URL, isTaken: (URL) -> Bool = isTaken) -> URL {
    var place = home.appending(path: name, directoryHint: .isDirectory)
    var number = 2
    while isTaken(place) {
      place = home.appending(path: "\(name) \(number)", directoryHint: .isDirectory)
      number += 1
    }
    return place
  }

  /// Something is there, even a link that leads nowhere.
  static func isTaken(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }

  /// Makes the folder, and fails when something is there by now.
  static func make(_ folder: URL) throws(Failure) {
    let files = FileManager.default
    do {
      try files.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
      try files.createDirectory(at: folder, withIntermediateDirectories: false)
    } catch { throw Failure(words: "the folder \(shown(folder)) couldn't be made") }
  }

  /// The disk's own number for the folder: another one at the same place later has another. Nil when nothing is there.
  static func number(_ folder: URL) -> Int? {
    (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.systemFileNumber] as? Int
  }

  /// The folders right inside `home`, by name: no links, nothing hidden, and no name that could show as another.
  static func all(in home: URL) -> [(folder: URL, changed: Date?)] {
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey]
    let found = try? FileManager.default.contentsOfDirectory(
      at: home, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    return (found ?? []).compactMap { url in
      let facts = try? url.resourceValues(forKeys: keys)
      guard facts?.isDirectory == true, facts?.isSymbolicLink != true, facts?.isPackage != true,
        !Scripts.hasHidden(url.lastPathComponent), !url.lastPathComponent.contains(where: \.isNewline)
      else { return nil }
      return (url, facts?.contentModificationDate)
    }.sorted { $0.folder.lastPathComponent < $1.folder.lastPathComponent }
  }

  /// "~/Developer/Tide".
  static func shown(_ folder: URL) -> String {
    (folder.standardizedFileURL.path as NSString).abbreviatingWithTildeInPath
  }

  /// What a click on "Try it for me" opens: the app or the page nearest the top of the folder, the newest of those. Nil when
  /// there is neither. Links aren't followed, so it is always something in the folder.
  static func built(in folder: URL, depth: Int = 6) -> URL? {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey]
    var apps: [(url: URL, level: Int, changed: Date)] = []
    var next = [(folder, 0)]
    while let (place, level) = next.popLast() {
      let all = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: Array(keys))) ?? []
      for url in all {
        let facts = try? url.resourceValues(forKeys: keys)
        guard facts?.isSymbolicLink != true, facts?.isDirectory == true else { continue }
        if url.pathExtension == "app" {
          apps.append((url, level, facts?.contentModificationDate ?? .distantPast))
        } else if level < depth, !["node_modules", ".git", "Pods"].contains(url.lastPathComponent) {
          next.append((url, level + 1))
        }
      }
    }
    if let app = apps.min(by: { ($0.level, $1.changed) < ($1.level, $0.changed) }) { return app.url }
    let page = folder.appending(path: "index.html")
    return (try? page.resourceValues(forKeys: keys))?.isSymbolicLink == false ? page : nil
  }
}
