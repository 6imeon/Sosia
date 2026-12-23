import Foundation
import Network
import Synchronization
import Testing

/// A small web server on this Mac, giving every request the same reply.
final class LocalServer: Sendable {
  private let listener: NWListener
  private let heard = Mutex<[String]>([])
  private let ready = AsyncStream<UInt16>.makeStream()

  /// Each request's first bytes: its line and headers.
  var requests: [String] { heard.withLock { $0 } }

  init(reply: @escaping @Sendable (_ request: String) -> String) throws {
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    listener = try NWListener(using: parameters)
    listener.stateUpdateHandler = { [listener, ready] state in
      if case .ready = state, let port = listener.port { ready.continuation.yield(port.rawValue) }
    }
    listener.newConnectionHandler = { [weak self] connection in
      connection.start(queue: .global())
      connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
        let request = String(decoding: data ?? Data(), as: UTF8.self)
        self?.heard.withLock { $0.append(request) }
        connection.send(content: Data(reply(request).utf8), completion: .contentProcessed { _ in connection.cancel() })
      }
    }
    listener.start(queue: .global())
  }

  func url(_ path: String, host: String = "127.0.0.1") async throws -> URL {
    for await port in ready.stream { return try #require(URL(string: "http://\(host):\(port)\(path)")) }
    throw URLError(.cannotConnectToHost)
  }

  func stop() { listener.cancel() }
}
