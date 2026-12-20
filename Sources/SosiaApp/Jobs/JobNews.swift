/// News of a background task for the owner (plan 38): it finished, failed, or needs them. Pure, so it is tested.
nonisolated struct JobNews: Sendable, Equatable {
  enum Kind: Sendable, Equatable {
    case done, failed, needsYou
  }

  let id: Int
  let name: String
  let title: String
  let app: String
  let kind: Kind
  /// How it ended, or what it was doing.
  let step: String?
  /// What it asks the owner, when it needs them.
  let question: String?

  /// The news in one change of the board: a card that became done or failed, or that needs the owner with a new
  /// question.
  static func between(before: [Job], after: [Job]) -> [JobNews] {
    after.compactMap { job in
      let old = before.first { $0.id == job.id }
      let kind: Kind
      switch job.state {
      case .done where old?.state != .done: kind = .done
      case .failed where old?.state != .failed: kind = .failed
      case .needsYou where old?.state != .needsYou || old?.question != job.question: kind = .needsYou
      default: return nil
      }
      return JobNews(
        id: job.id, name: job.name, title: job.title, app: job.app, kind: kind, step: job.step,
        question: kind == .needsYou ? job.question : nil)
    }
  }
}
