import Foundation
import Synchronization
import Testing

@testable import Brain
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
  var hasWebSearch = false
  var program: String? { "Pretend Program" }
  var programPage: URL? { URL(string: "https://example.com") }
  var installer: PlanInstall? {
    URL(string: "https://example.com/install.sh").map {
      PlanInstall(script: $0, shell: "/bin/sh", about: "5 MB from Pretend")
    }
  }
  var plansNeeded: String? { "Any plan will do." }
  var note: ConnectionNote?
  /// What its browser sign-in ends with, once it has opened its page.
  var signsIn: @Sendable () async -> Bool = { true }
  let standard = ModelPick(model: "pretend-1", effort: "medium")

  /// What its installer ends with, and how the plan stands from then on.
  var installs: @Sendable () async -> PlanState? = { .signedOut }
  let installed = Installed()

  final class Installed: Sendable {
    let state = Mutex<PlanState?>(nil)
  }

  func planState() async -> PlanState? { installed.state.withLock { $0 } ?? state }

  func install(progress: @escaping @Sendable (Int64) -> Void) async -> Bool {
    progress(3_000_000)
    let state = await installs()
    installed.state.withLock { $0 = state }
    return state != nil
  }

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
    #expect(row(.signedOut).need == .signIn && !row(.signedOut).isReady)
    #expect(row(.signedOut).detail == "Sign in with your Pretend account. Any plan will do.")
    #expect(row(.notInstalled).need == .install(isUpdate: false) && !row(.notInstalled).isReady)
    #expect(
      row(.notInstalled).detail
        == "Needs Pretend Program, which isn't on this Mac: 5 MB from Pretend. Any plan will do.")
    #expect(row(.tooOld(version: "1.0")).need == .install(isUpdate: true) && !row(.tooOld(version: "1.0")).isReady)
    #expect(row(.tooOld(version: "1.0")).detail == "Pretend Program 1.0 is too old. The newest is 5 MB from Pretend.")
    #expect(row(.tooOld(version: "")).detail == "Pretend Program is too old. The newest is 5 MB from Pretend.")
    let key = ClaudeAPIConnection()
    #expect(ConnectionRow(key, hasKey: false, state: nil).need == .key)
    #expect(ConnectionRow(key, hasKey: true, state: nil).isReady)
  }

  @Test func aRowToSignInToShowsItsNoteFirst() throws {
    var plan = PretendConnection()
    plan.note = ConnectionNote(title: "Know this", text: "First.", button: "Open", page: try #require(plan.programPage))
    func row(_ state: PlanState?) -> ConnectionRow { ConnectionRow(plan, hasKey: false, state: state) }
    #expect(row(.signedOut).showsNote && row(.ready(plan: nil)).showsNote)
    #expect(!row(.notInstalled).showsNote)
  }

  /// Signing in takes the connection up, unless the owner chose another meanwhile or it failed.
  @Test(arguments: [(true, false), (true, true), (false, false)])
  func aSignInTakesTheConnectionUp(works: Bool, changesMind: Bool) async {
    let gate = AsyncStream<Void>.makeStream()
    var plan = PretendConnection(state: .signedOut)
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
    model.cancelPlanWork()
    #expect(model.signingIn == nil)
    #expect(model.connection != .pretend)
  }

  private func model(_ plan: PretendConnection, state: PlanState? = nil) -> SettingsModel {
    let connections: [any Connection] = [ClaudeCodeConnection(), plan]
    let catalog = ModelCatalog(defaults: nil, connections: connections)
    if let state { catalog.set(state, on: .pretend) }
    let model = SettingsModel(
      store: store(), keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      catalog: catalog, openPage: { _ in })
    model.connection = .claudeCode
    return model
  }

  /// One click: installed, then signed in, then in use (plan 124).
  @Test func installingGoesOnToSigningIn() async throws {
    var plan = PretendConnection(state: .notInstalled)
    let gate = AsyncStream<Void>.makeStream()
    plan.installs = {
      for await _ in gate.stream { break }
      return .signedOut
    }
    let model = model(plan)
    func row() throws -> ConnectionRow { try #require(model.rows.last) }
    model.install(.pretend)
    #expect(model.installing == .pretend)
    while model.arrived == 0 { await Task.yield() }
    #expect(model.detail(of: try row()) == "Installing. 3 MB is here. Keep this window open.")
    gate.continuation.yield()
    while model.connection != .pretend { await Task.yield() }
    #expect(model.installing == nil && model.signingIn == nil && model.message == "You're signed in to Pretend.")
  }

  /// A newer one of a program that is signed in needs nothing more.
  @Test func anUpdateOfOneThatIsSignedInIsReadyAtOnce() async {
    var plan = PretendConnection(state: .tooOld(version: "1.0"))
    plan.installs = { .ready(plan: nil) }
    plan.signsIn = {
      Issue.record("it was signed in")
      return true
    }
    let model = model(plan)
    model.install(.pretend)
    while model.installing != nil { await Task.yield() }
    #expect(model.connection == .pretend && model.message == "Pretend Program is ready.")
  }

  @Test(arguments: [nil, PlanState.notInstalled])
  func oneThatFailsSaysSoAndCanBeTriedAgain(ends: PlanState?) async throws {
    var plan = PretendConnection(state: .notInstalled)
    plan.installs = { ends }
    let model = model(plan, state: .notInstalled)
    model.install(.pretend)
    while model.installing != nil { await Task.yield() }
    let row = try #require(model.rows.last)
    #expect(model.hasFailed(row) && model.detail(of: row).hasPrefix("That didn't work") && row.page != nil)
    #expect(model.connection == .claudeCode && model.signingIn == nil)
    model.install(.pretend)
    #expect(!model.hasFailed(row))
  }

  /// Another model chosen while it came stays in use, once this one is signed in too.
  @Test func aChoiceMadeDuringAnInstallStands() async {
    var plan = PretendConnection(state: .notInstalled)
    let gate = AsyncStream<Void>.makeStream()
    plan.installs = {
      for await _ in gate.stream { break }
      return .signedOut
    }
    let other = Connections.all[1]
    let connections: [any Connection] = [ClaudeCodeConnection(), other, plan]
    let model = SettingsModel(
      store: store(), keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      connections: connections, loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      catalog: ModelCatalog(defaults: nil, connections: connections), openPage: { _ in })
    model.connection = .claudeCode
    model.install(.pretend)
    model.connection = other.id
    gate.continuation.yield()
    while model.isSeeingToAPlan { await Task.yield() }
    #expect(model.message == "You're signed in to Pretend." && model.connection == other.id)
  }

  @Test func closingTheWindowGivesItUp() {
    let model = model(PretendConnection(state: .notInstalled))
    model.install(.pretend)
    #expect(model.isSeeingToAPlan)
    model.close()
    #expect(!model.isSeeingToAPlan && model.message == nil)
  }

  @Test func anInstallCanBeGivenUp() async {
    var plan = PretendConnection(state: .notInstalled)
    plan.installs = {
      try? await Task.sleep(for: .seconds(30))
      return .signedOut
    }
    let model = model(plan)
    model.install(.pretend)
    await Task.yield()
    model.cancelPlanWork()
    for _ in 0..<50 { await Task.yield() }
    #expect(model.installing == nil && model.signingIn == nil && model.connection == .claudeCode)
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

  // MARK: - Models the owner adds (plan 51)

  private struct Bench {
    let store: SettingsStore
    let catalog: ModelCatalog
    let model: SettingsModel
  }

  /// Settings with a pretend list and check, and keys under names of their own.
  private func bench(_ outcome: ModelCheck.Outcome = .works(.inResult), store: SettingsStore? = nil) -> Bench {
    let store = store ?? self.store()
    let catalog = ModelCatalog(defaults: nil, added: { store.settings.connections(after: []) })
    let prefix = UUID().uuidString
    let model = SettingsModel(
      store: store, keys: { APIKeyStore(service: "app.sosia.tests.\(prefix).\($0.rawValue)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, catalog: catalog,
      checkModel: { _, _ in outcome },
      listModels: { _, _ in [ModelInfo(value: "one", label: "One"), ModelInfo(value: "two", label: "Two")] })
    return Bench(store: store, catalog: catalog, model: model)
  }

  @Test func aModelIsAddedChosenKeptAndRemovedWithItsKey() async throws {
    let bench = bench()
    let model = bench.model
    model.openAddForm()
    let form = try #require(model.addForm)
    form.choice = "Mistral"
    #expect(!form.canCheck)
    form.key = " a-key "
    form.model = "one"
    #expect(form.canCheck)
    #expect(form.destination?.contains("api.mistral.ai") == true)
    form.checkAndAdd()
    while form.isChecking { await Task.yield() }
    #expect(form.problem == nil)
    #expect(model.addForm == nil)
    let id = model.connection
    #expect(model.rows.last?.name == "Mistral" && model.rows.last?.id == id && model.rows.last?.isReady == true)
    #expect(model.model == "one" && model.efforts.isEmpty && !model.isUnchecked)
    // It is saved, and the brain comes from it.
    #expect(bench.store.settings.added.map(\.pictures) == [.inResult])
    #expect(Talk.recipe(bench.store, bench.catalog, purpose: .talk, tools: []).connection.id == id)
    // The key is in the Keychain alone.
    let settings = String(decoding: try JSONEncoder().encode(bench.store.settings), as: UTF8.self)
    #expect(!settings.contains("a-key"))
    #expect(model.hasKey)

    model.removeAdded(id)
    #expect(model.rows.count == Connections.all.count)
    #expect(model.connection == .claudeCode && bench.store.settings.added.isEmpty)
    #expect(bench.store.settings.connection == .claudeCode)
    #expect(!model.hasKey)
  }

  @Test func aModelThatFailsItsCheckIsNotAdded() async throws {
    let model = bench(.noPictures).model
    model.openAddForm()
    let form = try #require(model.addForm)
    form.choice = "LM Studio"
    form.model = "one"
    form.checkAndAdd()
    while form.isChecking { await Task.yield() }
    #expect(form.problem?.contains("can't see your screen") == true)
    #expect(model.rows.count == Connections.all.count)
  }

  @Test func anotherModelOnAnAddedRowIsCheckedAgain() async throws {
    let bench = bench()
    let model = bench.model
    for _ in 0..<2 {
      model.openAddForm()
      let form = try #require(model.addForm)
      form.choice = "Ollama"
      form.model = "one"
      form.checkAndAdd()
      while form.isChecking { await Task.yield() }
    }
    #expect(model.rows.suffix(2).map(\.name) == ["Ollama", "Ollama 2"])
    #expect(model.rows.last?.detail == "On this Mac, at localhost:11434")
    model.modelTyped = "tw"
    #expect(model.model == "one" && model.modelMatches.map(\.value) == ["two"])
    model.modelTyped = " two "
    model.useTypedModel()
    #expect(model.model == "two" && model.isUnchecked)
    model.recheck()
    while model.rechecking != nil { await Task.yield() }
    #expect(!model.isUnchecked)
    #expect(bench.store.settings.added.map(\.model) == ["one", "two"])
  }

  @Test func closingTheFormAddsNothing() async throws {
    let store = store()
    let gate = AsyncStream<Void>.makeStream()
    let asked = Mutex(false)
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      checkModel: { _, _ in
        asked.withLock { $0 = true }
        for await _ in gate.stream { break }
        return .works(.after)
      }, listModels: { _, _ in [] })
    model.openAddForm()
    let form = try #require(model.addForm)
    form.choice = "Ollama"
    form.model = "one"
    form.checkAndAdd()
    while !asked.withLock({ $0 }) { await Task.yield() }
    model.closeAddForm()
    gate.continuation.yield()
    for _ in 0..<50 { await Task.yield() }
    #expect(store.settings.added.isEmpty)
  }

  /// A choice made while a model is checked stands.
  @Test func aModelAddedLateDoesntTakeOver() async throws {
    let store = store()
    let gate = AsyncStream<Void>.makeStream()
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      checkModel: { _, _ in
        for await _ in gate.stream { break }
        return .works(.after)
      }, listModels: { _, _ in [] })
    model.openAddForm()
    let form = try #require(model.addForm)
    form.choice = "Ollama"
    form.model = "one"
    form.checkAndAdd()
    model.connection = .codex
    gate.continuation.yield()
    while store.settings.added.isEmpty { await Task.yield() }
    #expect(model.connection == .codex && model.addForm == nil)
  }

  @Test func aFailedCheckStaysOnTheRow() async throws {
    let store = store()
    let added = AddedModel(name: "L", address: try AddedModel.address("localhost:1/v1"), takesKey: false, model: "a")
    store.settings.keep(added)
    store.settings.connection = added.id
    let model = bench(.noTools, store: store).model
    model.model = "b"
    #expect(model.isUnchecked && model.checkProblem == nil)
    model.recheck()
    while model.rechecking != nil { await Task.yield() }
    #expect(model.isUnchecked && model.checkProblem?.contains("can't work your Mac") == true)
    model.model = "c"
    #expect(model.checkProblem == nil)
  }

  /// A model saved by another build doesn't take the others with it.
  @Test func anUnreadableModelDoesntLoseTheOthers() throws {
    let json =
      #"{"added":[{"id":"added-1"},{"id":"added-2","name":"N","address":"https://example.com/v1","takesKey":true,"model":"m","pictures":"new"}]}"#
    let settings = try JSONDecoder().decode(SosiaSettings.self, from: Data(json.utf8))
    #expect(settings.added.map(\.name) == ["N"] && settings.added.first?.pictures == .after)
  }

  @Test func aModelIsFoundByAnyOfItsWords() {
    let models = [ModelInfo(value: "a/big-1", label: "Big One"), ModelInfo(value: "b/small", label: "Small")]
    #expect(ModelSearch.matches("one big", in: models).map(\.value) == ["a/big-1"])
    #expect(ModelSearch.matches("", in: models).count == 2)
    #expect(ModelSearch.matches("b/small", in: models).isEmpty)
  }

  /// A connection that can't search the web borrows one that can, and says which; with none, it says so.
  @Test func researchBorrowsAConnectionThatCanSearch() async throws {
    var lender = PretendConnection()
    lender.hasWebSearch = true
    let store = store()
    let added = AddedModel(
      name: "Local", address: try AddedModel.address("localhost:1/v1"), takesKey: false, model: "m")
    store.settings.keep(added)
    store.settings.connection = added.id
    let catalog = ModelCatalog(defaults: nil)
    let lent = try await Talk.makeResearchBrain(store, catalog, host: NoTools(), in: [lender], hasKey: { _ in false })
    #expect(lent.lentBy == "Pretend, on your plan" && lent.brain is FakeBrain)
    lender.state = .signedOut
    await #expect(throws: BrainFailure.self) {
      try await Talk.makeResearchBrain(store, catalog, host: NoTools(), in: [lender], hasKey: { _ in false })
    }
    // One that can search uses its own.
    store.settings.connection = .pretend
    let own = try await Talk.makeResearchBrain(store, catalog, host: NoTools(), in: [lender], hasKey: { _ in false })
    #expect(own.lentBy == nil)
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
      "/Brain/ClaudeCode/", "/Brain/ClaudeAPI/", "/Brain/Codex/", "/Brain/Grok/", "/Brain/OpenAI/",
      "/Brain/Added/", "/Features/Coding/", "/sosia-chat/",
    ]
    let exceptions = ["Connection.swift", "Settings.swift", "ModelCatalog.swift"]
    let codingApps = [
      "Claude Code"
    ]
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let names = ["claude", "anthropic", "openai", "chatgpt", "x.ai"]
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
