import Brain
import Foundation
import Network
import Synchronization

/// A site on this Mac alone, for the tests: it answers each request as `script` says, and keeps what it was asked.
nonisolated final class PretendSite: Sendable {
  struct Request: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: String
    var json: JSONValue { JSONValue.parse(body) ?? [:] }
    /// A form's fields, or those after the question mark.
    var form: [String: String] {
      let text = body.isEmpty ? path.split(separator: "?").dropFirst().joined() : body
      return (URLComponents(string: "?" + text)?.queryItems ?? []).reduce(into: [:]) { $0[$1.name] = $1.value }
    }
  }
  struct Answer: Sendable {
    var status = 200
    var headers: [String: String] = [:]
    var body = ""
    /// Never finishes: the line stays open.
    var hangs = false

    static func json(_ value: JSONValue, _ status: Int = 200, _ headers: [String: String] = [:]) -> Answer {
      Answer(status: status, headers: headers.merging(["Content-Type": "application/json"]) { $1 }, body: value.line)
    }
    static func events(_ text: String) -> Answer { Answer(headers: ["Content-Type": "text/event-stream"], body: text) }
  }

  let url: URL
  private let listener: NWListener
  private let asked = Mutex<[Request]>([])
  var requests: [Request] { asked.withLock { $0 } }

  init(_ script: @escaping @Sendable (Request, URL) -> Answer) async throws {
    let ways = NWParameters.tcp
    ways.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    let listener = try NWListener(using: ways)
    let queue = DispatchQueue(label: "app.sosia.tests.site")
    let (ports, sink) = AsyncStream<UInt16>.makeStream()
    let take = Mutex<(@Sendable (NWConnection) -> Void)?>(nil)
    listener.newConnectionHandler = { connection in take.withLock { $0 }?(connection) }
    listener.stateUpdateHandler = { [weak listener] state in
      if case .ready = state, let port = listener?.port { sink.yield(port.rawValue) }
    }
    listener.start(queue: queue)
    var port: UInt16 = 0
    for await one in ports {
      port = one
      break
    }
    self.listener = listener
    url = URL(string: "http://127.0.0.1:\(port)")!
    take.withLock { take in
      take = { [weak self] connection in
        connection.start(queue: queue)
        self?.read(connection, Data(), script)
      }
    }
  }

  deinit { listener.cancel() }

  private func read(_ connection: NWConnection, _ before: Data, _ script: @escaping @Sendable (Request, URL) -> Answer)
  {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isOver, _ in
      guard let self else { return connection.cancel() }
      let all = before + (data ?? Data())
      guard let request = Self.request(all) else {
        return isOver ? connection.cancel() : self.read(connection, all, script)
      }
      self.asked.withLock { $0.append(request) }
      let answer = script(request, self.url)
      var head = "HTTP/1.1 \(answer.status) X\r\nConnection: close\r\n"
      if !answer.hangs { head += "Content-Length: \(answer.body.utf8.count)\r\n" }
      for (name, value) in answer.headers { head += "\(name): \(value)\r\n" }
      connection.send(
        content: Data((head + "\r\n" + answer.body).utf8),
        completion: .contentProcessed { _ in if !answer.hangs { connection.cancel() } })
    }
  }

  private static func request(_ data: Data) -> Request? {
    guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
    let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
    let first = lines[0].split(separator: " ").map(String.init)
    let headers = lines.dropFirst().reduce(into: [String: String]()) { headers, line in
      guard let colon = line.firstIndex(of: ":") else { return }
      headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    let body = data[end.upperBound...]
    guard body.count >= Int(headers["content-length"] ?? "0") ?? 0, first.count == 3 else { return nil }
    return Request(method: first[0], path: first[1], headers: headers, body: String(decoding: body, as: UTF8.self))
  }
}
