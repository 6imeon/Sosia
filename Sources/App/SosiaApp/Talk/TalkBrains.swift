import Brain
import WidgetFacts

/// Which brain answers, and those that look for fares, do research and check what a video says.
extension Talk {
  static func chosen(_ store: SettingsStore) -> any Connection {
    let settings = store.settings
    return Connections.with(settings.connection, in: settings.connections())
  }

  /// The chosen connection, or `lender` in its place, and what it makes a brain from (plan 47).
  static func recipe(
    _ store: SettingsStore, _ catalog: ModelCatalog, purpose: BrainPurpose, tools: [String],
    in connections: [any Connection] = Connections.all, lender: (any Connection)? = nil
  ) -> (connection: any Connection, request: BrainRequest) {
    let settings = store.settings
    let connection = lender ?? Connections.with(settings.connection, in: settings.connections(after: connections))
    let id = connection.id
    var pick = settings.pick(for: connection)
    // The wait is the searching. Thinking longer would only add to it.
    if purpose == .fares || purpose == .watching { pick.effort = Effort.low.rawValue }
    let request = BrainRequest(
      pick: pick, known: catalog.entry(for: pick.model, on: id), purpose: purpose,
      quietTools: SosiaToolHost.terminalTools(tools), key: { APIKeyStore.store(for: id).read() },
      onModels: { models in Task { @MainActor in catalog.set(models, on: id) } },
      onUsage: { usage in Task { @MainActor in catalog.set(usage, on: id) } })
    return (connection, request)
  }

  /// The brain the settings choose (SPEC §7.1), for the conversation, a background task (plan 30) or a research
  /// session (plan 32).
  nonisolated static func makeBrain(
    _ store: SettingsStore, _ catalog: ModelCatalog, host: any ToolHost, purpose: BrainPurpose = .talk,
    in connections: [any Connection] = Connections.all, lender: (any Connection)? = nil
  ) async throws -> any Brain {
    let (connection, request) = await recipe(
      store, catalog, purpose: purpose, tools: host.tools.map(\.name), in: connections, lender: lender)
    return try await connection.makeBrain(request, host: host)
  }

  /// The brain that looks for flight prices (plan 60). It is always the owner's own model: Settings says the trip goes to
  /// its maker, so no other connection stands in.
  nonisolated static func makeFareBrain(
    _ store: SettingsStore, _ catalog: ModelCatalog, in connections: [any Connection] = Connections.all
  ) async throws -> any Brain {
    guard await recipe(store, catalog, purpose: .fares, tools: [], in: connections).connection.hasWebSearch else {
      throw WidgetTrouble("Your model can’t search the web, so I can’t look for prices.")
    }
    return try await makeBrain(store, catalog, host: NoTools(), purpose: .fares, in: connections)
  }

  /// A research session's brain. A connection that can't search the web borrows the first ready one that can, and
  /// its name comes with the brain so the owner hears who reads for them (plan 51).
  nonisolated static func makeResearchBrain(
    _ store: SettingsStore, _ catalog: ModelCatalog, host: any ToolHost,
    in connections: [any Connection] = Connections.all,
    hasKey: @escaping @Sendable (ConnectionID) -> Bool = { APIKeyStore.store(for: $0).hasKey }
  ) async throws -> (brain: any Brain, lentBy: String?) {
    let lender = try await searcher(store, in: connections, hasKey: hasKey)
    let brain = try await makeBrain(store, catalog, host: host, purpose: .research, in: connections, lender: lender)
    return (brain, lender?.name)
  }

  /// The brain that checks what a video says (plan 119), and who lent it, as for research.
  nonisolated static func makeWatchBrain(
    _ store: SettingsStore, _ catalog: ModelCatalog, in connections: [any Connection] = Connections.all,
    hasKey: @escaping @Sendable (ConnectionID) -> Bool = { APIKeyStore.store(for: $0).hasKey }
  ) async throws -> (brain: any Brain, lentBy: String?) {
    let lender = try await searcher(store, in: connections, hasKey: hasKey)
    let brain = try await makeBrain(
      store, catalog, host: NoTools(), purpose: .watching, in: connections, lender: lender)
    return (brain, lender?.name)
  }

  /// The connection that searches the web in the chosen one's place: nil when that one can itself.
  nonisolated static func searcher(
    _ store: SettingsStore, in connections: [any Connection] = Connections.all,
    hasKey: @escaping @Sendable (ConnectionID) -> Bool = { APIKeyStore.store(for: $0).hasKey }
  ) async throws -> (any Connection)? {
    let settings = await store.settings
    let chosen = Connections.with(settings.connection, in: settings.connections(after: connections))
    guard !chosen.hasWebSearch else { return nil }
    for lender in connections where lender.hasWebSearch {
      let isReady =
        switch lender.payment {
        case .key: hasKey(lender.id)
        case .plan: if case .ready = await lender.planState() { true } else { false }
        case .nothing: true
        }
      if isReady { return lender }
    }
    throw BrainFailure(
      "\(chosen.name) can't search the web, and no other connection in Sosia's settings that can is ready.")
  }
}
