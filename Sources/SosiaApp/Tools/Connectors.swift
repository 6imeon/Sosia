import Brain
import Foundation
import Hands
import Safety
import Synchronization

/// A program of the owner's that gives Sosia tools for a service, such as a notes app or a tracker (plan 74).
nonisolated struct Connector: Codable, Equatable, Sendable, Identifiable {
  var id: String
  var name: String
  /// As the owner typed it. No shell runs it.
  var command: String

  /// Its secret, as NAME=value, in the Keychain.
  var secret: APIKeyStore { APIKeyStore(service: "app.sosia.connector.\(id)", label: "Sosia: \(name)") }
}

/// The connectors running now. Each starts when it is first wanted, and all end when Sosia sleeps.
actor ConnectorDesk {
  typealias Start = @Sendable (Connector) throws -> ConnectorClient
  private let start: Start
  /// Every one started and not yet closed, for quitting.
  private nonisolated let alive = Mutex<[ObjectIdentifier: ConnectorClient]>([:])
  /// Raised when they are closed: one still starting then isn't kept.
  private var closings = 0
  private var open: [String: (connector: Connector, client: ConnectorClient, tools: [ConnectorClient.Tool])] = [:]

  init(
    start: @escaping Start = { connector in
      try ConnectorClient.start(connector.command, setting: connector.secret.read())
    }
  ) { self.start = start }

  /// It, running, and its tools.
  func ready(_ connector: Connector, isStopped: @escaping @Sendable () -> Bool) async throws -> (
    client: ConnectorClient, tools: [ConnectorClient.Tool]
  ) {
    if let running = open[connector.id] {
      if running.connector == connector, await running.client.isOpen { return (running.client, running.tools) }
      open[connector.id] = nil
      await end(running.client)
    }
    let client = try start(connector)
    alive.withLock { $0[ObjectIdentifier(client)] = client }
    let began = closings
    do {
      let tools = try await client.open(isStopped: isStopped)
      guard began == closings else { throw ConnectorClient.Failure.stopped }
      if let other = open.removeValue(forKey: connector.id) { await end(other.client) }
      open[connector.id] = (connector, client, tools)
      return (client, tools)
    } catch {
      await end(client)
      throw error
    }
  }

  func closeAll() async { await close(notIn: []) }

  /// Ends those the owner took out, changed or turned off.
  func close(notIn kept: [Connector]) async {
    closings += 1
    let gone = open.filter { !kept.contains($0.value.connector) }
    for key in gone.keys { open[key] = nil }
    for one in gone.values { await end(one.client) }
  }

  private func end(_ client: ConnectorClient) async {
    alive.withLock { $0[ObjectIdentifier(client)] = nil }
    await client.close()
  }

  nonisolated func endAll() {
    let all = alive.withLock { alive in
      defer { alive = [:] }
      return alive.values.map { $0 }
    }
    for client in all { client.kill() }
  }
}

