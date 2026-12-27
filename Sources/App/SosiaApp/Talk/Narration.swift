/// What became of a sentence that goes with a drawing (plan 99).
nonisolated enum Told: Sendable, Equatable {
  /// It is being heard, or is on the screen: draw now.
  case begun
  /// The owner spoke meanwhile, and the model has their words: they come first.
  case spokenOver
  /// The turn is over.
  case over
}

/// What the brain says between a reply's tool calls (plan 12). Words before the first tool are said at once,
/// while it runs (SPEC §9.5). After a tool, words are held: the next tool drops them, as talk about the steps,
/// which the island already shows; the reply's end lets them through, and so does passing `limit`, which makes
/// them an answer rather than talk between steps. Holds what the brain said: never log it.
nonisolated struct Narration: Equatable {
  /// One or two short sentences fit under it.
  static let limit = 160

  /// The words held since the last tool.
  private(set) var held = ""
  private var afterTool = false
  /// The next words start a new message, so they may need a space after what was said.
  private var spaceNeeded = false

  /// A tool starts: what was held is dropped, and the words after it are held.
  mutating func toolStarted() {
    held = ""
    afterTool = true
    spaceNeeded = true
  }

  /// The user spoke mid-task (plan 17): what the brain says next answers them, so it is said, not held. Talk held
  /// from before is dropped; the next tool starts holding again.
  mutating func steered() {
    held = ""
    afterTool = false
  }

  /// Sosia said words of its own, such as a progress line: the brain's next words need a space after them.
  mutating func sosiaSpoke() {
    spaceNeeded = true
  }

  /// The brain's next words, after `said`, the reply's words so far. Returns what to say now, or nil while they
  /// are held.
  mutating func words(_ text: String, after said: String) -> String? {
    var text = text
    if spaceNeeded {
      spaceNeeded = false
      if let last = said.last, !last.isWhitespace, let first = text.first, !first.isWhitespace { text = " " + text }
    }
    guard afterTool else { return text }
    held += text
    guard held.count > Self.limit else { return nil }
    afterTool = false
    return take()
  }

  /// The reply is over: what was held, for a reply that finished, and the hold ends.
  mutating func end() -> String {
    afterTool = false
    return take()
  }

  private mutating func take() -> String {
    defer { held = "" }
    return held
  }
}
