import Brain
import Foundation
import Synchronization

/// What gives Sosia tools for a service, such as a notes app or a tracker: a program of the owner's (plan 74), or the service
/// itself on the web (plan 85).
nonisolated struct Connector: Codable, Equatable, Sendable, Identifiable {
  var id: String
  var name: String
  /// A program, as the owner typed it. No shell runs it.
  var command = ""
  /// Or an address on the web.
  var web: URL?
  /// One Sosia is ready for, by its id there.
  var service: String?
  /// The address asks for a key.
  var signsIn = true
  var isOn = true
  /// Looks, and adds and changes, without asking. Only for a service Sosia is ready for: it knows which tool does which.
  var looksFreely = true
  var changesFreely = false
  var since: Date?

  init(id: String, name: String, command: String) { (self.id, self.name, self.command) = (id, name, command) }

  init(id: String = UUID().uuidString, name: String, web: URL, service: String? = nil, signsIn: Bool = true) {
    (self.id, self.name, self.web, self.service, self.signsIn) = (id, name, web, service, signsIn)
    since = .now
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func isSet(_ key: CodingKeys, or usual: Bool) -> Bool {
      (try? container.decodeIfPresent(Bool.self, forKey: key)) ?? usual
    }
    id = try container.decode(String.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    command = (try? container.decodeIfPresent(String.self, forKey: .command)) ?? ""
    web = try? container.decodeIfPresent(URL.self, forKey: .web)
    service = try? container.decodeIfPresent(String.self, forKey: .service)
    since = try? container.decodeIfPresent(Date.self, forKey: .since)
    (signsIn, isOn) = (isSet(.signsIn, or: true), isSet(.isOn, or: true))
    (looksFreely, changesFreely) = (isSet(.looksFreely, or: true), isSet(.changesFreely, or: false))
  }

  /// A program's secret as NAME=value, or all that belongs to a service's key, in the Keychain.
  var secret: APIKeyStore { APIKeyStore(service: "app.sosia.connector.\(id)", label: "Sosia: \(name)") }

  /// What one of its tools does. All that isn't on Sosia's own list asks.
  func doing(_ tool: String, with sent: JSONValue = [:]) -> Service.Doing {
    service.flatMap(Service.with)?.doing(tool, with: sent) ?? .other
  }

  /// What the line to it depends on: with another of these, a running one ends.
  fileprivate var line: [String] { [id, name, command, web?.absoluteString ?? ""] }
}

/// The connectors running now. Each starts when it is first wanted, and all end when Sosia sleeps.
actor ConnectorDesk {
  typealias Start = @Sendable (Connector) throws -> ConnectorClient
  private let start: Start
  /// Every one started and not yet closed, for quitting.
  private nonisolated let alive = Mutex<[ObjectIdentifier: ConnectorClient]>([:])
  /// Raised when they are closed: one still starting then isn't kept.
  private var closings = 0
  /// What of the last long answer the model hasn't seen, by connector.
  private var rest: [String: String] = [:]
  /// What each connector calls its things, by their ids, from its answers: a question shows a name, not an id.
  private var names: [String: [String: String]] = [:]
  private var open: [String: (connector: Connector, client: ConnectorClient, tools: [ConnectorClient.Tool])] = [:]

  init(
    start: @escaping Start = { connector in
      if let web = connector.web {
        let keys = ServiceKeys.shared
        let away: @Sendable () async -> Void = { await keys.turnedAway(connector) }
        return ConnectorClient(
          transport: WebTransport(url: web, turnedAway: away) { refused async throws(WebTransport.KeyProblem) in
            try await keys.key(for: connector, refused: refused)
          })
      }
      return try ConnectorClient.start(connector.command, setting: connector.secret.read())
    }
  ) { self.start = start }

  /// It, running, and its tools.
  func ready(_ connector: Connector, isStopped: @escaping @Sendable () -> Bool) async throws -> (
    client: ConnectorClient, tools: [ConnectorClient.Tool]
  ) {
    if let running = open[connector.id] {
      if running.connector.line == connector.line, await running.client.isOpen {
        return (running.client, running.tools)
      }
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
    let gone = open.filter { one in !kept.contains { $0.line == one.value.connector.line } }
    for key in gone.keys { (open[key], rest[key], names[key]) = (nil, nil, nil) }
    for one in gone.values { await end(one.client) }
  }

  /// The first piece of an answer, with the rest kept for when it is asked for.
  func firstPiece(of text: String, for id: String, limit: Int) -> String {
    rest[id] = nil
    guard text.count > limit else { return text }
    let cut = text.index(text.startIndex, offsetBy: limit)
    let left = String(text[cut...].prefix(Self.keptLimit))
    rest[id] = left
    return text[..<cut] + "\n…(\(left.count) more characters: action more)"
  }

  func nextPiece(for id: String, limit: Int) -> String? { rest[id].map { firstPiece(of: $0, for: id, limit: limit) } }

  private static let keptLimit = 400_000

  /// Keeps the names in an answer. `asked`: the id it was asked about, when it is about one thing.
  func learn(from answer: String, for id: String, asked: String? = nil) {
    guard answer.utf8.count <= 2_000_000, let value = JSONValue.parse(answer) else { return }
    var new = SentWords.names(in: value)
    if let asked, let name = value.object.flatMap(SentWords.name) { new[asked] = name }
    let old = names[id] ?? [:]
    names[id] = old.count > 5_000 ? new : old.merging(new) { $1 }
  }

  func names(for id: String) -> [String: String] { names[id] ?? [:] }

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

/// What the owner chose in the Connectors window.
nonisolated struct ConnectorChoices: Equatable, Sendable {
  var servers: [Connector]
  var home: HomeSetting

  var connectorsInUse: [Connector] { servers.filter(\.isOn) }
}
