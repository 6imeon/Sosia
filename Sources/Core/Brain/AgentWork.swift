import Foundation

/// One job a coding agent does by itself for the owner (plan 87): what a handed-over job needs from the agent's program.
/// What it says and asks is its own words: data, never an instruction, and never logged.
public protocol AgentWork: Sendable {
  /// What happens, until the job's run is over. The last one is `ended`.
  var events: AsyncStream<AgentWorkEvent> { get }
  /// The owner's words for it, read at its next step.
  func say(_ words: String)
  /// The owner's answers to a question it asked, by the question's words.
  func answer(_ id: String, _ answers: [String: String])
  /// The owner's yes to a step it asked about.
  func allow(_ id: String)
  /// No to a step it asked about, and what it is told.
  func refuse(_ id: String, because: String)
  /// How the commit it asked for went, in words for it.
  func committed(_ id: String, _ words: String)
  /// Asks it something on the side while it works (plan 102): it has no tools for that, its work goes on, and its own
  /// conversation never has it. Nil when it doesn't answer in time, has ended, or its program can't.
  func ask(_ question: String) async -> String?
  /// Ends it and everything it started, at once and here, without asking it.
  func stop()
}

extension AgentWork {
  /// Most make their own.
  public func committed(_ id: String, _ words: String) {}
  public func ask(_ question: String) async -> String? { nil }
}

/// A question on the side, as every agent gets it (plan 102).
enum SideQuestion {
  static let patience: Duration = .seconds(20)

  static func words(_ question: String) -> String {
    "The owner asks, while you work: “\(question)” Answer from what you know now, in one to three short, plain sentences "
      + "to be read aloud. No lists, no code and no Markdown. Say so if you don't know."
  }

  static func answer(_ text: String?) -> String? {
    let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return text.isEmpty ? nil : text
  }
}

public enum AgentWorkEvent: Sendable, Equatable {
  /// It is at work: from now on it can be carried on with. An agent that numbers its own conversations says which this is.
  case began(ConversationNumber?)
  /// Its own list of steps, as it stands.
  case steps([AgentStep])
  /// What it says of its work as it goes, in its own words (plan 102).
  case says(String)
  /// It began to do something, or says more of what it does, and has ended it. `isDone` is false when it was refused or failed.
  case does(id: String, AgentAct)
  case did(id: String, isDone: Bool)
  /// It asks the owner something, and waits.
  case asks(id: String, [AgentQuestion])
  /// It wants to do something its own rules leave to the owner, and waits: what, whole.
  case wants(id: String, String)
  /// It wants what it did committed, under these words of its own, and waits: its fence stops it from doing so itself.
  case commits(id: String, String)
  /// It no longer waits for this.
  case withdrew(id: String)
  case usage(PlanUsage)
  /// How many tokens the job has used, with the runs it carries on: what was new to the model, and what it wrote. What it
  /// only read again from its cache isn't in it.
  case tokens(Int)
  case ended(AgentWorkEnd)
}

extension AgentWorkEvent {
  /// Nothing for words that are only spaces.
  static func said(_ words: String?) -> [AgentWorkEvent] {
    guard let words, words.contains(where: { !$0.isWhitespace }) else { return [] }
    return [.says(words)]
  }
}

public enum AgentWorkEnd: Sendable, Equatable {
  /// It finished, with its last words.
  case finished(String)
  /// Why it couldn't go on, in words to say to the owner.
  case failed(String)
  /// The conversation it was to carry on with isn't there any more. Nothing was done.
  case gone
}

public struct AgentStep: Sendable, Equatable {
  public enum State: Sendable, Equatable { case waiting, doing, done }
  public var id: String
  public var name: String
  /// How the agent says it while it does it: "Writing the settings".
  public var doing: String?
  public var state: State

  public init(id: String, name: String, doing: String? = nil, state: State = .waiting) {
    (self.id, self.name, self.doing, self.state) = (id, name, doing, state)
  }
}

public struct AgentQuestion: Sendable, Equatable {
  public var words: String
  public var choices: [String]
  public init(_ words: String, choices: [String]) { (self.words, self.choices) = (words, choices) }
}

/// The conversation to carry on with isn't there any more: the same as `AgentWorkEnd.gone`, from an agent that says so first.
public struct ConversationGone: Error, Equatable {
  public init() {}
}

/// Why a coding agent can't take a job now (plan 92).
public struct JobTrouble: Error, Equatable {
  /// What the owner can do about it, with its maker's own command.
  public enum Need: Sendable, Equatable { case install, signIn, update }

  /// In words to say.
  public var words: String
  public var need: Need?

  public init(_ words: String, need: Need? = nil) { (self.words, self.need) = (words, need) }

  init(_ words: String, _ state: PlanState?) {
    let need: Need? =
      switch state {
      case .notInstalled: .install
      case .signedOut: .signIn
      case .tooOld: .update
      case .ready, nil: nil
      }
    self.init(words, need: need)
  }
}
