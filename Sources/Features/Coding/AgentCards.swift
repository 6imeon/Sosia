import Foundation
import WidgetFacts

/// The card that shows what is at work for the owner: their sessions with a coding agent, and Sosia's own tasks (plan
/// 87). It looks again every few seconds while it is up, and at nothing once it has gone.
final class AgentCards {
  struct Screen {
    var start: () -> Int
    /// False when the card has gone.
    var show: (Int, WidgetCard) -> Bool
    var close: (Int) -> Void
  }

  /// One of Sosia's own tasks.
  struct Own: Equatable {
    var id: Int
    var name: String
    var line: String
    var asks: Bool
    /// What a click opens.
    var app: String
    /// Set for a job handed over: it is the agent's work.
    var mark: WidgetCard.AgentMark?
  }

  /// What a click on a row opens.
  enum Target: Equatable {
    case session(AgentSession)
    case own(Int)
  }

  private struct Card {
    var id: Int
    var agents: WidgetCard.Agents
    /// The rows' order when it came, so none moves from under the pointer.
    var order: [String]
    var targets: [String: Target]
    var work: Task<Void, Never>?
  }

  static let every: Duration = .seconds(4)
  /// One the owner has moved stays up, but not for ever: each look starts a program.
  static let longest: Duration = .seconds(600)
  /// The most rows. The rest are counted.
  static let most = 8

  private let screen: Screen
  private let desk: AgentDesk
  private let own: () -> [Own]
  private let open: (Target) -> Void
  private let every: Duration
  private var card: Card?

  init(
    screen: Screen, desk: AgentDesk, own: @escaping () -> [Own], open: @escaping (Target) -> Void,
    every: Duration = AgentCards.every
  ) {
    (self.screen, self.desk, self.own, self.open, self.every) = (screen, desk, own, open, every)
  }

  /// Shows them, in place of a card already up. False when it couldn't be shown.
  func show(_ sessions: [AgentSession]) -> Bool {
    if let old = card { screen.close(old.id) }
    let (agents, targets, order) = Self.rows(sessions, own(), order: [])
    guard !agents.rows.isEmpty else { return false }
    let id = screen.start()
    card = Card(id: id, agents: agents, order: order, targets: targets)
    guard screen.show(id, Self.card(agents)) else {
      closed(id)
      return false
    }
    card?.work = Task { [weak self, every] in
      let end = ContinuousClock.now + Self.longest
      while ContinuousClock.now < end {
        guard (try? await Task.sleep(for: every)) != nil, let desk = self?.desk else { return }
        let answer = await desk.sessions()
        guard !Task.isCancelled, let self else { return }
        // One bad answer isn't news: what is up stays.
        if case .sessions(let sessions) = answer { news(sessions, for: id) }
      }
      self?.screen.close(id)
    }
    return true
  }

  func clicked(_ id: Int, _ row: String) {
    if let card, card.id == id, let target = card.targets[row] { open(target) }
  }

  /// The card has gone.
  func closed(_ id: Int) {
    guard card?.id == id else { return }
    card?.work?.cancel()
    card = nil
  }

  private func news(_ sessions: [AgentSession], for id: Int) {
    guard let old = card, old.id == id else { return }
    let (agents, targets, order) = Self.rows(sessions, own(), order: old.order)
    guard !agents.rows.isEmpty else { return screen.close(id) }
    card?.agents = agents
    card?.targets = targets
    card?.order = order
    if agents != old.agents { _ = screen.show(id, Self.card(agents)) }
  }

  private static func card(_ agents: WidgetCard.Agents) -> WidgetCard {
    let waiting = agents.rows.count(where: \.asks)
    return WidgetCard(
      "", blocks: [.agents(agents)],
      spoken: "\(agents.rows.count) sessions and tasks" + (waiting > 0 ? ", \(waiting) waiting for you" : ""))
  }

  /// The rows: those already up in their `order`, then the rest, whoever waits for the owner first.
  static func rows(_ sessions: [AgentSession], _ own: [Own], order: [String]) -> (
    WidgetCard.Agents, [String: Target], [String]
  ) {
    let theirs = sessions.map { session in
      (
        WidgetCard.Agent(
          id: session.id, name: session.name, line: session.cardLine, asks: session.asks, mark: session.agent.mark,
          opens: session.opens), Target.session(session)
      )
    }
    let ours = own.map { task in
      (
        WidgetCard.Agent(
          id: "own \(task.id)", name: task.name, line: task.line, asks: task.asks, mark: task.mark, opens: task.app),
        Target.own(task.id)
      )
    }
    let all = theirs + ours
    let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let sorted = all.enumerated().sorted { one, two in
      let rank = { (item: (offset: Int, element: (WidgetCard.Agent, Target))) in
        let agent = item.element.0
        return (place[agent.id] ?? order.count, agent.asks ? 0 : 1, item.offset)
      }
      return rank(one) < rank(two)
    }.map(\.element)
    return (
      WidgetCard.Agents(sorted.prefix(most).map(\.0), more: max(0, sorted.count - most)),
      Dictionary(sorted.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first }), sorted.map(\.0.id)
    )
  }
}
