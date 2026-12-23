import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

extension ConnectionID {
  fileprivate nonisolated static let pretend = ConnectionID(rawValue: "pretend")
}

/// A connection nobody makes: what plan 47 promises is that writing this much is enough.
private nonisolated struct PretendConnection: Connection {
  var state: PlanState? = .ready(plan: "go")
  let brain = FakeBrain { _, continuation in
    continuation.yield(.words("Hello from the pretend model."))
    continuation.yield(.done(.completed))
    continuation.finish()
  }

  let id = ConnectionID.pretend
  let name = "Pretend, on your plan"
  let maker = "Pretend"
  let payment = Payment.plan
  var program: String? { "Pretend Program" }
  var programPage: URL? { URL(string: "https://example.com") }
  var signInWay: PlanSignInWay? = .command("pretend login")
  var update: PlanUpdate? = .command("pretend update")
  var note: ConnectionNote?
  /// What its browser sign-in ends with, once it has opened its page.
  var signsIn: @Sendable () async -> Bool = { true }
  let standard = ModelPick(model: "pretend-1", effort: "medium")

  func planState() async -> PlanState? { state }

  func signIn(open: @escaping @Sendable (URL) -> Void) async -> Bool {
    if let page = programPage { open(page) }
    return await signsIn()
  }

  func makeBrain(_ request: BrainRequest, host: any ToolHost) async throws -> any Brain {
    request.onModels([ModelInfo(value: request.pick.model, label: "Pretend 1", efforts: [.low, .medium])])
    return brain
  }
}

/// Any model (plan 47).
struct ConnectionTests {
  private func store() -> SettingsStore {
    SettingsStore(defaults: UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)") ?? UserDefaults())
  }

  @Test func aPretendConnectionIsAddedChosenAndTalkedTo() async throws {
    let connections = Connections.all + [PretendConnection()]
    let store = store()
    let catalog = ModelCatalog(defaults: nil, connections: connections)
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, catalog: catalog)
    #expect(model.rows.map(\.id) == [.claudeCode, .codex, .claudeAPI, .openAI, .pretend])
    model.connection = .pretend
    #expect(model.model == "pretend-1")
    #expect(model.effort == "medium")

