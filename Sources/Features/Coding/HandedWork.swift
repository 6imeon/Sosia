import Brain
import Foundation
import WidgetFacts

/// A job handed over to a coding agent, as the board keeps it beside the task's own facts (plan 87).
nonisolated struct HandedWork: Sendable, Equatable {
  var agent: CodeAgent
  var folder: URL
  /// The agent's own number for the conversation; until it has begun, one that means nothing to an agent that gives its own.
  var session: ConversationNumber
  /// When this run of it began; nil when Sosia doesn't know.
  var began: Date? = .now
  var ended: Date?
  /// The agent's list of steps. Empty until it has made one: nothing is made up in its place.
  var steps: [AgentStep] = []
  /// What it does in this run (plan 93).
  var acts = AgentActs()
  /// How many tokens it has used, as the agent counts them.
  var tokens = 0
  /// The agent has the conversation, so it can be carried on with. Until then a job starts afresh.
  var hasBegun = false
  /// Sosia made the folder, so it may keep versions there. False when it has no note of that (plan 89).
  var isMade = true
  /// There was work in the folder before this conversation.
  var hasEarlierWork = false
  /// False after Sosia quit: it keeps no steps. Codex tells its own again when it carries on, and its tokens. Claude Code
  /// tells neither whole, so for that there is no count from then on; Grok Build, OpenCode and Hermes tell their
  /// steps and not their tokens.
  var knowsSteps = true
  /// The owner asked for a commit in a project of their own, from an agent that can't make one: it has Sosia make them.
  var wantsCommit = false
  /// How many it has had made in this run.
  var commits = 0
  /// Where their repository stood before the agent changed anything. Nil when something of theirs there wasn't committed.
  var standing: String?
  /// The branch Sosia made for it, in a folder of its own (plan 90).
  var branch: String?
  /// The owner's latest words, while no conversation has had them: the one they were for had gone.
  var unsaid: String?
  /// What its card says instead of how it ended: that it can go on, or why it couldn't.
  var note: String?

  static let unfinished = "It isn’t finished. Carry on when you like."

  /// Sosia is to commit for it, at the owner's word.
  var commitsForOwner: Bool { wantsCommit && !isMade && !agent.commitsItself }

  var origin: ProjectOrigin { !isMade ? .owners : hasEarlierWork ? .earlier : .new }

  var done: Int { steps.count { $0.state == .done } }
  /// "4 of 7", once there is a list.
  var count: String? { steps.isEmpty ? nil : "\(done) of \(steps.count)" }

  /// The step it is on, as the agent says it.
  var doing: String? {
    let step = steps.last { $0.state == .doing } ?? steps.first { $0.state == .waiting }
    return step.map { $0.state == .doing ? $0.doing ?? $0.name : $0.name }
  }

  var shown: AgentFace {
    AgentFace(
      mark: agent.mark, began: began, ended: ended, done: done, steps: steps.count, tokens: tokens,
      latest: ended == nil ? acts.latest : nil)
  }
}

/// What a run of the agent needs.
nonisolated struct HandedStart: Sendable, Equatable {
  var agent: CodeAgent
  var session: ConversationNumber
  var name: String
  var words: String
  var folder: URL
  /// It carries on a conversation it had before.
  var isResumed: Bool
  var origin = ProjectOrigin.new
  /// Its list of steps so far; nil when Sosia no longer knows it.
  var steps: [AgentStep]? = []
  /// What it has used so far.
  var tokens = 0
}
