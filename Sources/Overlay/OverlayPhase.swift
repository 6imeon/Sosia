/// What the assistant is doing, as shown on the overlay (SPEC §10: one word and one motion per state).
public enum OverlayPhase: String, Sendable, CaseIterable {
  case idle
  case listening
  case hearing
  case working
  case speaking
  case waiting

  /// The word shown on the island.
  public var word: String {
    switch self {
    case .idle: ""
    case .listening: "Listening"
    case .hearing: "Hearing you"
    case .working: "Working"
    case .speaking: "Speaking"
    case .waiting: "Waiting for you"
    }
  }
}
