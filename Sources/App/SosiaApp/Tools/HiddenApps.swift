import Foundation
import Safety
import Synchronization

/// An app the owner told Sosia never to look at (plan 65).
nonisolated struct HiddenApp: Codable, Equatable, Sendable, Identifiable {
  /// Its bundle id.
  var id: String
  /// As Finder shows it, for the list in Settings.
  var name: String

  init(id: String, name: String) {
    self.id = id
    self.name = name
  }

  /// The app at `url`, or nil if it isn't one.
  init?(at url: URL) {
    guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty else { return nil }
    let shown = FileManager.default.displayName(atPath: url.path)
    self.init(id: id, name: shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown)
  }
}

/// The apps never read, captured or acted in, shared by Settings and every session's tools: password managers, and
/// the owner's own. A change is used at once.
nonisolated final class HiddenAppsSetting: Sendable {
  private let value: Mutex<Set<String>>

  init(_ apps: [HiddenApp] = []) { value = Mutex(Self.all(apps)) }

  /// The bundle ids.
  var current: Set<String> { value.withLock { $0 } }

  func set(_ apps: [HiddenApp]) { value.withLock { $0 = Self.all(apps) } }

  private static func all(_ apps: [HiddenApp]) -> Set<String> { Exclusions.all(adding: apps.map(\.id)) }
}
