import Foundation

extension ConnectionID {
  public static let claudeCode = ConnectionID(rawValue: "claude-code")
}

/// Path A: Claude on the owner's plan, through the unmodified `claude` CLI (SPEC §7.2).
public struct ClaudeCodeConnection: Connection {
  public init() {}

  public let id = ConnectionID.claudeCode
  public let name = "Claude, on your plan"
  public let maker = ClaudeCli.maker
  public let payment = Payment.plan
  public let hasWebSearch = true
  public var program: String? { "Claude Code" }
  public var programPage: URL? { URL(string: "https://claude.com/claude-code") }
  /// As its documentation gave it on 1 January 2027.
  public var installer: PlanInstall? {
    URL(string: "https://claude.ai/install.sh").map {
      PlanInstall(script: $0, shell: "/bin/bash", arrivesIn: ".claude/downloads", about: "340 MB from Anthropic")
    }
  }
  public var plansNeeded: String? { "It works with any Claude plan but the free one." }
  public var standard: ModelPick { ModelPick(model: ClaudeCli.standardModel) }

  public func signIn(open: @escaping @Sendable (URL) -> Void) async -> Bool { await ClaudeCli.logIn() }

  public func planState() async -> PlanState? { await ClaudeCli.state() }

  public func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    try await ClaudeCodeBrain.live(
      configuration: Self.configuration(request), host: host, prompt: request.purpose.rawValue)
  }

  /// Only the conversation's turns may end silently after a step without the CLI's extra round (plan 33): that is
  /// what was measured, and a task or research session that ends silently may have stopped without reporting.
  public static func configuration(_ request: BrainRequest) -> ClaudeCodeBrain.Configuration {
    var configuration = ClaudeCodeBrain.Configuration(model: request.pick.model, effort: request.effort)
    configuration.onModels = request.onModels
    configuration.onUsage = request.onUsage
    configuration.webTools = request.purpose.webTools
    switch request.purpose {
    case .talk: configuration.terminalTools = request.quietTools
    case .task: break
    case .research:
      configuration.maxTurns = BrainPurpose.researchTurns
    case .fares: configuration.maxTurns = BrainPurpose.fareTurns
    case .watching: configuration.maxTurns = BrainPurpose.watchTurns
    }
    return configuration
  }
}
