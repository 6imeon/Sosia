import Foundation

// One HTTP exchange with the Messages API (docs/research/claude-api-brain.md §2 and §8). A protocol, so the brain
// is tested against a fake.

/// The start of a reply: its status, how long the API asked to wait before a retry, and its body as lines.
public struct MessagesReply: Sendable {
  public var status: Int
  public var retryAfter: Duration?
  /// The body, split on line ends with the ends removed. Blank lines are kept: they end server-sent events.
  public var lines: AsyncThrowingStream<String, any Error>

  public init(status: Int, retryAfter: Duration? = nil, lines: AsyncThrowingStream<String, any Error>) {
    self.status = status
    self.retryAfter = retryAfter
    self.lines = lines
  }
}

public protocol MessagesTransport: Sendable {
  /// Posts the body with the key. Throws when the network fails before a reply starts. Cancelling the calling
  /// task ends the request and its lines.
  func post(_ body: Data, key: String) async throws -> MessagesReply
}

/// The real transport, over `URLSession`.
public struct URLSessionMessagesTransport: MessagesTransport {
  /// One for the app: a new brain is made at every start-over, and a session per brain would never be closed.
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    // Between bytes. The API sends `ping` events while it works, so a long silence means the connection is gone.
    configuration.timeoutIntervalForRequest = 120
    return URLSession(configuration: configuration)
  }()

  public init() {}

  public func post(_ body: Data, key: String) async throws -> MessagesReply {
    guard let url = MessagesRequest.url else { throw URLError(.badURL) }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = body
    for (name, value) in MessagesRequest.headers { request.setValue(value, forHTTPHeaderField: name) }
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    let (bytes, response) = try await Self.session.bytes(for: request)
    let http = response as? HTTPURLResponse
    return MessagesReply(
      status: http?.statusCode ?? 0, retryAfter: Self.retryAfter(http?.value(forHTTPHeaderField: "retry-after")),
      lines: Self.lines(bytes))
  }

  /// The `retry-after` header in seconds, the only form the API sends. Nil when missing, negative or not a number.
  static func retryAfter(_ header: String?) -> Duration? {
    guard let header, let seconds = Double(header.trimmingCharacters(in: .whitespaces)), seconds.isFinite,
      seconds >= 0, seconds < 86_400
    else { return nil }
    return .milliseconds(Int((seconds * 1000).rounded()))
  }

  /// Splits the body into lines. `AsyncBytes.lines` would drop the blank lines that end each event.
  static func lines<Bytes: AsyncSequence & Sendable>(_ bytes: Bytes) -> AsyncThrowingStream<String, any Error>
  where Bytes.Element == UInt8 {
    AsyncThrowingStream { continuation in
      let task = Task {
        var line: [UInt8] = []
        do {
          for try await byte in bytes {
            if byte == 0x0A {
              if line.last == 0x0D { line.removeLast() }
              continuation.yield(String(decoding: line, as: UTF8.self))
              line.removeAll(keepingCapacity: true)
            } else {
              line.append(byte)
            }
          }
          if !line.isEmpty { continuation.yield(String(decoding: line, as: UTF8.self)) }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
}
