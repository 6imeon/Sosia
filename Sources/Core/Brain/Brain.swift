import Foundation

// The brain's shapes (docs/research/claude-code-brain.md §6.2, plan 02). Every connection's brain (plan 47)
// takes a `ToolHost` and reports the same `BrainEvent`s.

/// One of Sosia's tools, as the model sees it.
public struct ToolSpec: Sendable, Equatable {
  public var name: String
  public var description: String
  /// A JSON Schema object.
  public var inputSchema: JSONValue

  public init(name: String, description: String, inputSchema: JSONValue = ["type": "object", "properties": [:]]) {
    self.name = name
    self.description = description
    self.inputSchema = inputSchema
  }
}

/// A call the model made to one of Sosia's tools.
public struct ToolCall: Sendable, Equatable {
  /// The model's tool-use id when known, otherwise the channel's request id.
  public var id: String
  public var name: String
  public var arguments: JSONValue
  /// The toolset the call belongs to: `computerToolset` for a provider's own computer toolset (plan 09), nil
  /// for Sosia's own tools.
  public var toolset: String?

  /// The computer toolset's name on its `tool_use` blocks, results and calls.
  public static let computerToolset = "computer"

  public init(id: String, name: String, arguments: JSONValue, toolset: String? = nil) {
    self.id = id
    self.name = name
    self.arguments = arguments
    self.toolset = toolset
  }
}

public enum ToolContent: Sendable, Equatable {
  case text(String)
  case image(Data, mimeType: String)
}

public struct ToolResult: Sendable, Equatable {
  public var content: [ToolContent]
  public var isError: Bool
  /// The step didn't happen, though nothing went wrong (a "no", a halt).
  private var notDone: Bool

  /// The step didn't go through (it failed, was declined, blocked or halted): the calls the model sent with it in
  /// the same response are skipped, not run (docs/research/feel.md §3). An error always ends the batch, however
  /// the result was made.
  public var endsBatch: Bool { isError || notDone }

  public init(content: [ToolContent], isError: Bool = false, endsBatch: Bool = false) {
    self.content = content
    self.isError = isError
    self.notDone = endsBatch
  }

  public static func text(_ text: String) -> ToolResult { ToolResult(content: [.text(text)]) }
  public static func error(_ text: String) -> ToolResult { ToolResult(content: [.text(text)], isError: true) }
  /// Words for the model about a step that didn't happen, though nothing went wrong (a "no", a halt).
  public static func notDone(_ text: String) -> ToolResult { ToolResult(content: [.text(text)], endsBatch: true) }

  /// The answer for a call sent with a step that didn't go through, and so not run (docs/research/feel.md §3).
  public static let skipped = ToolResult.notDone(
    "skipped: an earlier step in this batch didn't go through, so this one wasn't run; look again before going on")
}

/// Sosia's tools. The brain never runs a tool itself: it asks the host, and the Safety gate lives inside the real
/// host (plan 06).
public protocol ToolHost: Sendable {
  var tools: [ToolSpec] { get }
  /// Runs one call. Must stop and return promptly when its task is cancelled: Stop cancels it at once, and so does
  /// the model giving up on it. A step that can't be undone must check for cancellation before it acts.
  func call(_ call: ToolCall) async -> ToolResult
  /// A few words for the overlay's step label, such as "Opening Mail".
  func summary(for call: ToolCall) -> String
  /// The model no longer has all of the conversation: its program made it shorter, or it began again from a recap. What it was
  /// told once has to be told again (plan 123).
  func conversationLost()
}

extension ToolHost {
  public func summary(for call: ToolCall) -> String { call.name }
  public func conversationLost() {}
}

public struct ImageAttachment: Sendable, Equatable {
  public var data: Data
  public var mimeType: String

  public init(data: Data, mimeType: String) {
    self.data = data
    self.mimeType = mimeType
  }
}

/// One user turn.
public struct TurnInput: Sendable, Equatable {
  public var id: UUID
  /// What the user said.
  public var text: String
  /// A note from Sosia about this turn, such as where the user cut in (SPEC §6.3) or the voice note (SPEC §6.4).
  public var note: String?
  public var images: [ImageAttachment]
  /// What was said so far, for a brain that has lost the conversation (its process was killed and started again).
  /// A brain that still has it ignores this.
  public var recap: String?

