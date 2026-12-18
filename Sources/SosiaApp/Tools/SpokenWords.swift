import Synchronization

/// Everything the user has said this session, kept for the provenance rule (docs/research/eyes-hands-safety.md
/// §7.2): text on screen that the user never said makes a step ask first. Holds what was said: never log it.
nonisolated final class SpokenWords: Sendable {
  private let words = Mutex("")

  func add(_ text: String) {
    words.withLock { $0 = $0.isEmpty ? text : $0 + "\n" + text }
  }

  func clear() { words.withLock { $0 = "" } }

  var all: String { words.withLock { $0 } }
}
