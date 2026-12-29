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
  /// What it said of its work in this run, the last few (plan 102). In memory only.
  private(set) var notes: [AgentNote] = []
  /// How many tokens it has used, as the agent counts them.
  var tokens = 0
  /// The agent has the conversation, so it can be carried on with. Until then a job starts afresh.
  var hasBegun = false
  /// Sosia made the folder, so it may keep versions there. False when it has no note of that (plan 89).
  var isMade = true
  /// There was work in the folder before this conversation.
  var hasEarlierWork = false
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
  /// What the owner said yes to for when this run is finished (plan 103). In memory only.
  var goesNext: String?
  /// The same, on its way into another run. Stop takes it back.
  var isGoing: String?
  /// What it was sent in other words, the last few, for when it still isn't right (plan 105). In memory only.
  var sent: [InOtherWords] = []
  static let sentLimit = 8
  /// Those with a yes for when this run is finished: sent only once the next has begun.
  var sentNext: [InOtherWords] = []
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
      latest: ended == nil ? latest : nil)
  }

  /// What it is at, else the newer of what it said and what it did last.
  private var latest: AgentFace.Latest? {
    let act = acts.latest
    guard let note = notes.last, act.map({ ($0.ended ?? .distantFuture) <= note.at }) ?? true else { return act }
    return .init(doing: note.short, did: note.short + ",", began: note.at, ended: note.at)
  }

  mutating func says(_ words: String, at now: Date = .now) {
    guard !words.isEmpty else { return }
    notes = (notes + [AgentNote(words: words, at: now)]).suffix(AgentNote.most)
  }

  /// Another run begins.
  mutating func forgetsRun() { (acts, notes, commits) = (AgentActs(), [], 0) }
}

/// Something an agent said of its work on the way (plan 102): its own words, so data, and never logged.
nonisolated struct AgentNote: Sendable, Equatable {
  static let most = 5
  static let limit = 300
  /// On one line, and no longer than `limit`.
  var words: String
  var at: Date

  /// Its first sentence, for the card's small line.
  var short: String {
    // "Node.js" and "3.5" end no sentence.
    let first = words.firstRange(of: #/[.!?:](\s|$)/#).map { String(words[..<$0.lowerBound]) } ?? words
    return DataWords.plain(first.isEmpty ? words : first, 90)
  }

  /// "“Shaping the hills.” 2 min ago".
  func said(_ now: Date, limit: Int = limit) -> String {
    let seconds = now.timeIntervalSince(at)
    let ago = seconds < 60 ? "just now" : "\(AgentFace.length(seconds)) ago"
    return "“\(DataWords.plain(words, limit))” \(ago)"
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
  /// Its list of steps so far. Empty when it is done with them, or Sosia quit meanwhile: it keeps none.
  var steps: [AgentStep] = []
  /// What it has used so far.
  var tokens = 0

  /// The owner's words, and Sosia's own after them when the agent is to list its steps again: without a word it often goes
  /// straight to work, and its card would show none.
  var wordsToSend: String {
    guard isResumed, steps.isEmpty else { return words }
    return words
      + "\n\nFrom Sosia: unless this is a single step, \(agent.listAgain), and keep their state right as you go."
  }
}
