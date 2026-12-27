import Foundation

/// What an agent's own card shows besides its name and its line (plan 87): whose it is, for how long, and how far.
public struct AgentFace: Sendable, Equatable {
  public var mark: WidgetCard.AgentMark
  /// The app it is in, for a session that isn't Sosia's.
  public var place: String?
  public var began: Date?
  public var ended: Date?
  public var done: Int
  /// How many steps the agent listed; none until it has.
  public var steps: Int
  /// How many tokens it has used; none until the agent says.
  public var tokens: Int
  public var latest: Latest?

  public init(
    mark: WidgetCard.AgentMark, place: String? = nil, began: Date? = nil, ended: Date? = nil, done: Int = 0,
    steps: Int = 0, tokens: Int = 0, latest: Latest? = nil
  ) {
    (self.mark, self.place, self.began) = (mark, place, began)
    (self.ended, self.done, self.steps) = (ended, done, steps)
    (self.tokens, self.latest) = (tokens, latest)
  }

  /// What it did last, so that a long step doesn't look like none (plan 93).
  public struct Latest: Sendable, Equatable {
    /// "Writing TideModel.swift", and "Wrote TideModel.swift".
    public var doing: String
    public var did: String
    public var began: Date
    /// Nil while it does it.
    public var ended: Date?

    public init(doing: String, did: String, began: Date, ended: Date? = nil) {
      (self.doing, self.did, self.began, self.ended) = (doing, did, began, ended)
    }

    /// "Running a command, 40 sec", then "Ran a command 2 min ago".
    public func words(_ now: Date) -> String {
      let (what, time) = parts(now)
      return what + time
    }

    /// What, and for how long or how long ago: a card cuts the first short and never the second.
    public func parts(_ now: Date) -> (what: String, time: String) {
      let seconds = now.timeIntervalSince(ended ?? began)
      let time = seconds < 60 ? "\(Int(max(0, seconds)) / 10 * 10) sec" : AgentFace.length(seconds)
      guard ended != nil else { return (doing, seconds < 10 ? "" : ", \(time)") }
      // Its comma goes with the time, so that a card can't cut it off.
      let (what, comma) = did.hasSuffix(",") ? (String(did.dropLast()), ",") : (did, "")
      return (what, seconds < 10 ? "\(comma) just now" : "\(comma) \(time) ago")
    }
  }

  /// "Claude Code, 12 min, 212k tokens".
  public func small(_ now: Date) -> String {
    let time = began.map { Self.length((ended ?? now).timeIntervalSince($0)) }
    return [mark.name, place.map { "in \($0)" }, time, used].compactMap { $0 }.joined(separator: ", ")
  }

  /// "850 tokens", "212k tokens", "1.4m tokens".
  public var used: String? {
    switch tokens {
    case ..<1: nil
    case ..<1_000: "\(tokens) tokens"
    // Rounded down, so it never says a thousand thousands.
    case ..<1_000_000: "\(tokens / 1_000)k tokens"
    default: "\(tokens / 1_000_000).\(tokens % 1_000_000 / 100_000)m tokens"
    }
  }

  /// "under a minute", "12 min", "1 hr 5 min", "2 days".
  public static func length(_ seconds: TimeInterval) -> String {
    let minutes = Int(max(0, seconds) / 60)
    switch minutes {
    case 0: return "under a minute"
    case 1..<60: return "\(minutes) min"
    case (48 * 60)...: return "\(minutes / (24 * 60)) days"
    default: return "\(minutes / 60) hr" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }
  }
}
