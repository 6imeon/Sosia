import Brain
import Foundation

/// What the owner's coding agents are doing: the `agents` tool (plans 87, 88 and 91).
nonisolated extension SosiaToolHost {
  /// The owner's sessions with their coding agents, with Sosia's own tasks. It looks only.
  func agents(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: a task can't see the user's other sessions") }
    let tasks = parts.jobs.current.line.map { "\nSosia's own. \($0)" } ?? ""
    let answers = await AgentDesk.read(parts.agents)
    var all: [AgentSession] = []
    var said: [String] = []
    var unreadable = 0
    let now = Date.now
    for (agent, answer) in answers {
      switch answer {
      case .notInstalled: said.append("\(agent.name) isn't on this Mac.")
      case .unreadable(let version):
        unreadable += 1
        said.append(
          "Sosia can't read this version of \(agent.name)\(version.map { " (\($0))" } ?? ""). Say so; don't guess.")
      case .sessions(let sessions):
        all += sessions
        let which = agent.listed
        guard !sessions.isEmpty else {
          said.append("\(agent.name): no sessions of the user's own \(which).")
          continue
        }
        let more = sessions.count > Self.agentLimit ? "\n…and \(sessions.count - Self.agentLimit) more" : ""
        said.append(
          "\(agent.name), \(sessions.count) \(which):\n"
            + sessions.prefix(Self.agentLimit).map { $0.line(now: now) }.joined(separator: "\n") + more)
      }
    }
    if unreadable > 0, unreadable == answers.count {
      return .error("failed: " + said.joined(separator: "\n") + tasks)
    }
    // A job handed over may be all there is.
    let card = await parts.screen.agents(all) ? "\nA card shows them all: say what matters, not the list." : ""
    let words = said.isEmpty ? "No coding agent is on this Mac." : said.joined(separator: "\n")
    guard !all.isEmpty else { return .text("done. " + words + tasks + card) }
    // The card has the sessions as the programs gave them. The model has the same few facts, as data.
    return came(words + tasks, from: "the user's coding agents", note: card)
  }

  static let agentLimit = 20
}

nonisolated extension Job {
  /// This task's row on the agents' card.
  var agentRow: AgentCards.Own {
    let asks = state == .needsYou
    if let work {
      let line = asks ? "Asks you" : work.count ?? (state.words.prefix(1).uppercased() + state.words.dropFirst())
      return AgentCards.Own(id: id, name: title, line: line, asks: asks, app: "its folder", mark: work.agent.mark)
    }
    return AgentCards.Own(
      id: id, name: title, line: asks ? "Sosia asks you" : "Sosia, \(step ?? state.words)", asks: asks, app: app)
  }
}
