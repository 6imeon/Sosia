import Foundation

extension ConnectionID {
  public static let codex = ConnectionID(rawValue: "chatgpt-plan")
}

/// ChatGPT on the owner's plan, through the unmodified `codex` program (plan 48).
public struct CodexConnection: Connection {
  public init() {}

  public let id = ConnectionID.codex
  public let name = "ChatGPT, on your plan"
  public let maker = CodexCli.maker
  public let payment = Payment.plan
  public let hasWebSearch = true
  public var program: String? { "Codex" }
  public var programPage: URL? { URL(string: "https://chatgpt.com/download") }
  /// As its documentation gave it on 26 December 2026.
  public var installer: PlanInstall? {
    URL(string: "https://chatgpt.com/codex/install.sh").map {
      PlanInstall(
        script: $0, shell: "/bin/sh", environment: ["CODEX_NON_INTERACTIVE": "1"], about: "180 MB from OpenAI")
    }
  }
  public var standard: ModelPick { ModelPick(model: CodexCli.standardModel) }
  public var note: ConnectionNote? {
    URL(string: "https://chatgpt.com/#settings/DataControls").map {
      ConnectionNote(
        title: "Your screen and training",
        text: "On a personal plan, OpenAI may learn from what Sosia sends, pictures of your screen included, unless "
          + "you turn off “Improve the model for everyone”.",
        button: "Open data controls", page: $0)
    }
  }

  public func planState() async -> PlanState? { await CodexCli.find().state }

  /// Codex makes the web address and finishes the sign-in itself. Sosia only opens the address, and never sees the
  /// login (SPEC §11).
  public func signIn(open: @escaping @Sendable (URL) -> Void) async -> Bool {
    for cli in CodexCli.candidates() {
      guard let server = try? await CodexCli.isolatedServer(cli) else { continue }
      // A copy too old to offer a page doesn't hide the next one.
      if let signedIn = await Self.signIn(server, open: open) { return signedIn }
      if Task.isCancelled { return false }
    }
    return false
  }

  /// How long the owner has to finish in the browser.
  private static let signInTime = Duration.seconds(600)

  /// Nil when the program offered no page to sign in on.
  static func signIn(_ server: AppServer, open: @escaping @Sendable (URL) -> Void) async -> Bool? {
    defer { server.kill() }
    // The program ends when the time is up or the caller gives up, and the loop below with it.
    let timer = Task {
      try await Task.sleep(for: signInTime)
      server.kill()
    }
    defer { timer.cancel() }
    return await withTaskCancellationHandler {
      guard (try? await CodexSession.hello(server)) != nil,
        let answer = try? await server.request("account/login/start", ["type": "chatgpt"]),
        let page = answer["authUrl"]?.string.flatMap(URL.init(string:)), isOpenAI(page)
      else { return nil }
      open(page)
      for await message in server.incoming {
        guard case .notice("account/login/completed", let params) = message else { continue }
        return params["success"]?.bool == true
      }
      return false
    } onCancel: {
      server.kill()
    }
  }

  /// Sosia opens only OpenAI's own sign-in page.
  static func isOpenAI(_ page: URL) -> Bool {
    guard page.scheme == "https", let host = page.host()?.lowercased() else { return false }
    return ["openai.com", "chatgpt.com"].contains { host == $0 || host.hasSuffix(".\($0)") }
  }

  public func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    try await CodexBrain.live(configuration: try Self.configuration(request), host: host)
  }

  static func configuration(_ request: BrainRequest) throws -> CodexBrain.Configuration {
    var configuration = CodexBrain.Configuration(
      model: request.pick.model, effort: request.effort,
      prompt: try BrainFolder.bundledPrompt(named: request.purpose.rawValue))
    configuration.onModels = request.onModels
    configuration.onUsage = request.onUsage
    if request.purpose.webTools != .none { configuration.fence = .webSearch }
    if request.purpose == .research { configuration.maxReplies = BrainPurpose.researchTurns }
    if request.purpose == .fares { configuration.maxReplies = BrainPurpose.fareTurns }
    if request.purpose == .watching { configuration.maxReplies = BrainPurpose.watchTurns }
    return configuration
  }
}
