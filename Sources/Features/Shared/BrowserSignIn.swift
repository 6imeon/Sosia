import CryptoKit
import Foundation
import Network
import Security
import Synchronization

// Signing in to something in the owner's browser, with the answer sent to this Mac alone: Home Assistant (plan 82) and the
// connectors (plan 85).

nonisolated enum SignInFailure: Error, Equatable {
  /// In words for the owner.
  case failed(String)
  /// The key no longer opens it: signed out there, or not used for a long time.
  case signedOut
}

nonisolated enum BrowserSignIn {
  static func challenge(_ proof: String) -> String { web64(Data(SHA256.hash(data: Data(proof.utf8)))) }

  static func post(_ url: URL, _ form: [String: String]) async throws -> (Int, Data) {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    var plain = CharacterSet.alphanumerics
    plain.insert(charactersIn: "-._~")
    request.httpBody = Data(
      form.sorted { $0.key < $1.key }.map { key, value in
        "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")"
      }.joined(separator: "&").utf8)
    return try await fetch(request)
  }

  static func get(_ url: URL) async throws -> (Int, Data) {
    try await fetch(URLRequest(url: url, timeoutInterval: 10))
  }

  static func fetch(_ request: URLRequest) async throws -> (Int, Data) {
    let (response, data) = try await exchange(request)
    return (response.statusCode, data)
  }

  /// No cookies, no redirects, and at most a megabyte: what comes back is only ever a few lines.
  static func exchange(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
    let session = URLSession(configuration: .ephemeral, delegate: NoDetours(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (bytes, response) = try await session.bytes(for: request)
    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    var data = Data()
    for try await byte in bytes {
      data.append(byte)
      if data.count > 1_000_000 { throw URLError(.dataLengthExceedsMaximum) }
    }
    return (response, data)
  }

  static func random() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw SignInFailure.failed("this Mac gave no random number")
    }
    return web64(Data(bytes))
  }

  private static func web64(_ data: Data) -> String {
    data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
  }
}

/// The key goes to the address it is for and nowhere it points to.
nonisolated final class NoDetours: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