nonisolated extension SosiaToolHost {
  func endConnectors() { parts.connectors.endAll() }

  /// The owner changed the doors in Settings: a connector that is shut ends now.
  func doorsChanged() async {
    let doors = parts.doors.current
    await parts.connectors.close(notIn: doors.shut.contains("connector") ? [] : doors.servers)
    // Read again: ending a connector takes a while, and the owner may have changed more.
    await parts.home.use(parts.doors.current.home.inUse)
  }

  /// Why something can't be sent at all: a password by its name or in a text, or a number that would be changed on its way.
  static func unsendable(_ value: JSONValue, named name: String = "") -> String? {
    if let text = value.string {
      let isSecret = name.contains(
        /(?i)pass_?-?(word|code|phrase)|^(pin|cvv|cvc|secret|token)$|(api|secret|private|access)_?-?(key|token)/)
      return (isSecret && !text.isEmpty) || Notebook.holdsSecret(text)
        ? "that holds a password or a key; the user does that step" : nil
    }
    if let number = value.number, abs(number) >= 9_007_199_254_740_992 {
      return "a number that long would be changed on its way; send it as text"
    }
    if let list = value.array { return list.lazy.compactMap { unsendable($0, named: name) }.first }
    return value.object?.lazy.compactMap { unsendable($0.value, named: $0.key) }.first
  }

  /// As much of what is sent as a question can show whole.
  static let sentLimit = 1_200

  /// The `connector` tool: what one can do, or one thing done with it. Each one done asks, with all that is sent.
  func connector(_ args: ToolArgs) async throws -> ToolResult {
    let doors = parts.doors.current
    guard let action = try args.choice("action", from: ["tools", "call"]), let name = try args.string("name") else {
      throw Failure("bad_args: action and name are required")
    }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    guard let connector = doors.servers.first(where: { $0.name.compare(name, options: options) == .orderedSame }) else {
      throw Failure("not_found: the user has no connector called \(name)")
    }
    do {
      let (client, tools) = try await parts.connectors.ready(connector, isStopped: isStopped)
      if action == "tools" {
        return came(Self.list(tools), from: connector.name, limit: Self.toolListLimit)
      }
      guard let wanted = try args.string("tool"), let tool = tools.first(where: { $0.name == wanted }) else {
        throw Failure("not_found: \(connector.name) has no such tool; see action tools")
      }
      let sent = try args.object("arguments") ?? [:]
      let shown = sent.object?.isEmpty == false ? sent.line : ""
      guard shown.count <= Self.sentLimit else {
        throw Failure("bad_args: arguments are at most \(Self.sentLimit) characters, so the user can read all of them")
      }
      guard !Scripts.hasHidden(shown), !Scripts.hasHidden(tool.name) else {
        return .error("blocked: there are hidden characters in it")
      }
      if let why = Self.unsendable(sent) { return .error("blocked: \(why)") }
      var why = try isFromScreen(shown, args) ? "From the screen, not from you. " : ""
      switch RiskRules.evaluate(ProposedAction(.type(shown), because: .user), safetyContext()) {
      case .block(let reason): return .error("blocked: \(reason)")
      case .confirm(_, _, let reason): why += reason.prefix(1).uppercased() + reason.dropFirst() + ". "
      case .allow: break
      }
      let summary =
        why
        + "Let “\(connector.name)” do \(tool.name)" + (shown.isEmpty ? "?" : ", sending this?\n\(shown)")
      if let no = await refused(
        "connector", summary, button: "Allow", reason: "it goes to another service",
        hash: [connector.id, connector.command, tool.name, shown])
      {
        return no
      }
      // Shut in Settings while the question waited.
      guard parts.doors.current.servers.contains(connector), !parts.doors.current.shut.contains("connector") else {
        throw Failure("off: the user has turned this off")
      }
      let answer: (text: String, isError: Bool)
      do { answer = try await client.call(tool.name, sent, isStopped: isStopped) } catch ConnectorClient.Failure.failed(
        let why) where !why.hasPrefix("it said")
      {
        return came(
          why + ". It may have been done all the same: check before trying again", from: connector.name, failed: true)
      } catch ConnectorClient.Failure.stopped {
        return .notDone(
          StopController.Halt.stopped.words + " It may have been done all the same: check before trying again.")
      }
      if !answer.isError { did("\(tool.name) with \(connector.name)", in: nil) }
      return came(answer.text, from: connector.name, failed: answer.isError)
    } catch ConnectorClient.Failure.stopped {
      return .notDone(StopController.Halt.stopped.words)
    } catch ConnectorClient.Failure.failed(let why) {
      return came(why, from: connector.name, failed: true)
    }
  }

  static let toolListLimit = 14_000

  static func list(_ tools: [ConnectorClient.Tool]) -> String {
    tools.map { tool in
      "\(tool.name): \(Notebook.oneLine(String(tool.about.prefix(300)))) \(tool.input.line.prefix(1_500))"
    }.joined(separator: "\n")
  }
}
