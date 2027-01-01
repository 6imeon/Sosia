extension ConnectionID {
  public static let openAI = ConnectionID(rawValue: "openai-api")
}

/// OpenAI's Responses API with the owner's key (plan 49).
public struct OpenAIConnection: Connection {
  /// Gets the key's models; tests pass their own.
  private let get: APIGet

  public init() { self.init(get: OpenAIModels.live) }
  init(get: @escaping APIGet) { self.get = get }

  public let id = ConnectionID.openAI
  public let name = "OpenAI, with an API key"
  public let maker = Responses.maker
  public let payment = Payment.key
  public let hasWebSearch = true
  public var standard: ModelPick { ModelPick(model: "gpt-6.2-sol") }
  public let hasFastMode = true
  public func fastRefused(_ model: String) -> Bool { Responses.start(for: model).refusedTier == Responses.fastTier }
  public let startsOverAtSleep = true

  public func models(key: String) async throws -> [ModelInfo]? { try await OpenAIModels.fetch(key: key, get: get) }

  public func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    let system = try BrainFolder.bundledPrompt(named: request.purpose.rawValue)
    return APIBrain(
      format: Responses(configuration: Self.configuration(request), tools: host.tools, system: system), host: host,
      key: request.key, transport: Responses.transport)
  }

  static func configuration(_ request: BrainRequest) -> Responses.Configuration {
    var configuration = Responses.Configuration(
      model: request.pick.model, effort: request.effort, fast: request.pick.fast)
    // Its web search opens pages by itself.
    configuration.webSearch = request.purpose.webTools != .none
    if request.purpose == .research { configuration.rounds = BrainPurpose.researchTurns }
    if request.purpose == .fares { configuration.rounds = BrainPurpose.fareTurns }
    if request.purpose == .watching { configuration.rounds = BrainPurpose.watchTurns }
    return configuration
  }
}