/// Listens on this Mac alone, for as long as the owner signs in, for the browser to bring the answer.
nonisolated final class AnswerDesk: Sendable {
  private struct State {
    var waiter: CheckedContinuation<String, any Error>?
    var expected: String?
    var sender: Sender?
    var result: Result<String, SignInFailure>?
  }
  /// Who the answer must say it is from (RFC 9207), and whether it must say so at all.
  struct Sender: Equatable {
    var name: String
    var isSaid: Bool
  }
  private let service: String
  private let state = Mutex(State())
  /// The owner's orb, for the page the browser ends on: a PNG with its glow. Nil until it is drawn.
  static let orb = Mutex<Data?>(nil)
  private let listener: NWListener
  private let queue = DispatchQueue(label: "app.sosia.signin")

  init(for service: String) throws {
    self.service = service
    let ways = NWParameters.tcp
    ways.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    listener = try NWListener(using: ways)
    listener.newConnectionHandler = { [weak self] connection in self?.answer(connection) }
  }

  func port() async throws -> UInt16 {
    let (states, sink) = AsyncStream<UInt16?>.makeStream()
    listener.stateUpdateHandler = { [listener] now in
      switch now {
      case .ready: sink.yield(listener.port?.rawValue)
      case .failed, .cancelled: sink.yield(nil)
      default: break
      }
    }
    listener.start(queue: queue)
    for await port in states {
      guard let port else { break }
      return port
    }
    throw SignInFailure.failed("Sosia couldn't listen for the answer")
  }

  func code(for expected: String, from sender: Sender? = nil, within limit: Duration) async throws -> String {
    state.withLock { ($0.expected, $0.sender) = (expected, sender) }
    let clock = Task {
      try await Task.sleep(for: limit)
      end(
        .failure(
          .failed(
            "no answer came within five minutes. If the page got stuck, turn off your pop-up blocker and try again")))
    }
    defer { clock.cancel() }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        let ready = state.withLock { state -> Result<String, SignInFailure>? in
          if state.result == nil { state.waiter = continuation }
          return state.result
        }
        if let ready { continuation.resume(with: ready) }
      }
    } onCancel: {
      end(.failure(.failed("it was stopped")))
    }
  }

  private func end(_ result: Result<String, SignInFailure>) {
    let waiter = state.withLock { state in
      if state.result == nil { state.result = result }
      let waiter = state.waiter
      state.waiter = nil
      return waiter
    }
    waiter?.resume(with: result)
  }

  func close() { listener.cancel() }

  private func answer(_ connection: NWConnection) {
    connection.start(queue: queue)
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, _, _ in
      guard let self else { return connection.cancel() }
      let line = data.map { String(decoding: $0, as: UTF8.self) }?.split(separator: "\r\n").first.map(String.init) ?? ""
      let (expected, sender) = state.withLock { ($0.expected, $0.sender) }
      let result = Self.read(line, expected: expected, sender: sender, service: service)
      let page =
        switch result {
        case .success:
          Self.page("Sosia is connected to \(Self.plain(service))", "You can close this page and go back to Sosia.")
        case .failure: Self.page("Sosia wasn’t connected", "You can close this page and try again from Sosia.")
        case nil: Self.page("Not here", "", "")
        }
      let head =
        "HTTP/1.1 \(result == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\n"
        + "Content-Length: \(page.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n"
        + "Connection: close\r\n\r\n"
      connection.send(
        content: Data((head + page).utf8), contentContext: .finalMessage, isComplete: true,
        completion: .contentProcessed { _ in connection.cancel() })
      if let result { end(result) }
    }
  }

  /// The name may be the owner's own words: they aren't to be read as HTML.
  private static func plain(_ text: String) -> String {
    text.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
  }

  static func page(_ title: String, _ words: String) -> String {
    let orb = orb.withLock { $0 }.map { "<img alt='' src='data:image/png;base64,\($0.base64EncodedString())'>" } ?? ""
    return page(title, words, orb)
  }

  private static func page(_ title: String, _ words: String, _ orb: String) -> String {
    "<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content='width=device-width'><title>Sosia</title>"
      + "<style>:root{color-scheme:light dark}body{font:17px/1.5 -apple-system,system-ui;margin:0;min-height:100vh;display:"
      + "grid;place-content:center;justify-items:center;text-align:center;background:light-dark(#F6F7FB,#1E2027);color:"
      + "light-dark(#14171F,#F1F3F8)}img{width:190px;height:190px}h1{font-size:24px;font-weight:650;margin:0 0 4px}p{margin:0;"
      + "opacity:.75}@media(prefers-reduced-motion:no-preference){img{animation:b 7s ease-in-out infinite}"
      + "@keyframes b{50%{transform:scale(1.03)}}}</style>\(orb)<h1>\(title)</h1><p>\(words)</p>"
  }

  /// The browser's first line. Nil: something else came by, such as a request for an icon or without the right mark.
  static func read(_ line: String, expected: String?, sender: Sender? = nil, service: String = "It") -> Result<
    String, SignInFailure
  >? {
    let words = line.split(separator: " ")
    guard words.count == 3, words[0] == "GET", let expected,
      let parts = URLComponents(string: String(words[1])), parts.path == "/callback"
    else { return nil }
    func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
    guard value("state") == expected else { return nil }
    // Checked before anything else it says is believed.
    if let sender {
      let from = value("iss")
      guard from == sender.name || (from == nil && !sender.isSaid) else {
        return .failure(.failed("the answer didn't come from \(service)"))
      }
    }
    if let code = value("code"), !code.isEmpty { return .success(code) }
    return .failure(.failed("\(service) said no"))
  }
}
