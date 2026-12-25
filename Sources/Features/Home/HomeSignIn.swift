import Brain
import Foundation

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
  typealias Failure = SignInFailure

  struct Keys: Equatable, Sendable {
    var access: String
    var renew: String?
  }

  static let limit: Duration = .seconds(300)

  /// Opens the page and waits for the owner. Gives the account and its renewable key.
  static func signIn(to url: URL, open: @escaping @Sendable (URL) -> Void) async throws -> (HomeAccount, String) {
    // Before the browser opens, and before anything is typed there: is it a Home Assistant at all?
    let (status, said) = try await BrowserSignIn.get(url.appending(path: "auth/providers"))
    guard status == 200, JSONValue.parse(String(decoding: said, as: UTF8.self))?["providers"] != nil else {
      throw Failure.failed("what answers there isn't Home Assistant, or its address is another")
    }
    let desk = try AnswerDesk(for: "Home Assistant")
    defer { desk.close() }
    let port = try await desk.port()
    let client = "http://127.0.0.1:\(port)/"
    let (proof, state) = (try BrowserSignIn.random(), try BrowserSignIn.random())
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
      URLQueryItem(name: "code_challenge", value: BrowserSignIn.challenge(proof)),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
    ]
    return parts?.url
  }

  /// A key for the next half hour.
  static func renew(_ account: HomeAccount, with key: String) async throws -> String {
    try await keys(
      at: account.url, ["grant_type": "refresh_token", "refresh_token": key, "client_id": account.client]
    ).access
  }

  /// Asks Home Assistant to forget the key. It says yes whatever it did.
  static func signOut(_ account: HomeAccount, with key: String) async {
    _ = try? await BrowserSignIn.post(account.url.appending(path: "auth/revoke"), ["token": key])
  }

  private static func keys(at url: URL, _ form: [String: String]) async throws -> Keys {
    let (status, body) = try await BrowserSignIn.post(url.appending(path: "auth/token"), form)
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
}
