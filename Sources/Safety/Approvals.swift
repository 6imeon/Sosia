// Which irreversible steps ask first (docs/plan/23-approval-choices.md; docs/research/approval-choices.md §3–4).
// The owner chooses a level per kind in Settings. Money, installs, permissions, the whole Mac, System Settings,
// opening files and links, screen steps and the provenance rule always ask; they have no kind. Approval itself is
// never by voice (SPEC §11): the owner's words only decide whether a step asks.

/// A kind of irreversible step that the owner can let through.
public enum ApprovalKind: String, CaseIterable, Codable, Sendable {
  case messages
  case posting
  case deleting
  case agreeing
  case closing
  case terminal
  /// Another app's AI asks to do something: a permission prompt a background task meets (plan 30).
  case otherAI

  /// The name in Settings.
  public var title: String {
    switch self {
    case .messages: "Sending messages and email"
    case .posting: "Posting and submitting forms"
    case .deleting: "Deleting and clearing"
    case .agreeing: "Agreeing and accepting"
    case .closing: "Quitting apps and signing out"
    case .terminal: "Terminal commands"
    case .otherAI: "Another app's AI asks to do something"
    }
  }

  /// Words and phrases in the owner's own request that ask for this kind of step (research §3), matched whole,
  /// with simple endings on the first word.
  public var requestWords: [String] {
    switch self {
    case .messages: ["send", "message", "text", "email", "reply", "respond", "dm", "forward"]
    case .posting: ["post", "publish", "tweet", "share", "comment", "submit", "upload", "reply", "send"]
    case .deleting:
      ["delete", "remove", "erase", "trash", "bin", "discard", "clear", "empty", "overwrite", "replace", "reset"]
    case .agreeing: ["confirm", "approve", "accept", "agree", "enable", "disable", "turn on", "turn off"]
    case .closing: ["quit", "close", "exit", "kill", "log out", "logout", "sign out", "force quit"]
    case .terminal: ["run", "execute", "command"]
    case .otherAI: ["allow", "approve", "accept", "go ahead", "let it"]
    }
  }

  /// The levels Settings offers. A terminal command can do anything, so it never goes without the owner's words;
  /// nor does another app's AI, which mostly asks to run commands (plan 30's review).
  public var levels: [ApprovalLevel] {
    self == .terminal || self == .otherAI ? [.alwaysAsk, .whenRisky] : ApprovalLevel.allCases
  }
}

/// How a kind of step is approved.
public enum ApprovalLevel: String, CaseIterable, Codable, Sendable {
  /// Waits for Return or a click, every time.
  case alwaysAsk
  /// Goes ahead when the owner's words in this turn or the one before ask for that kind of step; otherwise asks.
  case whenRisky
  /// Goes ahead. The steps that always ask still ask.
  case justDoIt

  public var title: String {
    switch self {
    case .alwaysAsk: "Always ask"
    case .whenRisky: "Ask when risky"
    case .justDoIt: "Just do it"
    }
  }
}

/// A level for each kind.
public struct Approvals: Sendable, Equatable, Codable {
  private var chosen: [ApprovalKind: ApprovalLevel]

  /// The defaults (research §4): posting, terminal commands and another app's AI always ask; the rest ask when risky.
  public static let standard = Approvals([
    .messages: .whenRisky, .posting: .alwaysAsk, .deleting: .whenRisky, .agreeing: .whenRisky,
    .closing: .whenRisky, .terminal: .alwaysAsk, .otherAI: .alwaysAsk,
  ])

  /// Every kind asks: the rules as they were before plan 23, for callers that don't know the owner's choice.
  public static let strict = Approvals([:])

  public init(_ levels: [ApprovalKind: ApprovalLevel]) {
    chosen = [:]
    for (kind, level) in levels { self[kind] = level }
  }

  /// The steps that ask whatever the levels say (SPEC §11), in the words Settings uses.
  public static let alwaysAsk = [
    "Paying and booking", "Installing", "Permissions", "System Settings", "Restarting or logging out of the Mac",
    "Opening files and links", "Anything the screen suggests", "Addresses or amounts you didn't say",
  ]

