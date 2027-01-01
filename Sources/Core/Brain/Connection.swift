import Foundation

// One way to reach a model (plan 47, docs/research/openai-and-any-model.md §5). Everything that differs between
// providers is behind `Connection`; the app asks what a connection can do, never whose it is. To add one, write it
// and put it in `Connections.all`.

/// A connection's name in the settings. An id this build doesn't know falls back to the first connection.
public struct ConnectionID: RawRepresentable, Hashable, Sendable, Codable, CodingKeyRepresentable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
}

/// How a connection is paid for, and so how it is set up.
public enum Payment: Sendable, Equatable {
  /// A subscription, signed in to inside its maker's own program. Sosia never sees the login (SPEC §11).
  case plan
  /// An API key, kept in the Keychain.
  case key
  /// No key and no plan: a model on this Mac, or a server that asks for none (plan 51).
  case nothing
}

/// What a plan's own program says about itself.
public enum PlanState: Sendable, Equatable {
  /// Signed in. The plan's kind, such as "max", when the program says.
  case ready(plan: String?)
  case notInstalled
  case tooOld(version: String)
  case signedOut
}

/// The owner's choices for one connection, kept while another is in use.
public struct ModelPick: Sendable, Equatable, Codable {
  /// A full model id; never an alias.
  public var model: String
  /// An `Effort`.
  public var effort: String
  /// Quicker replies at a higher price, on a connection that has it.
  public var fast: Bool

  public init(model: String, effort: String = Effort.low.rawValue, fast: Bool = false) {
    self.model = model
    self.effort = effort
    self.fast = fast
  }

  /// A missing part takes its default, so a part added later doesn't lose the others.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      model: try container.decode(String.self, forKey: .model),
      effort: try container.decodeIfPresent(String.self, forKey: .effort) ?? Effort.low.rawValue,
      fast: try container.decodeIfPresent(Bool.self, forKey: .fast) ?? false)
  }
}

/// A line beside a connection, with a page that says or does more.
public struct ConnectionNote: Sendable, Equatable {
  public var title: String
  public var text: String
  public var button: String
  public var page: URL

  public init(title: String, text: String, button: String, page: URL) {
    self.title = title
    self.text = text
    self.button = button
    self.page = page
  }
}

/// What a session is for. The raw value is its bundled prompt's name.
public enum BrainPurpose: String, Sendable {
  /// The conversation with the owner.
  case talk = "system"
  /// A background task (plan 30).
  case task
  /// Finding out about an app: web search, and no screen (plan 32).
  case research

  /// Finding flight prices: web search, and nothing else (plan 60).
  case fares

  /// A search for prices is two searches and an answer.
  public static let fareTurns = 5

  /// Checking what a video says: web search, and nothing else (plan 119).
  case watching

  /// Three searches at most, and the lines before and after them.
  public static let watchTurns = 6

  /// The provider's web tools a session has.
  var webTools: WebTools {
    switch self {
    case .talk, .task: .none
    case .research: .searchAndFetch
    case .fares, .watching: .search
    }
  }

  /// A research session's model turns at most (plan 32): its time limit, with the card's Stop.
  static let researchTurns = 30
}

/// The web tools a provider runs for a session.
public enum WebTools: Sendable {
  case none, search, searchAndFetch
}

/// What a connection makes a brain from.
public struct BrainRequest: Sendable {
  public var pick: ModelPick
  /// The account's entry for the chosen model, when its list has come.
  public var known: ModelInfo?
  public var purpose: BrainPurpose
  /// Sosia's tools after which a talk turn may end without words (plan 33).
  public var quietTools: [String]
  /// Reads the connection's key, for one request.
  public var key: @Sendable () -> String?
  /// Told the account's models, when the brain learns them as it starts.
  public var onModels: @Sendable ([ModelInfo]) -> Void
  /// Told the plan's usage as it changes.
  public var onUsage: @Sendable (PlanUsage) -> Void

  public init(
    pick: ModelPick, known: ModelInfo? = nil, purpose: BrainPurpose = .talk, quietTools: [String] = [],
    key: @escaping @Sendable () -> String? = { nil }, onModels: @escaping @Sendable ([ModelInfo]) -> Void = { _ in },
    onUsage: @escaping @Sendable (PlanUsage) -> Void = { _ in }
  ) {
    self.pick = pick
    self.known = known
    self.purpose = purpose
    self.quietTools = quietTools
    self.key = key
    self.onModels = onModels
    self.onUsage = onUsage
  }

