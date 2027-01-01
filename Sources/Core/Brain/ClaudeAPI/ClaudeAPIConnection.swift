extension ConnectionID {
  public static let claudeAPI = ConnectionID(rawValue: "claude-api")
}

/// Path B: Claude's Messages API with the owner's key (SPEC §7.1).
public struct ClaudeAPIConnection: Connection {
  /// Gets a page of the key's models; tests pass their own.
  private let get: APIGet

  public init(get: @escaping APIGet = ModelList.live) { self.get = get }

  public let id = ConnectionID.claudeAPI
  public let name = "Claude, with an API key"
  public let maker = ClaudeCli.maker
  public let payment = Payment.key
  public let hasWebSearch = true
  public var standard: ModelPick { ModelPick(model: ClaudeCli.standardModel) }
  public let hasFastMode = true
  public func fastRefused(_ model: String) -> Bool { RequestFit.dropsFast(model) }
  public let startsOverAtSleep = true

  public func models(key: String) async throws -> [ModelInfo]? { try await ModelList.fetch(key: key, get: get) }

  public func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    ClaudeAPIBrain(
      configuration: Self.configuration(request), host: host,
      systemPrompt: try ClaudeMessages.bundledSystemPrompt(named: request.purpose.rawValue), key: request.key)
  }

  static func configuration(_ request: BrainRequest) -> ClaudeMessages.Configuration {
    var configuration = ClaudeMessages.Configuration(
      model: request.pick.model, effort: request.effort?.rawValue, fast: request.pick.fast)
    configuration.webTools = request.purpose.webTools
    switch request.purpose {
    case .talk: break
    // A background task types only with the owner's words, which Sosia's own `type` carries (plan 30).
    case .task: configuration.keptTools = ["type"]
    case .research:
      configuration.computerUse = false
      configuration.maxRounds = BrainPurpose.researchTurns
    case .fares:
      configuration.computerUse = false
      configuration.maxRounds = BrainPurpose.fareTurns
    case .watching:
      configuration.computerUse = false
      configuration.maxRounds = BrainPurpose.watchTurns
    }
    return configuration
  }
}
