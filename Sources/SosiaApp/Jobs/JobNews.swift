/// News of a background task for the owner (plan 38): it finished, failed, or needs them. Pure, so it is tested.
nonisolated struct JobNews: Sendable, Equatable {
  enum Kind: Sendable, Equatable {
    case done, failed, needsYou
    /// A standing order's words, in `title`; `step` is the file that came (plan 75).
    case order
    /// Somebody messaged the owner (plan 81): who and where in `title`, and what they wrote in `tell`.
    case message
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
  /// What came of it, in words to say to the owner.
  let tell: String?

  init(_ order: OrderNews) {
    if let message = order.message {
      self.init(
        id: 0, name: message.from, title: message.title,
        app: message.app, kind: .message, step: nil, question: nil, tell: message.text)
      return
    }
    let late = order.wasDue.map { ", due \(SosiaToolHost.said(($0, false)))" } ?? ""
    self.init(
      id: 0, name: "", title: order.say + late, app: "", kind: .order, step: order.file, question: nil)
  }

  init(
    id: Int, name: String, title: String, app: String, kind: Kind, step: String?, question: String?, tell: String? = nil
  ) {
    (self.id, self.name, self.title, self.app, self.kind) = (id, name, title, app, kind)
    (self.step, self.question, self.tell) = (step, question, tell)
  }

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
        question: kind == .needsYou ? job.question : nil, tell: job.tell)
    }
  }
}