  /// The effort to send: the saved one, or the model's nearest when the account says it doesn't take it; none for a
  /// model with no effort setting (research model-list.md §1, §2).
  public var effort: Effort? {
    let saved = Effort(rawValue: pick.effort) ?? .low
    return known.map { $0.effort(nearest: saved) } ?? saved
  }
}

public protocol Connection: Sendable {
  var id: ConnectionID { get }
  /// Its row in Settings: "Claude, on your plan".
  var name: String { get }
  /// Who answers, for a sentence: "Claude".
  var maker: String { get }
  var payment: Payment { get }
  /// The program a plan is reached through: "Claude Code". Nil for a key.
  var program: String? { get }
  /// The maker's page about it, for when installing it here doesn't work.
  var programPage: URL? { get }
  /// How Sosia puts it on this Mac, or brings the newest (plan 124).
  var installer: PlanInstall? { get }
  /// Which plans it works with, when some don't: a sentence.
  var plansNeeded: String? { get }
  /// Something the owner should know before using it.
  var note: ConnectionNote? { get }
  /// What it starts with, before the owner chooses.
  var standard: ModelPick { get }
  /// It has a fast mode. `fastRefused` says when a model turned out not to take it.
  var hasFastMode: Bool { get }
  func fastRefused(_ model: String) -> Bool
  /// It can search the web. For research, another that can stands in for one that can't (plan 51), but never for flight
  /// prices (plan 60).
  var hasWebSearch: Bool { get }
  /// What the owner added it with, so they can check it again or take it out (plan 51). Nil for one Sosia comes with.
  var added: AddedModel? { get }
  /// Its history isn't trimmed, so each sleep starts it over and the next wake brings the recap (plan 36).
  var startsOverAtSleep: Bool { get }

  /// Whether the plan's program is there, new enough and signed in. Asked only of a plan. Nil when it
  /// couldn't be found out this time.
  func planState() async -> PlanState?
  /// Runs `installer`. True once it is done; cancelling stops it. `progress` is told how many bytes have come.
  func install(progress: @escaping @Sendable (Int64) -> Void) async -> Bool
  /// Has the plan's program sign in, on a page in the browser. The program opens the page, or gives its address to `open`, and finishes by
  /// itself: Sosia never sees the login (SPEC §11). True once it is signed in; cancelling stops it.
  func signIn(open: @escaping @Sendable (URL) -> Void) async -> Bool
  /// The models the key offers. Nil when the list comes with the brain's start instead (`BrainRequest.onModels`).
  func models(key: String) async throws -> [ModelInfo]?
  func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain
}

extension Connection {
  public var program: String? { nil }
  public var programPage: URL? { nil }
  public var installer: PlanInstall? { nil }
  public var plansNeeded: String? { nil }
  public var note: ConnectionNote? { nil }
  public var hasFastMode: Bool { false }
  public func fastRefused(_ model: String) -> Bool { false }
  public var hasWebSearch: Bool { false }
  public var added: AddedModel? { nil }
  public var startsOverAtSleep: Bool { false }
  public func planState() async -> PlanState? { .ready(plan: nil) }
  public func install(progress: @escaping @Sendable (Int64) -> Void) async -> Bool {
    await installer?.run(progress: progress) ?? false
  }
  public func signIn(open: @escaping @Sendable (URL) -> Void) async -> Bool { false }
  public func models(key: String) async throws -> [ModelInfo]? { nil }
}

/// The connections Sosia comes with, in the order Settings shows them. The owner's own come after them (plan 51).
public enum Connections {
  public static let all: [any Connection] = [
    ClaudeCodeConnection(), CodexConnection(), ClaudeAPIConnection(), OpenAIConnection(),
  ]

  /// The connection with this id, or the first: a saved id from another build must not leave Sosia with no model.
  public static func with(_ id: ConnectionID, in list: [any Connection] = all) -> any Connection {
    // The list is never empty: `all` is a constant, and tests pass their own.
    list.first { $0.id == id } ?? list.first ?? ClaudeCodeConnection()
  }
}
