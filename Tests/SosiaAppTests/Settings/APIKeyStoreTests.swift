import Brain
import Foundation
import Testing

@testable import SosiaApp

/// Uses a test-only service in the login keychain, removed after each test. Never touches Sosia's real key.
@Suite(.serialized)
struct APIKeyStoreTests {
  private let store = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")

  @Test func aSavedKeyReadsBackAndRemoves() throws {
    defer { try? store.remove() }
    #expect(store.read() == nil)
    #expect(!store.hasKey)
    try store.save("  test-key-one\n")
    #expect(store.read() == "test-key-one")
    #expect(store.hasKey)
    try store.save("test-key-two")
    #expect(store.read() == "test-key-two")
    // A save that fails keeps the key saved before.
    #expect(throws: APIKeyStore.Failure.self) { try store.save("two words") }
    #expect(store.read() == "test-key-two")
    try store.remove()
    #expect(store.read() == nil)
    #expect(!store.hasKey)
    // Removing again is fine.
    try store.remove()
  }

  @Test func somethingThatCantBeAKeyIsNotSaved() {
    defer { try? store.remove() }
    for bad in ["", "   ", "two words", String(repeating: "k", count: 600)] {
      #expect(throws: APIKeyStore.Failure.self) { try store.save(bad) }
    }
    #expect(!store.hasKey)
  }

  /// Claude's key stays where it was saved before plan 47.
  @Test func eachConnectionHasItsOwnEntry() {
    let store = APIKeyStore.store(for: .claudeAPI)
    #expect(store.service == "app.sosia.claude-api")
    #expect(store.account == "default")
    #expect(store.labelled("Claude, with an API key").label == "Sosia: Claude, with an API key")
  }
}
