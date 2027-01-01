import Synchronization

/// How Sosia replies: spoken, or shown on the screen without a voice, as Skydive's are (docs/plan/19-text-replies.md;
/// research text-replies.md §4).
nonisolated enum ReplyMode: String, CaseIterable, Codable, Sendable {
  case spoken
  case onScreen = "on_screen"

  var name: String {
    switch self {
    case .spoken: "Spoken"
    case .onScreen: "On screen"
    }
  }

  /// The note on each turn, so the model writes for how its words reach the user.
  var note: String {
    switch self {
    case .spoken: TalkWords.voiceNote
    case .onScreen: TalkWords.screenNote
    }
  }

  /// What the `replies` tool tells the model.
  var toolResult: String {
    switch self {
    case .spoken: "ok: from now on your replies are spoken"
    case .onScreen: "ok: from now on your replies are shown on screen, not spoken"
    }
  }

  /// The island's step while the tool runs.
  var stepSummary: String {
    switch self {
    case .spoken: "Talking again"
    case .onScreen: "Going quiet"
    }
  }

  /// How long a message shown on screen stays once it is complete, so it can be read: 4 s and 60 ms a character, at
  /// most 30 s (research §4; plan 56 raised it from 15 s with the length a reply can have).
  static func readingTime(_ text: String) -> Duration {
    min(.seconds(4) + .milliseconds(60 * text.count), .seconds(30))
  }
}

/// The reply mode now, shared by the conversation (the voice, the note on screen, the note) and the `replies` tool.
/// The tool's change is saved to the settings; a change in the settings window applies from the next wake.
nonisolated final class ReplyModeSetting: Sendable {
  private struct State {
    var mode: ReplyMode
    /// The owner typed their last words (plan 69): the answer is shown, whatever the mode.
    var typed = false
    /// A video is followed (plan 119): Sosia says nothing over it, whatever the mode.
    var hushed = false
    var now: ReplyMode { typed || hushed ? .onScreen : mode }
  }
  private let mode: Mutex<State>
  /// Saves the mode the user asked for (named like `PaceSetting.shown`: what is done with each change).
  private let saved: @Sendable (ReplyMode) -> Void
  /// Told what is so now, when typing changes it.
  private let shown: @Sendable (ReplyMode) -> Void

  init(
    _ mode: ReplyMode = .spoken, saved: @escaping @Sendable (ReplyMode) -> Void = { _ in },
    shown: @escaping @Sendable (ReplyMode) -> Void = { _ in }
  ) {
    self.mode = Mutex(State(mode: mode))
    self.shown = shown
    self.saved = saved
  }

  var current: ReplyMode { mode.withLock(\.now) }

  /// The owner typed this turn, or spoke it: a typed question gets a written answer, and speech goes back to the mode.
  func answer(typed: Bool) {
    let now = mode.withLock { state -> ReplyMode? in
      guard state.typed != typed else { return nil }
      state.typed = typed
      return state.now
    }
    if let now { shown(now) }
  }

  /// Nothing is said aloud until this is taken back.
  func hush(_ on: Bool) {
    let now = mode.withLock { state -> ReplyMode? in
      guard state.hushed != on else { return nil }
      state.hushed = on
      return state.now
    }
    if let now { shown(now) }
  }

  /// The user asked for a mode: it applies from the next words, and is saved even if this session already had it,
  /// since the settings window may have saved another meanwhile.
  func set(_ new: ReplyMode) {
    mode.withLock { $0 = State(mode: new, hushed: $0.hushed) }
    saved(new)
  }

  /// Back to the saved mode, on wake, without saving it again.
  func reset(to new: ReplyMode) {
    mode.withLock { $0 = State(mode: new) }
  }
}
