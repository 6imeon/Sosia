import AppKit
import Foundation
import Overlay
import Synchronization
import Testing

@testable import Brain
@testable import SosiaApp

/// Signing in to a connector, its keys, and the window's model (plan 85).
@Suite(.timeLimit(.minutes(1))) struct ServiceSignInTests {
  /// A service with its sign-in: it takes one app, one code and one key, each used once.
  private nonisolated static func service(
    issuer: @escaping @Sendable (URL) -> String = { $0.absoluteString },
    tools: JSONValue = ["tools": [["name": "look"]]]
  ) async throws -> PretendSite {
    let proof = Mutex("")
    return try await PretendSite { request, url in
      let root = url.absoluteString
      switch request.path.split(separator: "?").first.map(String.init) ?? "" {
      case "/mcp":
        guard request.headers["authorization"] == "Bearer a1" else {
          return .init(
            status: 401,
            headers: ["WWW-Authenticate": "Bearer resource_metadata=\"\(root)/about\", scope=\"read write\""])
        }
        return .json([
          "jsonrpc": "2.0", "id": request.json["id"] ?? 0,
          "result": request.json["method"]?.string == "tools/list" ? tools : [:],
        ])
      case "/about": return .json(["resource": .string(root + "/mcp"), "authorization_servers": [.string(root)]])
      case "/.well-known/oauth-authorization-server":
        return .json([
          "issuer": .string(root), "authorization_endpoint": .string(root + "/allow"),
          "token_endpoint": .string(root + "/token"), "registration_endpoint": .string(root + "/register"),
          "revocation_endpoint": .string(root + "/revoke"), "code_challenge_methods_supported": ["S256"],
          "authorization_response_iss_parameter_supported": true, "scopes_supported": ["read", "offline_access"],
        ])
      case "/register": return .json(["client_id": "c1"], 201)
      case "/allow":
        // The owner says yes on the page, and the browser goes back to Sosia.
        let form = request.form
        proof.withLock { $0 = form["code_challenge"] ?? "" }
        return .json([
          "back": .string(
            "\(form["redirect_uri"] ?? "")?code=ok&state=\(form["state"] ?? "")&iss=\(issuer(url))"),
          "scope": .string(form["scope"] ?? ""), "resource": .string(form["resource"] ?? ""),
        ])
      case "/token":
        let form = request.form
        guard form["code"] == "ok", form["client_id"] == "c1", form["resource"] == root + "/mcp",
          BrowserSignIn.challenge(form["code_verifier"] ?? "") == proof.withLock({ $0 })
        else { return .json(["error": "invalid_grant"], 400) }
        return .json(["access_token": "a1", "refresh_token": "r1", "expires_in": 3600])
      case "/revoke": return .init()
      default: return .init(status: 404)
      }
    }
  }

  /// The owner's browser: opens the page, says yes, and follows the way back.
  private nonisolated static func browser(_ url: URL) {
    Task {
      guard let (data, _) = try? await URLSession.shared.data(from: url),
        let back = JSONValue.parse(String(decoding: data, as: UTF8.self))?["back"]?.string.flatMap(URL.init(string:))
      else { return }
      _ = try? await URLSession.shared.data(from: back)
    }
  }

  @Test func theWholeWay() async throws {
    let site = try await Self.service()
    let pages = Mutex<[URL]>([])
    let key = try #require(
      try await ServiceSignIn.signIn(to: site.url.appending(path: "mcp"), named: "Pretend") { url in
        pages.withLock { $0.append(url) }
        Self.browser(url)
      })
    #expect(key.access == "a1" && key.renew == "r1" && key.client == "c1")
    #expect(key.until.map { $0.timeIntervalSinceNow > 3_000 } == true)
    let asked = URLComponents(url: try #require(pages.withLock { $0.first }), resolvingAgainstBaseURL: false)
    #expect(asked?.queryItems?.contains(.init(name: "scope", value: "read write offline_access")) == true)
    let register = try #require(site.requests.first { $0.path == "/register" }).json
    #expect(
      register["token_endpoint_auth_method"]?.string == "none" && register["application_type"]?.string == "native")
    await ServiceSignIn.signOut(key)
    #expect(site.requests.last?.path == "/revoke" && site.requests.last?.form["token"] == "r1")
  }

  /// An answer that names another sender is another service's, sent here to mix the two up.
  @Test func anAnswerFromAnotherIsRefused() async throws {
    let site = try await Self.service(issuer: { _ in "https://evil.example" })
    await #expect(throws: SignInFailure.failed("the answer didn't come from Pretend")) {
      try await ServiceSignIn.signIn(to: site.url.appending(path: "mcp"), named: "Pretend", open: Self.browser)
    }
    #expect(!site.requests.contains { $0.path == "/token" })
  }

  @Test func onlySafePlacesAreAsked() throws {
    func url(_ text: String) throws -> URL { try #require(URL(string: text)) }
    let given = try url("https://mcp.example.com/mcp")
    for bad in [
      "http://login.example.com", "https://localhost/x", "https://192.168.1.1/x", "https://printer.local/x",
      "https://[::1]/x", "https://a:b@login.example.com", "file:///etc/hosts", "https://127.0.0.1:9/x",
    ] { #expect(!ServiceSignIn.isSafe(try url(bad), for: given)) }
    #expect(ServiceSignIn.isSafe(try url("https://login.example.com/x"), for: given))
    #expect(
      ServiceSignIn.covers("https://mcp.example.com", given)
        && ServiceSignIn.covers("https://mcp.example.com/mcp", given))
    #expect(
      !ServiceSignIn.covers("https://example.com", given) && !ServiceSignIn.covers("https://mcp.example.com/a", given))
    #expect(
      ServiceSignIn.places("oauth-protected-resource", given).map(\.absoluteString) == [
        "https://mcp.example.com/.well-known/oauth-protected-resource/mcp",
        "https://mcp.example.com/.well-known/oauth-protected-resource",
      ])
    #expect(ServiceSignIn.parameter("scope", in: "Bearer error=\"x\", scope=\"a b\"") == "a b")
  }

  @Test func theAnswerMustNameItsSenderWhenItAlwaysDoes() {
    func read(_ line: String, isSaid: Bool) -> Result<String, SignInFailure>? {
      AnswerDesk.read(line, expected: "s", sender: .init(name: "https://a.example", isSaid: isSaid), service: "A")
    }
    #expect(read("GET /callback?code=1&state=s&iss=https%3A%2F%2Fa.example HTTP/1.1", isSaid: true) == .success("1"))
    #expect(read("GET /callback?code=1&state=s HTTP/1.1", isSaid: false) == .success("1"))
    #expect(read("GET /callback?code=1&state=s HTTP/1.1", isSaid: true) != .success("1"))
    #expect(read("GET /callback?code=1&state=s&iss=https%3A%2F%2Fb.example HTTP/1.1", isSaid: false) != .success("1"))
    #expect(read("GET /callback?code=1&state=other HTTP/1.1", isSaid: false) == nil)
  }

  @Test func aCodeIsTypedOnTheServicesPage() async throws {
    let tries = Mutex(0)
    let site = try await PretendSite { request, url in
      if request.path == "/device" {
        return .json([
          "user_code": "AB12-CD34", "device_code": "d", "verification_uri": .string(url.absoluteString + "/login"),
          "interval": 1, "expires_in": 60,
        ])
      }
      return tries.withLock { tries in
        tries += 1
        return .json(tries == 1 ? ["error": "authorization_pending"] : ["access_token": "a"])
      }
    }
    let code = try await ServiceSignIn.code(client: "c", at: site.url.appending(path: "device"), scope: "repo", "G")
    #expect(code.words == "AB12-CD34")
    let key = try await ServiceSignIn.key(for: code, client: "c", at: site.url.appending(path: "token"), "G")
    #expect(key.access == "a" && tries.withLock { $0 } == 2)
  }

  /// GitHub answers 200 whatever happened, and has its own word for a key that has run out.
  @Test func aRunOutKeyIsTheEndAndAFaultIsNot() async throws {
    let answer = Mutex<JSONValue>(["access_token": "a2", "refresh_token": "r2", "expires_in": 28_800])
    let site = try await PretendSite { _, _ in .json(answer.withLock { $0 }) }
    let old = ServiceKey(client: "c", token: site.url, access: "a", renew: "r")
    let new = try await ServiceSignIn.renew(old, "GitHub")
    #expect(new.access == "a2" && new.renew == "r2" && new.until != nil)
    #expect(site.requests.last?.form == ["client_id": "c", "grant_type": "refresh_token", "refresh_token": "r"])
    answer.withLock { $0 = ["error": "bad_refresh_token"] }
    await #expect(throws: SignInFailure.signedOut) { try await ServiceSignIn.renew(old, "GitHub") }
    answer.withLock { $0 = ["error": "server_error"] }
    await #expect(throws: SignInFailure.failed("GitHub gave no key (200)")) {
      try await ServiceSignIn.renew(old, "GitHub")
    }
  }

  // MARK: Keys

  private nonisolated static func key(_ access: String, for seconds: Double?, renew: String? = "r") -> ServiceKey {
    ServiceKey(
      client: "c", token: URL(filePath: "/"), access: access, renew: renew,
      until: seconds.map { Date(timeIntervalSinceNow: $0) })
  }

  private static let one = Connector(name: "A", web: URL(filePath: "/"))

  @Test func oneRenewsForAllAndKeepsTheNewOneFirst() async throws {
    let kept = Mutex<ServiceKey?>(Self.key("old", for: 5))
    let renewals = Mutex(0)
    let keys = ServiceKeys(
      ways: .init(
        read: { _ in kept.withLock { $0 } }, save: { key, _ in kept.withLock { $0 = key } },
        renew: { _, _ in
          renewals.withLock { $0 += 1 }
          try await Task.sleep(for: .milliseconds(50))
          return Self.key("new", for: 3_600)
        }))
    let one = Self.one
    let asking = (0..<8).map { _ in Task { try await keys.key(for: one) } }
    var all: [String?] = []
    for each in asking { all.append(try await each.value) }
    #expect(all == Array(repeating: "new", count: 8) && renewals.withLock { $0 } == 1)
    #expect(kept.withLock { $0?.access } == "new")
    // One that was refused, but has been renewed since, is simply given.
    #expect(try await keys.key(for: Self.one, refused: "old") == "new" && renewals.withLock { $0 } == 1)
  }

  /// Turned away with a new key too, and one that can't be read is not one that's gone.
  @Test func turnedAwayUntilSignedInAgain() async throws {
    let kept = Mutex<ServiceKey?>(Self.key("a", for: 3_600))
    let isLocked = Mutex(false)
    let keys = ServiceKeys(
      ways: .init(
        read: { _ in
          if isLocked.withLock({ $0 }) { throw APIKeyStore.Failure(status: -25_308) }
          return kept.withLock { $0 }
        }, save: { key, _ in kept.withLock { $0 = key } }, remove: { _ in kept.withLock { $0 = nil } }))
    isLocked.withLock { $0 = true }
    await #expect(throws: WebTransport.KeyProblem.failed("its key can't be read from the Keychain now")) {
      try await keys.key(for: Self.one)
    }
    isLocked.withLock { $0 = false }
    #expect(try await keys.key(for: Self.one) == "a")
    await keys.turnedAway(Self.one)
    await #expect(throws: WebTransport.KeyProblem.signedOut) { try await keys.key(for: Self.one) }
    try await keys.keep(Self.key("b", for: 3_600), for: Self.one)
    #expect(try await keys.key(for: Self.one) == "b")
  }

  @Test func signedOutStaysSoAndAFaultDoesNot() async throws {
    let kept = Mutex<ServiceKey?>(Self.key("old", for: 5))
    let answer = Mutex<SignInFailure>(.failed("busy"))
    let keys = ServiceKeys(
      ways: .init(
        read: { _ in kept.withLock { $0 } }, save: { key, _ in kept.withLock { $0 = key } },
        renew: { _, _ in throw answer.withLock { $0 } }))
    await #expect(throws: WebTransport.KeyProblem.failed("busy")) { try await keys.key(for: Self.one) }
    #expect(kept.withLock { $0?.access } == "old")
    answer.withLock { $0 = .signedOut }
    await #expect(throws: WebTransport.KeyProblem.signedOut) { try await keys.key(for: Self.one) }
    answer.withLock { $0 = .failed("busy") }
    await #expect(throws: WebTransport.KeyProblem.signedOut) { try await keys.key(for: Self.one) }
  }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct ConnectorsModelTests {
  private final class Seen {
    var used: [Doors] = []
    var forgotten: [String] = []
    var opened: [URL] = []
    var copied: [String] = []
  }

  private func model(
    _ seen: Seen, key: ServiceKey? = nil, count: @escaping (Connector) async throws -> Int = { _ in 3 },
    signIn: ((URL, String) async throws -> ServiceKey?)? = nil
  ) throws -> (ConnectorsModel, SettingsStore) {
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let store = SettingsStore(defaults: defaults)
    let kept = Mutex<[String: ServiceKey]>([:])
    let keys = ServiceKeys(
      ways: .init(
        read: { one in kept.withLock { $0[one.id] } }, save: { key, one in kept.withLock { $0[one.id] = key } },
        remove: { one in kept.withLock { $0[one.id] = nil } },
        renew: { key, _ in key }))
    let model = ConnectorsModel(
      store: store, use: { seen.used.append($0) }, home: HomeForm(finder: nil),
      ways: .init(
        signIn: { url, name, _ in try await signIn?(url, name) ?? key }, keys: keys,
        forget: { seen.forgotten.append($0.access) }, count: count, open: { seen.opened.append($0) }))
    return (model, store)
  }

  private let key = ServiceKey(client: "c", token: URL(filePath: "/"), access: "a")

  private func until(_ isSo: () -> Bool) async -> Bool {
    for _ in 0..<200 where !isSo() { try? await Task.sleep(for: .milliseconds(10)) }
    return isSo()
  }

  @Test func connectingChangingAndLeaving() async throws {
    let seen = Seen()
    let (model, store) = try model(seen, key: key)
    model.show(named: "todoist")
    #expect(model.stage(model.page) == .before)
    #expect(await model.connect(id: "todoist") == .connected)
    #expect(model.stage(model.page) == .connected && model.isInUse(model.page))
    #expect(store.settings.doors.servers.map(\.name) == ["Todoist"] && seen.used.count == 1)
    #expect(ConnectorsModel.summary(model.choices) == "Todoist")
    model.set(\.changesFreely, true)
    #expect(store.settings.doors.servers.first?.changesFreely == true)
    model.set(\.isOn, false)
    #expect(!model.isInUse(model.page) && ConnectorsModel.summary(model.choices) == "None yet")
    model.disconnect()
    #expect(store.settings.doors.servers.isEmpty && model.stage(model.page) == .before)
    #expect(await until { seen.forgotten == ["a"] })
  }

  @Test func oneThatDoesNotWorkLeavesNothingBehind() async throws {
    let seen = Seen()
    let (model, store) = try model(seen, key: key, count: { _ in throw ConnectorClient.Failure.failed("it is shut") })
    model.page = .service("linear")
    #expect(await model.connect(id: "linear") == .failed("it is shut"))
    #expect(model.problem == "Not connected: it is shut." && store.settings.doors.servers.isEmpty)
    #expect(await until { seen.forgotten == ["a"] })
  }

  @Test func cancelledItIsNotConnectedLater() async throws {
    let seen = Seen()
    let key = key
    let (model, store) = try model(
      seen,
      signIn: { _, _ in
        try? await Task.sleep(for: .milliseconds(80))
        return key
      })
    model.page = .service("notion")
    model.connect()
    #expect(model.stage(model.page) == .signingIn(code: nil))
    model.cancel()
    #expect(model.stage(model.page) == .before)
    try await Task.sleep(for: .milliseconds(200))
    #expect(store.settings.doors.servers.isEmpty && model.stage(model.page) == .before && model.problem == nil)
  }

  /// Stopped from the conversation, it can be asked for again; and a key that came too late is given back.
  @Test func stoppedFromTheConversationItCanStartAgain() async throws {
    let seen = Seen()
    let key = key
    let (model, store) = try model(
      seen,
      signIn: { _, _ in
        try? await Task.sleep(for: .milliseconds(80))
        return key
      })
    let first = Task { await model.connect(id: "notion") }
    #expect(await until { model.stage(.service("notion")) == .signingIn(code: nil) })
    first.cancel()
    #expect(await first.value == .failed("it was stopped"))
    #expect(model.stage(.service("notion")) == .before && store.settings.doors.servers.isEmpty)
    #expect(await until { seen.forgotten == ["a"] })
    #expect(await model.connect(id: "notion") == .connected)
  }

  /// GitHub's way: the code is shown and copied, its page opens, and Sosia waits for the yes.
  @Test func aCodeIsShownWhileSosiaWaits() async throws {
    let (model, seen) = try coding()
    model.page = .service("github")
    let asked = Task { await model.connect(id: "github") }
    #expect(await until { model.stage(model.page) == .signingIn(code: "AB12-CD34") })
    #expect(seen.copied == ["AB12-CD34"] && seen.opened.map(\.absoluteString) == ["https://github.com/login/device"])
    #expect(await asked.value == .connected)
    #expect(model.stage(model.page) == .connected)
  }

  private func coding(for wait: Duration = .milliseconds(100)) throws -> (ConnectorsModel, Seen) {
    let (seen, key) = (Seen(), key)
    let defaults = try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)"))
    let page = try #require(URL(string: "https://github.com/login/device"))
    let ways = ConnectorsModel.Ways(
      code: { _, _, _, _ in .init(words: "AB12-CD34", page: page, device: "d", wait: 1, until: .distantFuture) },
      typed: { _, _, _, _ in
        try await Task.sleep(for: wait)
        return key
      }, copy: { seen.copied.append($0) },
      keys: ServiceKeys(ways: .init(read: { _ in nil }, save: { _, _ in }, remove: { _ in })), forget: { _ in },
      count: { _ in 3 }, open: { seen.opened.append($0) })
    return (ConnectorsModel(store: SettingsStore(defaults: defaults), home: HomeForm(finder: nil), ways: ways), seen)
  }

  /// A page's button is for that page alone.
  @Test func cancelOnAnotherPageLeavesASignInAlone() async throws {
    let key = key
    let (model, _) = try model(
      Seen(),
      signIn: { _, _ in
        try await Task.sleep(for: .milliseconds(120))
        return key
      })
    model.page = .service("notion")
    model.connect()
    model.page = .home
    model.cancel()
    #expect(model.stage(.service("notion")) == .signingIn(code: nil))
    #expect(await until { model.stage(.service("notion")) == .connected })
  }

  @Test func anOlderProgramOfTheSameNameStepsAside() async throws {
    let (model, store) = try model(Seen(), key: key)
    store.settings.doors.servers = [Connector(id: "N", name: "Notion", command: "npx notion")]
    model.refresh()
    #expect(await model.connect(id: "notion") == .connected)
    #expect(store.settings.doors.servers.map(\.name) == ["Notion (yours)", "Notion"])
  }

  @Test func theOwnersOwn() async throws {
    let seen = Seen()
    let (model, store) = try model(seen)
    model.page = .add
    (model.newName, model.newAddress) = ("Weather", "http://weather.example.com/mcp")
    model.add()
    #expect(model.problem?.contains("https") == true)
    model.newName = "Notion"
    model.newAddress = "weather.example.com/mcp"
    model.add()
    #expect(model.problem == "There is one called Notion already.")
    model.newName = "Weather"
    model.add()
    #expect(await until { !store.settings.doors.servers.isEmpty })
    let one = try #require(store.settings.doors.servers.first)
    #expect(one.web?.absoluteString == "https://weather.example.com/mcp" && !one.signsIn && one.service == nil)
    #expect(model.page == .own(one.id) && model.stage(model.page) == .connected)
    #expect(ConnectorsModel.address("http://localhost:3000/mcp") != nil && ConnectorsModel.address("ftp://x.y") == nil)
  }

  /// Signed in again, a service keeps what the owner chose.
  @Test func signedOutThereAndInAgain() async throws {
    let seen = Seen()
    let (model, store) = try model(seen, key: key)
    var one = Connector(name: "Todoist", web: Service.todoist.url, service: "todoist")
    one.changesFreely = true
    store.settings.doors.servers = [one]
    // It has no key: the service would say no.
    model.refresh()
    model.page = .service("todoist")
    #expect(await until { model.stage(model.page) == .signedOut })
    model.connect()
    #expect(await until { model.stage(model.page) == .connected })
    #expect(store.settings.doors.servers.count == 1 && store.settings.doors.servers.first?.changesFreely == true)
  }

  /// Writes the window's pages to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder>.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() async throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let (model, store) = try model(
      Seen(), key: key,
      signIn: { _, _ in
        try await Task.sleep(for: .seconds(60))
        return nil
      })
    var todoist = Connector(name: "Todoist", web: Service.todoist.url, service: "todoist", signsIn: false)
    todoist.since = Date(timeIntervalSince1970: 1_800_000_000)
    let linear = Connector(name: "Linear", web: Service.linear.url, service: "linear")
    store.settings.doors.servers = [todoist, linear, Connector(id: "W", name: "Weather", command: "npx weather-mcp")]
    model.refresh()
    #expect(await until { model.stage(.service("linear")) == .signedOut })
    let pages: [(String, ConnectorsModel.Page)] = [
      ("before", .service("notion")), ("granola", .service("granola")), ("connected", .service("todoist")),
      ("signed-out", .service("linear")), ("home", .home), ("own", .own("W")), ("add", .add),
    ]
    for (name, page) in pages {
      model.page = page
      try await draw(name, model, folder)
    }
    model.page = .home
    model.connect()
    try await draw("home-finding", model, folder)
    model.page = .service("evernote")
    model.connect()
    try await draw("signing-in", model, folder)
    model.cancel()
    let (github, _) = try coding(for: .seconds(60))
    github.page = .service("github")
    try await draw("github", github, folder)
    github.connect()
    #expect(await until { github.stage(github.page) == .signingIn(code: "AB12-CD34") })
    try await draw("github-code", github, folder)
    github.cancel()
  }

  private func draw(_ name: String, _ model: ConnectorsModel, _ folder: URL) async throws {
    for look in [NSAppearance.Name.aqua, .darkAqua] {
      for (size, end) in [(ConnectorsView.ideal, ""), (ConnectorsView.least, "-small")] {
        if !end.isEmpty, look == .aqua { continue }
        let window = ConnectorsWindow.window(ConnectorsView(model: model, colour: { .blue }))
        window.appearance = NSAppearance(named: look)
        window.setContentSize(size)
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(400))
        // A photo of this window alone: drawn by hand, a scroll view's inside is left out.
        let file = "\(name)-\(look == .aqua ? "day" : "night")\(end).png"
        let camera = Process()
        camera.executableURL = URL(filePath: "/usr/sbin/screencapture")
        camera.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appending(path: file).path]
        try camera.run()
        while camera.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        window.orderOut(nil)
      }
    }
  }

  /// What plan 74 and the versions before kept still works.
  @Test func olderSettingsCarryOver() throws {
    let old = """
      {"useShortcuts":true,"planner":true,"connectors":false,"servers":[{"id":"N","name":"Notes","command":"npx notes"}],
      "home":{"isOn":true}}
      """
    let doors = try JSONDecoder().decode(Doors.self, from: Data(old.utf8))
    #expect(doors.planner && doors.home.isOn && doors.servers.map(\.command) == ["npx notes"])
    #expect(doors.connectorsInUse.isEmpty)
    let on = try JSONDecoder().decode(Doors.self, from: Data(old.replacing("false", with: "true").utf8))
    #expect(on.connectorsInUse.map(\.name) == ["Notes"])
    #expect(try JSONDecoder().decode(Doors.self, from: JSONEncoder().encode(on)) == on)
  }

  @Test func eachServiceIsComplete() {
    let all = Service.all
    #expect(Set(all.map(\.id)).count == all.count)
    for one in all {
      #expect(ServiceArt.image(one.id) != nil && one.says.count == 3 && one.url.scheme == "https")
    }
    #expect(ServiceArt.image("home") != nil && ServiceArt.image("") == nil)
    for (service, tool, doing): (Service, String, Service.Doing) in [
      (.notion, "notion-search", .look), (.notion, "notion-create-pages", .change),
      (.notion, "notion-delete-page", .other),
      (.notion, "notion-send-invite", .other), (.todoist, "find-tasks", .look), (.todoist, "delete-object", .other),
      (.todoist, "manage-assignments", .other), (.linear, "save_issue", .change), (.linear, "delete_comment", .other),
      (.granola, "share_meeting", .other), (.granola, "get_meetings", .look), (.evernote, "create_note", .change),
      (.evernote, "delete_notes", .other), (.github, "merge_pull_request", .other),
      (.github, "issue_write", .change), (.github, "push_files", .other),
      (.linear, "update_sharing", .other), (.granola, "update_access", .other),
    ] { #expect(service.doing(tool) == doing, "\(service.id) \(tool)") }
    // What is sent can go further than the tool's name says.
    for (service, tool, sent, doing): (Service, String, JSONValue, Service.Doing) in [
      (.todoist, "add-tasks", ["tasks": [["content": "Milk", "responsibleUser": "Bo"]]], .other),
      (.todoist, "add-tasks", ["tasks": [["content": "Delete the old one", "responsibleUser": nil]]], .change),
      (.linear, "save_issue", ["title": "x", "delegate": "agent"], .other),
      (.notion, "notion-update-page", ["page_id": "1", "in_trash": true], .other),
      (.notion, "notion-update-page", ["page_id": "1", "in_trash": false], .change),
      (.notion, "notion-update-page", ["command": "replace_content", "new_str": "x"], .other),
      (.notion, "notion-update-page", ["command": "update_properties", "title": "x"], .change),
    ] { #expect(service.doing(tool, with: sent) == doing, "\(service.id) \(sent.line)") }
  }
}
