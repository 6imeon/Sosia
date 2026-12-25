import Brain
import Foundation

/// What lets Sosia into one service, with all that belongs to it. In the Keychain, nowhere else.
nonisolated struct ServiceKey: Codable, Equatable, Sendable {
  /// What Sosia is called there.
  var client: String
  var token: URL
  var revoke: URL?
  /// The address the key is for.
  var resource: String?
  var access: String
  var renew: String?
  var until: Date?
}

/// Signs in to a connector on the web (plan 85), as the Model Context Protocol of 2026-07-28 asks: the server says where its
/// sign-in is, and Sosia registers there, opens the browser and swaps the answer for a key.
nonisolated enum ServiceSignIn {
  typealias Failure = SignInFailure

  /// Where and how to sign in, as the server and its sign-in say.
  struct Door: Equatable, Sendable {
    var resource: String
    var issuer: String
    /// The answer always names who sent it.
    var isNamed: Bool
    var authorize: URL
    var token: URL
    var register: URL?
    var revoke: URL?
    var scope: String?
  }

  static let limit: Duration = .seconds(300)

  /// Nil: the server is open to all, and there is nothing to sign in to.
  static func signIn(to url: URL, named name: String, open: @escaping @Sendable (URL) -> Void) async throws
    -> ServiceKey?
  {
    guard let door = try await door(of: url, named: name) else { return nil }
    let desk = try AnswerDesk(for: name)
    defer { desk.close() }
    let back = "http://127.0.0.1:\(try await desk.port())/callback"
    guard let register = door.register else {
      throw Failure.failed("\(name) takes only apps it already knows")
    }
    let client = try await client(at: register, back: back, scope: door.scope, name)
    let (proof, state) = (try BrowserSignIn.random(), try BrowserSignIn.random())
    guard let page = page(door, client: client, back: back, state: state, proof: proof) else {
      throw Failure.failed("\(name)’s sign-in page can't be opened")
    }
    open(page)
    let code = try await desk.code(
      for: state, from: .init(name: door.issuer, isSaid: door.isNamed), within: limit)
    return try await key(
      at: door.token,
      [
        "grant_type": "authorization_code", "code": code, "client_id": client, "code_verifier": proof,
        "redirect_uri": back, "resource": door.resource,
      ], client: client, revoke: door.revoke, resource: door.resource, name)
  }

  // MARK: Finding the door

  static func door(of url: URL, named name: String) async throws -> Door? {
    var knock = URLRequest(url: url, timeoutInterval: 15)
    knock.httpMethod = "POST"
    knock.setValue("application/json", forHTTPHeaderField: "Content-Type")
    knock.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    knock.httpBody = Data(
      (["jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": [:]] as JSONValue).line.utf8)
    let (answer, _) = try await BrowserSignIn.exchange(knock)
    guard answer.statusCode == 401 else { return nil }
    let said = answer.value(forHTTPHeaderField: "WWW-Authenticate") ?? ""
    let about = try await about(url, said, name)
    guard let resource = about["resource"]?.string, covers(resource, url),
      let issuer = about["authorization_servers"]?.array?.first?.string, let home = URL(string: issuer),
      isSafe(home, for: url)
    else { throw Failure.failed("\(name) doesn't say how to sign in") }
    let scope = parameter("scope", in: said) ?? words(about["scopes_supported"])
    for place in places("oauth-authorization-server", home) + places("openid-configuration", home) + [
      home.appending(path: ".well-known/openid-configuration")
    ] {
      guard let one = try? await json(place), one["issuer"]?.string == issuer else { continue }
      func link(_ key: String) -> URL? {
        one[key]?.string.flatMap(URL.init(string:)).flatMap { isSafe($0, for: url) ? $0 : nil }
      }
      guard let authorize = link("authorization_endpoint"), let token = link("token_endpoint"),
        one["code_challenge_methods_supported"]?.array?.contains("S256") == true
      else { break }
      // Some services give a key that can be renewed only when asked for one.
      let stays = one["scopes_supported"]?.array?.contains("offline_access") == true
      let asked = scope.map { stays && !$0.contains("offline_access") ? $0 + " offline_access" : $0 }
      return Door(
        resource: resource, issuer: issuer,
        isNamed: one["authorization_response_iss_parameter_supported"]?.bool == true, authorize: authorize,
        token: token, register: link("registration_endpoint"), revoke: link("revocation_endpoint"), scope: asked)
    }
    throw Failure.failed("\(name)’s sign-in isn't one Sosia can use safely")
  }

  private static func about(_ url: URL, _ said: String, _ name: String) async throws -> JSONValue {
    let named = parameter("resource_metadata", in: said).flatMap(URL.init(string:)).flatMap {
      isSafe($0, for: url) ? $0 : nil
    }
    for place in [named].compactMap({ $0 }) + places("oauth-protected-resource", url) {
      if let one = try? await json(place), one["authorization_servers"] != nil { return one }
    }
    throw Failure.failed("\(name) doesn't say how to sign in")
  }

  /// Where a site keeps such a note: under its own path first, then at its root.
  static func places(_ note: String, _ url: URL) -> [URL] {
    guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [] }
    let path = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
    (parts.query, parts.fragment) = (nil, nil)
    return (path.isEmpty ? [""] : [path, ""]).compactMap { path in
      parts.path = "/.well-known/\(note)\(path)"
      return parts.url
    }
  }

  /// `key="value"` in a WWW-Authenticate header.
  static func parameter(_ key: String, in header: String) -> String? {
    for match in header.matches(of: /([A-Za-z_]+)="([^"]*)"/) where match.1 == key { return String(match.2) }
    return nil
  }

  private static func words(_ list: JSONValue?) -> String? {
    let words = (list?.array ?? []).compactMap(\.string)
    return words.isEmpty ? nil : words.joined(separator: " ")
  }

  /// A key is asked for only for the address the owner connects: its own, or the root of the same site.
  static func covers(_ resource: String, _ url: URL) -> Bool {
    guard let one = URL(string: resource) else { return false }
    return one.scheme == url.scheme && one.host() == url.host() && one.port == url.port
      && (one.path().isEmpty || one.path() == "/" || url.path().hasPrefix(one.path()))
  }

  /// Only `https`, and never an address inside the home or this Mac that the owner didn't give: a server could otherwise have
  /// Sosia ask things of them.
  static func isSafe(_ link: URL, for given: URL) -> Bool {
    guard let host = link.host(), link.user() == nil else { return false }
    if link.scheme == given.scheme, host == given.host(), link.port == given.port { return true }
    return link.scheme == "https" && !isInside(host)
  }

  static func isInside(_ host: String) -> Bool {
    let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
    if !name.contains(".") || name.contains(":") { return true }
    if name.hasSuffix(".local") || name.hasSuffix(".localhost") || name.hasSuffix(".internal") { return true }
    // Any address in numbers: a real service has a name.
    return name.wholeMatch(of: /[0-9.]+/) != nil
  }

  private static func json(_ url: URL) async throws -> JSONValue {
    let (status, data) = try await BrowserSignIn.get(url)
    guard status == 200, let said = JSONValue.parse(String(decoding: data, as: UTF8.self)) else {
      throw URLError(.badServerResponse)
    }
    return said
  }

  // MARK: Going through it

  private static func client(at url: URL, back: String, scope: String?, _ name: String) async throws -> String {
    var body: [String: JSONValue] = [
      "client_name": "Sosia", "client_uri": "https://github.com/6imeon/Sosia", "redirect_uris": [.string(back)],
      "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
      "token_endpoint_auth_method": "none", "application_type": "native",
    ]
    if let scope { body["scope"] = .string(scope) }
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(JSONValue.object(body).line.utf8)
    let (status, data) = try await BrowserSignIn.fetch(request)
    guard (200..<300).contains(status),
      let client = JSONValue.parse(String(decoding: data, as: UTF8.self))?["client_id"]?.string
    else { throw Failure.failed("\(name) didn't take Sosia as an app (\(status))") }
    return client
  }

  static func page(_ door: Door, client: String, back: String, state: String, proof: String) -> URL? {
    var parts = URLComponents(url: door.authorize, resolvingAgainstBaseURL: false)
    let given = parts?.queryItems ?? []
    parts?.queryItems =
      given
      + [
        URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: client),
        URLQueryItem(name: "redirect_uri", value: back), URLQueryItem(name: "state", value: state),
        URLQueryItem(name: "code_challenge", value: BrowserSignIn.challenge(proof)),
        URLQueryItem(name: "code_challenge_method", value: "S256"),
        URLQueryItem(name: "resource", value: door.resource),
      ] + (door.scope.map { [URLQueryItem(name: "scope", value: $0)] } ?? [])
    return parts?.url
  }

  private static func key(
    at url: URL, _ form: [String: String], client: String, revoke: URL?, resource: String?, old: String? = nil,
    _ name: String
  ) async throws -> ServiceKey {
    let (status, data) = try await BrowserSignIn.post(url, form)
    let said = JSONValue.parse(String(decoding: data, as: UTF8.self))
    guard status == 200, let access = said?["access_token"]?.string, !access.isEmpty else {
      // Only a plain no is the end of the key. Anything else may pass.
      // The last two are GitHub's own words for the first two.
      let ends = [
        "invalid_grant", "invalid_client", "unauthorized_client", "bad_refresh_token", "incorrect_client_credentials",
      ]
      if ends.contains(said?["error"]?.string ?? "") {
        throw Failure.signedOut
      }
      throw Failure.failed("\(name) gave no key (\(status))")
    }
    return ServiceKey(
      client: client, token: url, revoke: revoke, resource: resource, access: access,
      renew: said?["refresh_token"]?.string ?? old,
      until: said?["expires_in"]?.number.map { Date(timeIntervalSinceNow: $0) })
  }

  static func renew(_ key: ServiceKey, _ name: String) async throws -> ServiceKey {
    guard let renew = key.renew else { throw Failure.signedOut }
    var form = ["grant_type": "refresh_token", "refresh_token": renew, "client_id": key.client]
    if let resource = key.resource { form["resource"] = resource }
    return try await self.key(
      at: key.token, form, client: key.client, revoke: key.revoke, resource: key.resource, old: renew, name)
  }

  /// Asks the service to forget the key. The long-lived one takes the other with it.
  static func signOut(_ key: ServiceKey) async {
    guard let revoke = key.revoke else { return }
    _ = try? await BrowserSignIn.post(revoke, ["token": key.renew ?? key.access, "client_id": key.client])
  }

  // MARK: With a code

  struct Code: Equatable, Sendable {
    /// What the owner types.
    var words: String
    var page: URL
    /// What Sosia asks with, how often in seconds, and until when.
    var device: String
    var wait: Double
    var until: Date
  }

  static func code(client: String, at start: URL, scope: String, _ name: String) async throws -> Code {
    let (status, data) = try await BrowserSignIn.post(start, ["client_id": client, "scope": scope])
    let said = JSONValue.parse(String(decoding: data, as: UTF8.self))
    guard status == 200, let words = said?["user_code"]?.string, words.count <= 20,
      let page = said?["verification_uri"]?.string.flatMap(URL.init(string:)), isSafe(page, for: start),
      let device = said?["device_code"]?.string
    else { throw Failure.failed("\(name) gave no code") }
    return Code(
      words: words, page: page, device: device, wait: max(1, said?["interval"]?.number ?? 5),
      until: Date(timeIntervalSinceNow: min(900, said?["expires_in"]?.number ?? 900)))
  }

  /// Asks, as often as the service allows, whether the owner has typed it.
  static func key(for code: Code, client: String, at token: URL, _ name: String) async throws -> ServiceKey {
    var wait = code.wait
    while Date.now < code.until {
      try await Task.sleep(for: .seconds(wait))
      let (_, data) = try await BrowserSignIn.post(
        token,
        [
          "client_id": client, "device_code": code.device, "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        ])
      let said = JSONValue.parse(String(decoding: data, as: UTF8.self))
      if let access = said?["access_token"]?.string, !access.isEmpty {
        return ServiceKey(
          client: client, token: token, access: access, renew: said?["refresh_token"]?.string,
          until: said?["expires_in"]?.number.map { Date(timeIntervalSinceNow: $0) })
      }
      switch said?["error"]?.string {
      case "authorization_pending": break
      case "slow_down": wait = max(wait + 5, said?["interval"]?.number ?? 0)
      case "access_denied": throw Failure.failed("\(name) said no")
      case "expired_token": throw Failure.failed("the code ran out")
      default: throw Failure.failed("\(name) gave no key")
      }
    }
    throw Failure.failed("the code ran out")
  }
}
