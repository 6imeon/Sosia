import Overlay
import Synchronization

/// The notes on screen, and the ones the owner closed since the last turn (plan 24). The overlay writes it on the
/// main actor; the tool host reads it at each new turn, from any thread.
nonisolated final class NotesShown: Sendable {
  private struct State {
    var shown: [ShownNote] = []
    var closed: [Int] = []
  }

  private let state = Mutex(State())

  /// Characters of each note's words in the turn's note.
  static let snippet = 40

  func set(_ notes: [ShownNote]) { state.withLock { $0.shown = notes } }

  /// The owner closed this note.
  func closed(_ id: Int) { state.withLock { $0.closed.append(id) } }

  /// The session ended: nothing is on screen, and nothing closed is left to tell.
  func clear() { state.withLock { $0 = State() } }

  /// The turn's line about notes, after which the closed ones are forgotten. Nil with nothing to say.
  func turnLine() -> String? {
    let (shown, closed) = state.withLock { state in
      defer { state.closed = [] }
      return (state.shown, state.closed)
    }
    var parts: [String] = []
    if !shown.isEmpty {
      let list = shown.map { note in
        var words = note.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        if words.count > Self.snippet { words = words.prefix(Self.snippet - 1) + "…" }
        return MarkTag.word(note.id) + (note.name.map { " (\($0))" } ?? "") + " “\(words)”"
      }
      parts.append("Notes on screen: " + list.joined(separator: ", ") + ".")
    }
    if !closed.isEmpty {
      parts.append("The user closed " + closed.map(MarkTag.word).joined(separator: ", ") + ".")
    }
    guard !shown.isEmpty else { return parts.isEmpty ? nil : parts.joined(separator: " ") }
    parts.append("Remove notes the new request makes stale with change_marks; keep the ones still useful.")
    return parts.joined(separator: " ")
  }
}
