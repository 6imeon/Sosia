import Brain
import Foundation
import Security
import WidgetFacts
import os

/// A connection's API key, in the Keychain (docs/research/claude-api-brain.md §9). A generic password, read
/// for each request and never kept longer, never logged, never written to a file or the environment.
///
/// It uses the login keychain: the data protection keychain needs a signing entitlement that Sosia's local
/// certificate can't carry (plan 09). The login keychain ignores "when unlocked, this device only": it is locked
/// while the Mac is, and it isn't synced, but a backup carries it.
nonisolated struct APIKeyStore: Sendable {
  /// The key of one connection: each has an entry of its own. The label is only written by a save, and `labelled`
  /// gives the name of one the owner added, which isn't known here.
  static func store(for id: ConnectionID) -> APIKeyStore {
    APIKeyStore(service: "app.sosia.\(id.rawValue)", label: "Sosia: API key")
  }

  /// The owner's own key for a kind of widget (plan 59).
  static func widget(_ kind: WidgetKind) -> APIKeyStore {
    APIKeyStore(service: "app.sosia.widget.\(kind.rawValue)", label: "Sosia: \(kind.title) key")
  }

  /// An address of the owner's own for a source of news, by its id (plan 114): it can say what they read.
  static func news(_ source: String) -> APIKeyStore {
    APIKeyStore(service: "app.sosia.news.\(source)", label: "Sosia: news address")
  }

  func labelled(_ name: String) -> APIKeyStore {
    APIKeyStore(service: service, account: account, label: "Sosia: \(name)")
  }

  let service: String
  let account: String
  /// The entry's name in Keychain Access.
  let label: String

  init(service: String, account: String = "default", label: String = "Sosia: API key") {
    self.service = service
    self.account = account
    self.label = label
  }

  struct Failure: Error, Equatable {
    var status: OSStatus
  }

  private static let log = Logger(subsystem: "app.sosia", category: "api-key")

  private var query: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
  }

  /// The key, or nil when none is saved or it can't be read.
  func read() -> String? { (try? readIfAny()) ?? nil }

  /// The key, or nil when none is saved. Throws when there may be one, as with a locked keychain.
  func readIfAny() throws(Failure) -> String? {
    var query = self.query
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else {
      if status == errSecItemNotFound { return nil }
      Self.log.error("reading the key failed: \(status)")
      throw Failure(status: status)
    }
    return String(data: data, encoding: .utf8)
  }

  /// Whether a key is saved, without reading it.
  var hasKey: Bool {
    SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
  }

  /// Saves the key, replacing any saved before. Spaces and line ends around it are dropped.
  func save(_ key: String) throws(Failure) {
    guard let trimmed = Self.cleaned(key) else { throw Failure(status: errSecParam) }
    try save(text: trimmed)
  }

  /// Saves any text as it is, spaces and all: a connector's secret (plan 74).
  func save(text trimmed: String) throws(Failure) {
    // Replaced in place, so a failed save keeps the old key.
    let data = Data(trimmed.utf8)
    let updated = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
    if updated == errSecSuccess { return }
    guard updated == errSecItemNotFound else {
      Self.log.error("replacing the key failed: \(updated)")
      throw Failure(status: updated)
    }
    var add = query
    add[kSecValueData] = data
    add[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    add[kSecAttrLabel] = label
    let status = SecItemAdd(add as CFDictionary, nil)
    guard status == errSecSuccess else {
      Self.log.error("saving the key failed: \(status)")
      throw Failure(status: status)
    }
  }

  func remove() throws(Failure) {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      Self.log.error("removing the key failed: \(status)")
      throw Failure(status: status)
    }
  }

  /// The key as typed or pasted, trimmed; nil if it can't be a key (empty, too long, or with spaces inside).
  static func cleaned(_ key: String) -> String? {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= 512, !trimmed.contains(where: { $0.isWhitespace || $0.isNewline })
    else { return nil }
    return trimmed
  }
}
