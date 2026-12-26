import Brain
import Foundation
import WidgetFacts

/// What a coding agent is doing, and did last, in one run of a job (plan 93).
nonisolated struct AgentActs: Sendable, Equatable {
  private struct Open: Sendable, Equatable {
    var id: String
    var act: AgentAct
    var began: Date
  }

  private var open: [Open] = []
  private var last: AgentFace.Latest?

  mutating func does(_ id: String, _ act: AgentAct, at now: Date = .now) {
    if let index = open.firstIndex(where: { $0.id == id }) {
      open[index].act = act
    } else {
      open.append(Open(id: id, act: act, began: now))
    }
  }

  mutating func did(_ id: String, isDone: Bool, at now: Date = .now) {
    guard let index = open.firstIndex(where: { $0.id == id }) else { return }
    let one = open.remove(at: index)
    last = .init(doing: one.act.doing, did: isDone ? one.act.did : one.act.tried, began: one.began, ended: now)
  }

  /// The owner has answered. Until then it did nothing.
  mutating func goesOn(at now: Date = .now) {
    if !open.isEmpty { open[open.count - 1].began = now }
  }

  /// The newest it is still at; with none, what it ended last.
  var latest: AgentFace.Latest? {
    open.last.map { .init(doing: $0.act.doing, did: $0.act.did, began: $0.began) } ?? last
  }
}
