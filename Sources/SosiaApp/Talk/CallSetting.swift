import Synchronization

/// What the owner calls Sosia, and whether it answers only when called by that name (plan 35). With `byName` on,
/// Sosia also listens for the name while asleep.
nonisolated struct Calling: Equatable, Sendable {
  var name: String = CallName.standard
  var byName = false

  /// The name to listen for: the standard one if the saved name isn't valid.
  var matcher: CallName { CallName(name) ?? .sosia }

  /// The lines for each turn's note, so the model knows its name and the option; nil when both are the defaults.
  var note: String? {
    var lines: [String] = []
    if matcher.name != CallName.standard {
      lines.append("The owner calls you \(matcher.name): that is your name.")
    }
    if byName {
      lines.append(
        "The owner turned on answering only when called by name: speech reaches you only when it has your name, answers your question or says stop, and Sosia wakes from sleep when it hears the name."
      )
    }
    return lines.isEmpty ? nil : lines.joined(separator: " ")
  }

  /// What the `call` tool tells the model.
  var toolResult: String {
    let name = matcher.name
    return byName
      ? "ok: your name is \(name); from now on you answer only when called by it, and Sosia wakes from sleep when it hears it"
      : "ok: your name is \(name); you answer everything the owner says"
  }

  /// Whether the owner's own words speak of when Sosia answers ("don't respond unless I mention you", "answer
  /// everything again"): only then may the model turn call by name on or off. On keeps the microphone on asleep.
  static func ownerSpokeOfAnswering(_ words: String) -> Bool {
    let said = Set(tokens(words))
    return !said.isDisjoint(with: answering) && !said.isDisjoint(with: when)
  }

  /// Whether the owner's own words give Sosia a name ("I'll call you Nova", "your name is Nova"): only then may the
  /// model rename it. The name itself must be in them too.
  static func ownerNamedYou(_ words: String) -> Bool {
    let said = " " + tokens(words).joined(separator: " ") + " "
    return naming.contains { said.contains(" \($0) ") }
  }

  private static let answering: Set<String> = [
    "answer", "answering", "respond", "responding", "reply", "replying", "listen", "listening",
  ]
  private static let when: Set<String> = [
    "name", "mention", "mentions", "mentioned", "call", "called", "everything", "everyone", "all", "again", "only",
    "unless",
  ]
  private static let naming = [
    "call you", "calling you", "your name", "name you", "named you", "be called", "you're called", "you are called",
  ]

  /// Lowercased words, apostrophes kept and made straight.
  private static func tokens(_ words: String) -> [String] {
    words.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
      .split { !$0.isLetter && $0 != "'" }.map(String.init)
  }
}

/// The name heard while Sosia slept (plan 35): what the owner said with it, and when they stopped speaking.
nonisolated struct NameCall: Equatable, Sendable {
  /// Their words with the name, for the first turn; nil for the name alone, or with only a greeting.
  let request: String?
  /// When they stopped speaking: the first turn's timing starts here.
  let speechEnd: ContinuousClock.Instant
}

/// The name and the option now, shared by the conversation (which turns reach the model, and which wake Sosia), the
/// `call` tool and the talk loop (whether the microphone listens while asleep). The tool's change is saved to the
/// settings; a change in the settings window comes in through `reset`.
nonisolated final class CallSetting: Sendable {
  private let state: Mutex<Calling>
  /// Saves what the owner asked for (named like `ReplyModeSetting.saved`). The microphone asleep reads `current`
  /// at each sleep.
  private let saved: @Sendable (Calling) -> Void

  init(_ calling: Calling = Calling(), saved: @escaping @Sendable (Calling) -> Void = { _ in }) {
    state = Mutex(calling)
    self.saved = saved
  }

  var current: Calling { state.withLock { $0 } }

  /// The owner asked for a change by voice: it applies from the next words, and is saved.
  @discardableResult
  func set(name: String? = nil, byName: Bool? = nil) -> Calling {
    let new = state.withLock { calling in
      if let name { calling.name = name }
      if let byName { calling.byName = byName }
      return calling
    }
    saved(new)
    return new
  }

  /// The settings window changed it: applies at once, without saving again.
  func reset(to calling: Calling) {
    state.withLock { $0 = calling }
  }
}