    let brain = try await Talk.makeBrain(store, catalog, host: NoTools(), in: connections)
    var words = ""
    for await event in brain.send(TurnInput(text: "Hi")) {
      if case .words(let more) = event { words += more }
    }
    #expect(words == "Hello from the pretend model.")
    // The list it brought is the one Settings offers.
    while catalog.models(on: .pretend).isEmpty { await Task.yield() }
    #expect(model.models.map(\.label) == ["Pretend 1"])
    #expect(model.efforts == ["low", "medium"])
  }

  @Test func aRowSaysHowItStandsAndWhatItNeeds() throws {
    let plan = PretendConnection()
    func row(_ state: PlanState?) -> ConnectionRow { ConnectionRow(plan, hasKey: false, state: state) }
    #expect(row(.ready(plan: "go")).detail == "Go plan, through Pretend Program")
    // Not asked yet: it can be chosen.
    #expect(row(nil).isReady)
    #expect(row(.signedOut).need == .command("pretend login"))
    let page = try #require(plan.programPage)
    #expect(row(.notInstalled).need == .program(name: "Pretend Program", page: page))
    #expect(!row(.tooOld(version: "1.0")).isReady)
    #expect(row(.tooOld(version: "1.0")).need == .command("pretend update"))
    #expect(row(.tooOld(version: "")).detail == "Pretend Program is too old. Type “pretend update” in Terminal")
    let key = ClaudeAPIConnection()
    #expect(ConnectionRow(key, hasKey: false, state: nil).need == .key)
    #expect(ConnectionRow(key, hasKey: true, state: nil).isReady)
  }

  @Test func aRowThatSignsInInTheBrowserSaysSoAndShowsItsNoteFirst() throws {
    var plan = PretendConnection()
    plan.signInWay = .browser
    plan.update = .advice("Update the app.")
    plan.note = ConnectionNote(title: "Know this", text: "First.", button: "Open", page: try #require(plan.programPage))
    func row(_ state: PlanState?) -> ConnectionRow { ConnectionRow(plan, hasKey: false, state: state) }
    #expect(row(.signedOut).need == .signIn)
    #expect(row(.signedOut).showsNote && row(.ready(plan: nil)).showsNote)
    #expect(!row(.notInstalled).showsNote)
    #expect(row(.tooOld(version: "1.0")).detail == "Pretend Program 1.0 is too old. Update the app.")
    #expect(row(.tooOld(version: "1.0")).need == nil)
  }

  /// Signing in takes the connection up, unless the owner chose another meanwhile or it failed.
  @Test(arguments: [(true, false), (true, true), (false, false)])
  func aSignInTakesTheConnectionUp(works: Bool, changesMind: Bool) async {
    let gate = AsyncStream<Void>.makeStream()
    var plan = PretendConnection(state: .signedOut)
    plan.signInWay = .browser
    plan.signsIn = {
      for await _ in gate.stream { break }
      return works
    }
    let connections = Connections.all + [plan]
    var opened: [URL] = []
    let model = SettingsModel(
      store: store(), keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      catalog: ModelCatalog(defaults: nil, connections: connections), openPage: { opened.append($0) })
    model.connection = .claudeCode
    model.signIn(to: .pretend)
    #expect(model.signingIn == .pretend)
    while opened.isEmpty { await Task.yield() }
    if changesMind { model.connection = .codex }
    gate.continuation.yield()
    while model.signingIn != nil { await Task.yield() }
    #expect(model.connection == (changesMind ? .codex : works ? .pretend : .claudeCode))
    #expect(model.message == (works ? "You're signed in to Pretend." : "Pretend didn't sign in. Try again."))
  }

  @Test func aSignInCanBeGivenUp() async {
    var plan = PretendConnection(state: .signedOut)
    plan.signsIn = {
      try? await Task.sleep(for: .seconds(30))
      return true
    }
    let connections = Connections.all + [plan]
    let model = SettingsModel(
      store: store(), keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      catalog: ModelCatalog(defaults: nil, connections: connections), openPage: { _ in })
    model.signIn(to: .pretend)
    model.cancelSignIn()
    #expect(model.signingIn == nil)
    #expect(model.connection != .pretend)
  }

  @Test func thePlansStateIsAskedForAndShows() async {
    let connections: [any Connection] = [PretendConnection(state: .signedOut)]
    let catalog = ModelCatalog(defaults: nil, connections: connections)
    #expect(catalog.planState(on: .pretend) == nil)
    await catalog.checkPlans()
    #expect(catalog.planState(on: .pretend) == .signedOut)
  }

  @Test func aProgramThatDoesntAnswerIsNotCalledMissing() async {
    let catalog = ModelCatalog(defaults: nil, connections: [PretendConnection(state: nil)])
    catalog.set(.ready(plan: "go"), on: .pretend)
    await catalog.checkPlans()
    #expect(catalog.planState(on: .pretend) == .ready(plan: "go"))
  }

  /// Both connections get the old effort (plan 47's carry-over); one whose model lacks it shows the one that is sent.
  @Test func theEffortShownIsTheOneSentAfterASwitch() {
    let connections = Connections.all + [PretendConnection()]
    let store = store()
    store.settings.setPick(ModelPick(model: "pretend-1", effort: "medium"), for: .pretend)
    let catalog = ModelCatalog(defaults: nil, connections: connections)
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, catalog: catalog)
    model.connection = .pretend
    #expect(model.effort == "medium")
    // The list comes after the choice.
    catalog.set([ModelInfo(value: "pretend-1", label: "Pretend 1", efforts: [.low, .high, .max])], on: .pretend)
    #expect(model.effort == "low")
    #expect(model.efforts == ["low", "high"])
    #expect(Talk.recipe(store, catalog, purpose: .talk, tools: [], in: connections).request.effort == .low)
  }

  @Test func usageIsNamedByItsLengthAndSaysWhenItResets() {
    let now = Date(timeIntervalSince1970: 1_900_000_000)  // Sunday 17 March 2030, 17:46 UTC
    let utc = TimeZone.gmt
    func words(_ minutes: Int, in hours: Double) -> UsageWords {
      UsageWords(
        UsageWindow(minutes: minutes, used: 0.336, resetsAt: now.addingTimeInterval(hours * 3600)), now: now,
        timeZone: utc)
    }
    #expect(words(300, in: 2) == UsageWords(title: "5-hour limit: 34% used", detail: "Resets at 19:46"))
    #expect(words(10_080, in: 24) == UsageWords(title: "Weekly limit: 34% used", detail: "Resets Monday at 17:46"))
    #expect(words(43_200, in: 24 * 20) == UsageWords(title: "Monthly limit: 34% used", detail: "Resets 6 April"))
  }

  /// A provider is named only in its own folder and where Sosia works in its coding app (plans 31 and 50). The list
  /// of connections and the readers of older saved values are the exceptions.
  /// Off the main actor: reading every file there would hold up the timing tests that run beside it.
  @Test nonisolated func noProviderIsNamedOutsideItsOwnFolder() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources")
    let own = [
      "/Brain/ClaudeCode/", "/Brain/ClaudeAPI/", "/Brain/Codex/", "/Brain/OpenAI/", "/SosiaApp/Coding/", "/sosia-chat/",
    ]
    let exceptions = ["Connection.swift", "Settings.swift", "ModelCatalog.swift"]
    let codingApps = [
      "Claude Code", "ClaudeCode(", "ClaudeHook", "claudeHook", "claude_hook", "claudeAsking", "claudeFinished",
    ]
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let names = ["claude", "anthropic", "openai", "chatgpt"]
    var read = 0
    for case let file as URL in files where ["swift", "md"].contains(file.pathExtension) {
      guard !own.contains(where: file.path.contains), !exceptions.contains(file.lastPathComponent) else { continue }
      read += 1
      let text = try String(contentsOf: file, encoding: .utf8)
      guard names.contains(where: text.lowercased().contains) else { continue }
      for (number, line) in text.components(separatedBy: "\n").enumerated() {
        guard !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { continue }
        let rest = codingApps.reduce(line) { $0.replacingOccurrences(of: $1, with: "") }.lowercased()
        for name in names where rest.contains(name) {
          Issue.record("\(file.lastPathComponent):\(number + 1) names \(name)")
        }
      }
    }
    #expect(read > 50)
  }
}