  public init(
    id: UUID = UUID(), text: String, note: String? = nil, images: [ImageAttachment] = [], recap: String? = nil
  ) {
    self.id = id
    self.text = text
    self.note = note
    self.images = images
    self.recap = recap
  }

  /// The words as the model gets them. A note goes first, in brackets, so it can tell Sosia's words from the user's.
  var textWithNote: String { note.map { "[\($0)]\n\n\(text)" } ?? text }

  /// Puts the conversation so far in the note, for a brain whose program was started again.
  mutating func addRecap() {
    guard let recap else { return }
    let lost = "You were restarted, so you don't have the conversation so far. It went like this:\n\(recap)"
    note = [lost, note].compactMap { $0 }.joined(separator: "\n")
  }
}

/// How a turn ended.
public enum TurnEnd: Sendable, Equatable {
  case completed
  case interrupted
  /// The model declined (`stop_reason: refusal`). Sosia says so aloud (research §6).
  case refused
  /// It failed; the words say why, ready to speak.
  case failed(String)
}

public enum BrainEvent: Sendable, Equatable {
  /// Reply text, in order. Straight to the Speaker.
  case words(String)
  /// A tool call began. The Speaker flushes its partial sentence (SPEC §9.5); the overlay shows the summary.
  case toolStarted(ToolCall, summary: String)
  /// A tool call ended. `ok` is true only when the step was done: false when it failed, was declined, blocked or
  /// halted.
  case toolFinished(id: String, ok: Bool)
  /// The reply was stopped part-way, after a step that didn't go through, and begins again in the same turn (plan 100). What it
  /// had begun and not finished, such as a note, won't be.
  case restarted
  /// The plan's usage after this request.
  case usage(PlanUsage)
  /// The model's API failed for a moment and is being tried again (`attempt` from 1).
  case retrying(attempt: Int)
  /// The model finished one reply of the turn, its tool calls included: numbers, for the timing file (plan 65).
  case round(ModelRound)
  /// Always the last event of a turn.
  case done(TurnEnd)
}

/// One reply from the model inside a turn, with when it came and what it used. A number its maker doesn't give is nil.
public struct ModelRound: Sendable, Equatable {
  /// The reply began to arrive.
  public var began: ContinuousClock.Instant?
  /// Its first word or tool call came: before that it was thinking.
  public var acted: ContinuousClock.Instant?
  public var ended: ContinuousClock.Instant
  /// Everything the model read, cached or not.
  public var input: Int?
  public var cached: Int?
  public var output: Int?
  public var calls: Int

  public init(
    began: ContinuousClock.Instant? = nil, acted: ContinuousClock.Instant? = nil,
    ended: ContinuousClock.Instant = .now, input: Int? = nil, cached: Int? = nil, output: Int? = nil, calls: Int = 0
  ) {
    self.began = began
    self.acted = acted
    self.ended = ended
    self.input = input
    self.cached = cached
    self.output = output
    self.calls = calls
  }
}

public protocol Brain: AnyObject, Sendable {
  /// Who answers, for a sentence such as "Claude is slow to answer" (plan 47).
  var maker: String { get }
  /// Warms up: starts its program and connects the tools, or opens its connection. Safe to call again.
  func prepare() async throws
  /// Starts a turn. The stream always ends with `.done`; a turn still running is interrupted first, and only the
  /// newest of several sends runs.
  func send(_ input: TurnInput) -> AsyncStream<BrainEvent>
  /// More words from the user while the running turn works: the model reads them at its next tool boundary and
  /// carries on, without the turn stopping (plan 17). If the model has finished by then, they start its next
  /// response inside the same turn: the stream still ends with one `.done`. Returns false if no turn is running,
  /// and the caller sends a turn instead.
  func steer(_ input: TurnInput) async -> Bool
  /// Barge-in or Esc-Esc: stops the running turn and any turn sent but not yet started. Returns once they have
  /// stopped.
  func interrupt() async
  /// Stops everything for good. Later sends end at once as `.interrupted`.
  func shutdown() async
}

/// A failure already in plain, speakable words.
public struct BrainFailure: Error, Equatable, Sendable, CustomStringConvertible {
  public var words: String
  public init(_ words: String) { self.words = words }
  public var description: String { words }
}
