/// What the assistant is doing, as shown on the overlay (SPEC §10: one word and one motion per state).
public enum OverlayPhase: String, Sendable, CaseIterable {
  case idle
  case listening
  case hearing
  case working
  case speaking
  case waiting

  /// Sosia waits for the owner's step in a lesson.
  public nonisolated static let yourTurn = "Your turn"
  /// The same with the step, which loses its end at a word when the pill has no room for all of it (plan 118).
  public nonisolated static func yourTurn(for step: String) -> String {
    let step = step.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !step.isEmpty else { return yourTurn }
    let start = "\(yourTurn): "
    return start + IslandMetrics.cutAtWord(step, to: Tokens.Pill.ownersLimit - start.count)
  }
  /// Sosia's reply asked something, and it waits for the owner's words (plan 118).
  public nonisolated static let yourAnswer = "Waiting for your answer"

  /// The word shown on the island.
  public var word: String {
    switch self {
    case .idle: ""
    case .listening: "Listening"
    case .hearing: "Listening"
    case .working: "Working"
    case .speaking: "Speaking"
    case .waiting: "Waiting for you"
    }
  }
}