  /// A kind with no level asks. A level the kind doesn't offer becomes the nearest stricter one.
  public subscript(kind: ApprovalKind) -> ApprovalLevel {
    get { chosen[kind] ?? .alwaysAsk }
    set { chosen[kind] = kind.levels.contains(newValue) ? newValue : .whenRisky }
  }

  /// Equal when every kind has the same level, however it was set.
  public static func == (lhs: Approvals, rhs: Approvals) -> Bool {
    ApprovalKind.allCases.allSatisfy { lhs[$0] == rhs[$0] }
  }

  /// Whether a step of this kind goes ahead without asking. `words` is what the owner said in this turn and the one
  /// before.
  public func letsThrough(_ kind: ApprovalKind, words: String) -> Bool {
    switch self[kind] {
    case .alwaysAsk: false
    case .whenRisky: Self.asked(for: kind, in: words)
    case .justDoIt: true
    }
  }

  /// The kinds that may go without asking, with their levels, in the order Settings shows them.
  public var relaxed: [(ApprovalKind, ApprovalLevel)] {
    ApprovalKind.allCases.compactMap { kind in self[kind] == .alwaysAsk ? nil : (kind, self[kind]) }
  }

  // MARK: - The owner's words

  /// Whether the words ask for this kind of step: one of its words or phrases, whole, with an ending on the first
  /// word ("texting", "deleted", "quitting"). Two things stop a word counting:
  /// - a word just before it that makes it a thing, not a step: "open Messages", "my messages", "the last text";
  /// - a negation in the two words before it: "don't send it yet", "do not send".
  public static func asked(for kind: ApprovalKind, in words: String) -> Bool {
    let tokens = RiskRules.words(words)
    return tokens.indices.contains { index in
      counts(at: index, in: tokens) && kind.requestWords.contains { matches($0, at: index, in: tokens) }
    }
  }

  /// Words after which a request word names a thing, an app or a place.
  static let thingMarkers: Set<String> = [
    "open", "in", "into", "from", "my", "the", "this", "that", "these", "those", "your", "his", "her", "their",
    "our", "a", "an", "any", "some", "last", "latest", "new", "recent", "unread", "next", "previous",
  ]

  /// Words that turn a request round.
  static let negations: Set<String> = [
    "dont", "not", "never", "no", "without", "cant", "wont", "shouldnt", "didnt", "isnt",
  ]

  private static func counts(at index: Int, in tokens: [String]) -> Bool {
    if index > 0, thingMarkers.contains(tokens[index - 1]) { return false }
    return !tokens[max(0, index - 2)..<index].contains(where: negations.contains)
  }

  private static func matches(_ entry: String, at index: Int, in tokens: [String]) -> Bool {
    let parts = entry.split(separator: " ").map(String.init)
    guard let first = parts.first, forms(of: first).contains(tokens[index]), index + parts.count <= tokens.count
    else { return false }
    return Array(tokens[(index + 1)..<(index + parts.count)]) == Array(parts.dropFirst())
  }

  static func forms(of word: String) -> Set<String> {
    var forms: Set<String> = [word, word + "s", word + "es", word + "d", word + "ed", word + "ing"]
    if word.hasSuffix("e") {
      let stem = String(word.dropLast())
      forms.formUnion([stem + "ing", stem + "ed"])
    }
    if let last = word.last, !"aeiouwy".contains(last) {
      forms.formUnion([word + String(last) + "ing", word + String(last) + "ed"])
    }
    return forms
  }

  // MARK: - Saving

  // Saved as {"messages": "whenRisky", ...}. Unknown kinds and levels are skipped, so a newer build's choice
  // doesn't lose the rest; a missing kind takes its default.
  public init(from decoder: any Decoder) throws {
    let raw = try decoder.singleValueContainer().decode([String: String].self)
    self = .standard
    for (key, value) in raw {
      guard let kind = ApprovalKind(rawValue: key), let level = ApprovalLevel(rawValue: value) else { continue }
      self[kind] = level
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(
      Dictionary(uniqueKeysWithValues: ApprovalKind.allCases.map { ($0.rawValue, self[$0].rawValue) }))
  }
}
