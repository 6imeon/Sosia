import Hands
import Overlay
import Safety

/// What Sosia asks after Esc twice or Stop, while jobs handed over are at work (plan 104).
enum StopQuestion {
  /// Nil when there is nothing to ask about.
  static func card(for jobs: [Job]) -> ConfirmCard? {
    guard let first = jobs.first else { return nil }
    let isOne = jobs.count == 1
    let who = isOne ? first.app : jobs.count == 2 ? "both jobs" : "all \(jobs.count) jobs"
    return ConfirmCard(
      summary: "Stop \(who) too? What \(isOne ? "it has" : "they have") made stays, and you can carry on later.",
      facts: jobs.map { AskedFact(isOne ? "At work on" : $0.app, $0.title) },
      button: isOne ? "Stop it" : "Stop them", cancel: "Keep working", frame: nil)
  }
}
