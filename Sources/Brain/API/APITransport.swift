import Foundation

// One HTTP exchange with a maker's API (docs/research/claude-api-brain.md §2 and §8). A protocol, so the brain
// is tested against a fake.

/// The start of a reply: its status, how long the API asked to wait before a retry, and its body as lines.
struct APIResponse: Sendable {
  var status: Int
  var retryAfter: Duration?
  /// The API says whether trying again can help. Nil when it doesn't say.
  var shouldRetry: Bool?
  /// The body, split on line ends with the ends removed. Blank lines are kept: they end server-sent events.
  var lines: AsyncThrowingStream<String, any Error>

  init(
    status: Int, retryAfter: Duration? = nil, shouldRetry: Bool? = nil, lines: AsyncThrowingStream<String, any Error>
  ) {
    self.status = status
    self.retryAfter = retryAfter
    self.shouldRetry = shouldRetry
    self.lines = lines
  }
}

/// Gets one address with the key, such as a list of models. Returns the status and the body.
public typealias APIGet = @Sendable (_ url: URL, _ key: String) async throws -> (status: Int, body: Data)

protocol APITransport: Sendable {
  /// Posts the body with the key. Throws when the network fails before a reply starts. Cancelling the calling
  /// task ends the request and its lines.
  func post(_ body: Data, key: String) async throws -> APIResponse
}

/// An API has no reason to send Sosia elsewhere, and a redirect would take the key and the screen with it. So the
/// redirect itself is the reply, and the request fails.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  // The `async` form of this method crashes the Swift 6.4 compiler.
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

/// The real transport, over `URLSession`.
struct URLSessionTransport: APITransport {
  /// One for the app: a new brain is made at every start-over, and a session per brain would never be closed.
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    // Between bytes. The APIs send events while they work, so a long silence means the connection is gone.
    configuration.timeoutIntervalForRequest = 120
    return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
  }()

  /// Where it posts. Nil is an address that couldn't be made.
  let url: URL?
  /// The headers beside the key.
  let headers: [String: String]
  /// The key's header. Nil for a server that takes none.
  let keyHeader: @Sendable (_ key: String) -> (name: String, value: String)?
  /// How long the server may stay silent, in seconds: longer than `session`'s for a model on this Mac, which may first
  /// have to load. Nil for the session's.
  var patience: Double?

  func post(_ body: Data, key: String) async throws -> APIResponse {
    guard let url else { throw URLError(.badURL) }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = body
    if let patience { request.timeoutInterval = patience }
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    if let sent = keyHeader(key) { request.setValue(sent.value, forHTTPHeaderField: sent.name) }
    let (bytes, response) = try await Self.session.bytes(for: request)
    let http = response as? HTTPURLResponse
    func header(_ name: String) -> String? { http?.value(forHTTPHeaderField: name) }
    return APIResponse(
      status: http?.statusCode ?? 0,
      retryAfter: Self.retryAfter(header("retry-after-ms"), unit: 0.001) ?? Self.retryAfter(header("retry-after")),
      shouldRetry: header("x-should-retry").flatMap { Bool($0.lowercased()) }, lines: Self.lines(bytes))
  }

  /// A short read, such as a key's models, with the same settings: no cache and no cookies.
  static func get(_ url: URL, headers: [String: String]) async throws -> (status: Int, body: Data) {
    var request = URLRequest(url: url)
    request.timeoutInterval = 20
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    let (data, response) = try await session.data(for: request)
    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
  }

  /// A wait given as a number of `unit` seconds. Nil when missing, negative or not a number, such as a date.
  static func retryAfter(_ header: String?, unit: Double = 1) -> Duration? {
    guard let header, let number = Double(header.trimmingCharacters(in: .whitespaces)), number.isFinite, number >= 0,
      number * unit < 86_400
    else { return nil }
    let seconds = number * unit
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
