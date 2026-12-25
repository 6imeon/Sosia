import Brain
import Foundation
import Hands
import Safety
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
    for key in gone.keys { (open[key], rest[key]) = (nil, nil) }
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

  /// The owner changed the doors, in Settings or in Connectors: a connector that is shut ends now.
  func doorsChanged() async {
    let doors = parts.doors.current
    await parts.connectors.close(notIn: doors.connectorsInUse)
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
}
