import Brain
import CryptoKit
import Foundation
import Network
import Security
import Synchronization

/// The Home Assistant the owner signed in to. Its key is in the Keychain, not here.
nonisolated struct HomeAccount: Codable, Equatable, Sendable {
  var url: URL
  /// What Sosia called itself when it signed in: a key is renewed only under the same name.
  var client: String
  /// The networks it was signed in on, or that the owner allowed since. A plain http address is used on no other: a café may
  /// have a machine at the same one.
  var networks: Set<String> = []

  init(url: URL, client: String, networks: Set<String> = []) {
    (self.url, self.client, self.networks) = (url, client, networks)
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    url = try container.decode(URL.self, forKey: .url)
    client = try container.decode(String.self, forKey: .client)
    networks = (try? container.decodeIfPresent(Set<String>.self, forKey: .networks)) ?? []
  }

  /// Whether the key may be sent from here.
  func isHere(_ now: Set<String> = HomeNetwork.marks()) -> Bool {
    guard url.scheme == "http", let host = url.host() else { return true }
    return HomeAddress.isThisMac(host) || !networks.isDisjoint(with: now)
  }

  static let key = APIKeyStore(service: "app.sosia.home", label: "Sosia: Home Assistant")
}

/// Signs in to Home Assistant in the owner's browser (plan 82): OAuth with PKCE, the answer sent to this Mac alone.
nonisolated enum HomeSignIn {
  enum Failure: Error, Equatable {
    /// In words for Settings.
    case failed(String)
    /// The key no longer opens it: signed out there, or not used for a long time.
    case signedOut
  }

  struct Keys: Equatable, Sendable {
    var access: String
    var renew: String?
  }

  static let limit: Duration = .seconds(300)

  /// Opens the page and waits for the owner. Gives the account and its renewable key.
  static func signIn(to url: URL, open: @escaping @Sendable (URL) -> Void) async throws -> (HomeAccount, String) {
    // Before the browser opens, and before anything is typed there: is it a Home Assistant at all?
    let (status, said) = try await get(url.appending(path: "auth/providers"))
    guard status == 200, JSONValue.parse(String(decoding: said, as: UTF8.self))?["providers"] != nil else {
      throw Failure.failed("what answers there isn't Home Assistant, or its address is another")
    }
    let desk = try AnswerDesk()
    defer { desk.close() }
    let port = try await desk.port()
    let client = "http://127.0.0.1:\(port)/"
    let (proof, state) = (try random(), try random())
    guard let page = page(at: url, client: client, state: state, proof: proof) else {
      throw Failure.failed("that address can't be used")
    }
    open(page)
    let code = try await desk.code(for: state, within: limit)
    let keys = try await keys(
      at: url,
      ["grant_type": "authorization_code", "code": code, "client_id": client, "code_verifier": proof])
    guard let renew = keys.renew else { throw Failure.failed("Home Assistant gave no key to keep") }
    return (HomeAccount(url: url, client: client, networks: HomeNetwork.marks()), renew)
  }

  static func page(at url: URL, client: String, state: String, proof: String) -> URL? {
    var parts = URLComponents(url: url.appending(path: "auth/authorize"), resolvingAgainstBaseURL: false)
    parts?.queryItems = [
      URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: client),
      URLQueryItem(name: "redirect_uri", value: client + "callback"), URLQueryItem(name: "state", value: state),
      URLQueryItem(name: "code_challenge", value: challenge(proof)),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
    ]
    return parts?.url
  }

  static func challenge(_ proof: String) -> String { web64(Data(SHA256.hash(data: Data(proof.utf8)))) }

  /// A key for the next half hour.
  static func renew(_ account: HomeAccount, with key: String) async throws -> String {
    try await keys(
      at: account.url, ["grant_type": "refresh_token", "refresh_token": key, "client_id": account.client]
    ).access
  }

  /// Asks Home Assistant to forget the key. It says yes whatever it did.
  static func signOut(_ account: HomeAccount, with key: String) async {
    _ = try? await post(account.url.appending(path: "auth/revoke"), ["token": key])
  }

  private static func keys(at url: URL, _ form: [String: String]) async throws -> Keys {
    let (status, body) = try await post(url.appending(path: "auth/token"), form)
    let said = JSONValue.parse(String(decoding: body, as: UTF8.self))
    guard status == 200, let access = said?["access_token"]?.string else {
      // Only a plain no is the end of the key. Anything else may pass.
      switch said?["error"]?.string {
      case "invalid_grant", "invalid_request": throw Failure.signedOut
      case "access_denied": throw Failure.failed("Home Assistant doesn't let this user in from here")
      default: break
      }
      throw Failure.failed("Home Assistant answered \(status)")
    }
    return Keys(access: access, renew: said?["refresh_token"]?.string)
  }

  private static func post(_ url: URL, _ form: [String: String]) async throws -> (Int, Data) {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var plain = CharacterSet.alphanumerics
    plain.insert(charactersIn: "-._~")
    request.httpBody = Data(
      form.sorted { $0.key < $1.key }.map { key, value in
        "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")"
      }.joined(separator: "&").utf8)
    return try await fetch(request)
  }

  private static func get(_ url: URL) async throws -> (Int, Data) {
    try await fetch(URLRequest(url: url, timeoutInterval: 10))
  }

  private static func fetch(_ request: URLRequest) async throws -> (Int, Data) {
    let session = URLSession(configuration: .ephemeral, delegate: NoDetours(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
  }

  private static func random() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw Failure.failed("this Mac gave no random number")
    }
    return web64(Data(bytes))
  }

  private static func web64(_ data: Data) -> String {
    data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
  }
}

/// The key goes to the address the owner gave and nowhere it points to.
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
    var result: Result<String, HomeSignIn.Failure>?
  }
  private let state = Mutex(State())
  private let listener: NWListener
  private let queue = DispatchQueue(label: "app.sosia.home.signin")

  init() throws {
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
    throw HomeSignIn.Failure.failed("Sosia couldn't listen for the answer")
  }

  func code(for expected: String, within limit: Duration) async throws -> String {
    state.withLock { $0.expected = expected }
    let clock = Task {
      try await Task.sleep(for: limit)
      end(.failure(.failed("nobody signed in within five minutes")))
    }
    defer { clock.cancel() }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        let ready = state.withLock { state -> Result<String, HomeSignIn.Failure>? in
          if state.result == nil { state.waiter = continuation }
          return state.result
        }
        if let ready { continuation.resume(with: ready) }
      }
    } onCancel: {
      end(.failure(.failed("it was stopped")))
    }
  }

  private func end(_ result: Result<String, HomeSignIn.Failure>) {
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
      let result = Self.read(line, expected: state.withLock { $0.expected })
      let words =
        switch result {
        case .success: "Sosia is signed in. You can close this page."
        case .failure: "Sosia wasn't signed in. You can close this page and try again."
        case nil: "Not here."
        }
      let page =
        "<!doctype html><meta charset=utf-8><title>Sosia</title><body style='font:17px -apple-system;margin:20vh auto;"
        + "max-width:24em;text-align:center'>\(words)"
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

  /// The browser's first line. Nil: something else came by, such as a request for an icon or without the right mark.
  static func read(_ line: String, expected: String?) -> Result<String, HomeSignIn.Failure>? {
    let words = line.split(separator: " ")
    guard words.count == 3, words[0] == "GET", let expected,
      let parts = URLComponents(string: String(words[1])), parts.path == "/callback"
    else { return nil }
    func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
    guard value("state") == expected else { return nil }
    if let code = value("code"), !code.isEmpty { return .success(code) }
    return .failure(.failed("Home Assistant said no"))
  }
}
