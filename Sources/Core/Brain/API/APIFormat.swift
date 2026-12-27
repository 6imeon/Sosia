import Foundation

// What one maker's API needs beside the shared turn loop (`APIBrain`, plan 49): how a request is written, how a reply
// is read, and what its errors mean. To add an API, write one of these.

/// A tool call in a reply.
struct ToolUse: Sendable, Equatable {
  var id: String
  var name: String
  var input: JSONValue
  /// A maker's own computer toolset, when the call is one of its actions.
  var toolset: String?

  var isComputer: Bool { toolset == ToolCall.computerToolset }
  var call: ToolCall { ToolCall(id: id, name: name, arguments: input, toolset: toolset) }
}

/// An error the API reported, by its type (`overloaded_error`, …) and, where it gives them, its code and the field
/// it is about. The message is never kept: it can quote the request.
struct APIErrorType: Error, Equatable, Sendable {
  var type: String
  var code: String?
  var param: String?

  /// Its code or type if that is one short name. A server the owner added could put anything there.
  var nameForLog: String {
    let name = code ?? type
    let isName =
      name.count <= 64 && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_-.".contains($0)) }
    return isName ? name : "unnamed"
  }
}

/// Token counts, for the log. Numbers only.
struct APIUsage: Sendable, Equatable {
  /// What the model read that wasn't in a cache or written to one.
  var input = 0
  var cacheRead = 0
  var cacheWrite = 0
  var output = 0
}

/// A finished reply.
struct APIReply: Sendable, Equatable {
  enum Stop: Sendable, Equatable {
    case finished
    /// It wants its tool calls run.
    case calls
    /// The API stopped a long turn of its own tools, to be asked again.
    case paused
    /// It ran out of room before it said anything or asked for a tool.
    case cutShort
    case refused
  }

  /// As the API sent it, to go back unchanged.
  var content: [JSONValue]
  var calls: [ToolUse]
  /// Calls whose input wasn't valid JSON: they are answered with an error, not run.
  var invalid: Set<String>
  var stop: Stop
}

/// Reads one streamed reply.
protocol APIReader: Sendable {
  /// Reads one event. Returns the words it adds, ready to speak. Throws the API's error for one that reports it.
  mutating func read(_ event: ServerSentEvent) throws(APIErrorType) -> [String]
  /// The whole reply came.
  var finished: Bool { get }
  /// Words or a tool call began, rather than thinking: for the timing file (plan 65).
  var acted: Bool { get }
  /// Words were said in this reply.
  var spoke: Bool { get }
  /// How many of the reply's calls, from its first, are known to be whole.
  var wholeCalls: Int { get }
  var usage: APIUsage { get }
  func reply() -> APIReply
}

/// What to do about a request the API refused or broke off.
enum APIVerdict<Fit: Sendable & Equatable>: Sendable, Equatable {
  /// Ask again at once, with less in the request.
  case stepDown(Fit)
  /// Ask again after a wait, then say this.
  case retry(String)
  case fail(String)
  /// The maker declined it.
  case refused
  /// This conversation can't go on: it is too long, or holds something the API won't take. The next turn starts
  /// another, with the recap.
  case startAfresh(String)
}

/// How long a turn may go on, and how often a request is tried again.
struct APILimits: Sendable {
  /// Model requests in one turn, tool rounds included, before Sosia stops and asks.
  var rounds: Int
  /// The limit once a turn has waited for the user (plan 26): a taught task takes a wait, a look and a move a step.
  var waitingRounds = 60
  /// Tools that wait for the user.
  var waitTools: Set<String> = ["wait_for_user"]
  /// Tools whose calls run as soon as they are written, while the model writes the rest of its reply (plan 98): a
  /// picture's first piece is drawn at once. Only those at the start of a reply, so the order stays the model's.
  var earlyTools: Set<String> = ["sketch"]
  /// The waits before each retry, when the API doesn't say how long. Their count is the number of retries.
  var retryDelays: [Duration]
}

/// A key's failures, in plain words ready to speak.
struct APISpoken: Sendable, Equatable {
  var noKey: String
  var lost: String
  var closed: String
}

/// One maker's API: its requests, the conversation in its shape, and its errors.
protocol APIFormat: Sendable {
  associatedtype Reader: APIReader
  /// How much of the request the model takes, stepped down only before its first answer.
  associatedtype Fit: Sendable & Equatable

  var maker: String { get }
  var limits: APILimits { get }
  var spoken: APISpoken { get }
  /// What the maker declined mustn't be sent again, so the next turn starts another conversation.
  var dropsWhatWasRefused: Bool { get }
  /// Why the chosen model can't be asked at all, in words.
  var modelProblem: String? { get }
  /// Sosia's own tools in the request.
  var toolNames: Set<String> { get }
  var fit: Fit { get set }
  /// The model has answered at this fit, so the next brain for it starts there.
  func remember(_ fit: Fit)

  // The conversation, kept by Sosia.

  /// Adds the answers to the last reply's calls, then what the user said.
  mutating func add(answers: [JSONValue], inputs: [TurnInput])
  mutating func add(reply: [JSONValue])
  mutating func forget()

  func body() -> Data
  func reader(wordsNeedSpace: Bool) -> Reader

  // The answer to one call.

  func answer(_ use: ToolUse, _ result: ToolResult) -> JSONValue
  /// For a call after one that didn't go through.
  func skipped(_ use: ToolUse) -> JSONValue
  func notRun(_ use: ToolUse, _ words: String) -> JSONValue
  /// Adds a picture of the screen to a batch's last answer, after the maker's own computer actions. Nil when it has
  /// a picture already.
  func answer(_ answer: JSONValue, showing shot: ToolResult) -> JSONValue?

  // Errors.

  /// An error body's type, code and field. Its message is never kept: it can quote the request.
  func error(in body: JSONValue) -> APIErrorType?
  func verdict(status: Int, _ error: APIErrorType?, fit sent: Fit, answered: Bool) -> APIVerdict<Fit>
  /// For an error inside a reply that had begun.
  func verdict(inReply error: APIErrorType) -> APIVerdict<Fit>
}

extension APIFormat {
  func answer(_ answer: JSONValue, showing shot: ToolResult) -> JSONValue? { nil }

  func error(in body: JSONValue) -> APIErrorType? {
    guard let error = body["error"] else { return nil }
    return APIErrorType(
      type: error["type"]?.string ?? "unknown_error", code: error["code"]?.string, param: error["param"]?.string)
  }
}

/// What the model is told about calls that weren't run, and the words every API brain shares.
enum APINotes {
  static let tooManySteps =
    "That took more steps than I take in one go. Say carry on if you want me to keep going."
  static let interrupted = "interrupted_by_user: the user stopped this; it wasn't done"
  static let interruptedWhileRunning =
    "interrupted_by_user: the user stopped this while it ran; it may have happened, so look before doing it again"
  static let notRunLimit = "Not run: Sosia's limit of steps in one turn was reached."
  static let notRunCut = "Not run: the response was cut off before this call could run."
  static let cutShort =
    "I ran out of room before I could answer. Please ask again, or choose a lower effort in Settings."
  /// For calls that ran in a reply that never came whole, so the conversation doesn't hold them (plan 98).
  static let ranBefore =
    "Your last reply broke off and isn't in this conversation, but these calls in it had already run. Don't do them again; go on from there:"
  static let invalidInput = "The input wasn't valid JSON, so this wasn't run. Send the call again."
}
