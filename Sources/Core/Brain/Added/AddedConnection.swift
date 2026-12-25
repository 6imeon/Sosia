import Foundation
import Synchronization

/// A model the owner added, as a connection like the others (plan 51).
public struct AddedConnection: Connection {
  private let profile: AddedModel
  /// Gets the address's models; tests pass their own.
  private let get: APIGet

  public init(_ added: AddedModel) { self.init(added, get: ChatModels.live) }
  init(_ added: AddedModel, get: @escaping APIGet) { (profile, self.get) = (added, get) }

  public var id: ConnectionID { profile.id }
  public var name: String { profile.name }
  public var maker: String { profile.name }
  public var payment: Payment { profile.takesKey ? .key : .nothing }
  public var standard: ModelPick { ModelPick(model: profile.model) }
  public var startsOverAtSleep: Bool { true }
  public var added: AddedModel? { profile }

  public func models(key: String) async throws -> [ModelInfo]? {
    try await ChatModels.fetch(profile.address, key: key, get: get)
  }

  public func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    let system = try BrainFolder.bundledPrompt(named: request.purpose.rawValue)
    return Self.brain(Self.configuration(request, profile), for: profile, system: system, host: host, key: request.key)
  }

  static func configuration(_ request: BrainRequest, _ added: AddedModel) -> ChatMessages.Configuration {
    var configuration = ChatMessages.Configuration(
      name: added.name, model: request.pick.model,
      // Only a model whose list says it takes one is sent an effort.
      effort: request.known == nil ? nil : request.effort, pictures: added.pictures)
    if request.purpose == .research { configuration.rounds = BrainPurpose.researchTurns }
    return configuration
  }

  /// The models taken out since Sosia started. A brain made before asks nothing more of one: words and pictures of the
  /// screen must stop going there at once, not at the next sleep.
  private static let removed = Mutex<Set<ConnectionID>>([])
  public static func stop(_ id: ConnectionID) { removed.withLock { _ = $0.insert(id) } }

  /// A model on this Mac may first have to be loaded, and reads a long prompt slowly.
  static let localPatience: Double = 300

  static func brain(
    _ configuration: ChatMessages.Configuration, for added: AddedModel, system: String, host: any ToolHost,
    key: @escaping @Sendable () -> String?
  ) -> APIBrain<ChatMessages> {
    let takesKey = added.takesKey
    let keyHeader: @Sendable (String) -> (name: String, value: String)? = { key in
      guard takesKey else { return nil }
      return (name: "authorization", value: "Bearer \(key)")
    }
    let transport = URLSessionTransport(
      url: added.address.appending(path: "chat/completions"),
      headers: ["content-type": "application/json", "accept": "text/event-stream"], keyHeader: keyHeader,
      patience: AddedModel.isThisMac(added.address) ? localPatience : nil)
    // The turn loop asks for a key before each request; "none" is never sent.
    let id = added.id
    let source: @Sendable () -> String? = {
      guard !removed.withLock({ $0.contains(id) }) else { return nil }
      return takesKey ? key() : "none"
    }
    return APIBrain(
      format: ChatMessages(configuration: configuration, tools: host.tools, system: system), host: host, key: source,
      transport: transport)
  }
}
