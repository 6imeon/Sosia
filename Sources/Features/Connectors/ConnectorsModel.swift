import AppKit
import Brain
import Foundation
import Observation

/// How connecting a service from a conversation ended (plan 85).
nonisolated enum ConnectEnd: Equatable, Sendable {
  case connected
  /// Why not, in words.
  case failed(String)
}

/// What the connectors' window shows and does (plan 85): the services Sosia is ready for, the owner's home (plan 82), and
/// connectors the owner adds (plan 74).
@Observable
final class ConnectorsModel {
  enum Page: Hashable {
    /// A service's, or that of one the owner added.
    static func of(_ id: String) -> Page { Service.with(id) == nil ? .own(id) : .service(id) }

    /// Its logo, when it has one.
    var art: String? {
      switch self {
      case .service(let id): id
      case .home: "home"
      case .own, .add, .news: nil
      }
    }

    case service(String)
    case home
    /// Headlines, from the papers the owner turns on (plan 114).
    case news
    /// One the owner added, by its id.
    case own(String)
    case add
  }

  /// How a page stands.
  enum Stage: Equatable {
    case before
    /// Looking for the owner's home, or it is being typed in.
    case finding
    case signingIn(code: String?)
    case connected
    case signedOut
  }

  /// What signing in needs from outside. Tests give their own.
  struct Ways {
    var signIn: (URL, String, @escaping @Sendable (URL) -> Void) async throws -> ServiceKey? = {
      try await ServiceSignIn.signIn(to: $0, named: $1, open: $2)
    }
    var code: (_ client: String, _ start: URL, _ scope: String, _ name: String) async throws -> ServiceSignIn.Code = {
      try await ServiceSignIn.code(client: $0, at: $1, scope: $2, $3)
    }
    var typed: (ServiceSignIn.Code, _ client: String, _ token: URL, _ name: String) async throws -> ServiceKey = {
      try await ServiceSignIn.key(for: $0, client: $1, at: $2, $3)
    }
    var copy: (String) -> Void = { text in
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    }
    var keys = ServiceKeys.shared
    var forget: (ServiceKey) async -> Void = { await ServiceSignIn.signOut($0) }
    /// Starts one and asks what it can do: how many things.
    var count: (Connector) async throws -> Int = { try await Ways.count($0) }
    var open: @MainActor @Sendable (URL) -> Void = { NSWorkspace.shared.open($0) }

    private static func count(_ connector: Connector) async throws -> Int {
      let desk = ConnectorDesk()
      do {
        let count = try await desk.ready(connector, isStopped: { Task.isCancelled }).tools.count
        await desk.closeAll()
        return count
      } catch {
        await desk.closeAll()
        throw error
      }
    }
  }

  var page: Page {
    didSet {
      guard page != oldValue else { return }
      problems[oldValue] = nil
      lookHome()
    }
  }
  private(set) var choices: ConnectorChoices
  /// Why the last thing on a page didn't work.
  private var problems: [Page: String] = [:]
  var problem: String? { problems[page] }
  /// How many things each can do, once Sosia has asked it.
  private(set) var counts: [String: Int] = [:]
  private var signing: (page: Page, code: String?)?
  /// Those that no longer let Sosia in.
  private var lost: Set<String> = []
  let home: HomeForm
  let news: NewsForm

  @ObservationIgnored private let saved: () -> ConnectorChoices
  @ObservationIgnored private let save: (ConnectorChoices) -> Void
  @ObservationIgnored private let ways: Ways
  @ObservationIgnored private var work: Task<ConnectEnd, Never>?
  /// Goes up with each sign-in, and with a cancel: an older one then changes nothing here.
  @ObservationIgnored private var turn = 0
  /// The last page the browser was sent to, to open again.
  @ObservationIgnored private var sent: URL?

  init(
    saved: @escaping () -> ConnectorChoices, save: @escaping (ConnectorChoices) -> Void, home: HomeForm,
    news: NewsForm = NewsForm(), ways: Ways
  ) {
    (self.saved, self.save, self.home, self.news, self.ways) = (saved, save, home, news, ways)
    let choices = saved()
    self.choices = choices
    page = choices.servers.first?.page ?? .service(Service.all[0].id)
  }

  /// The settings again, as something else may have changed them, and which services still let Sosia in.
  func refresh() {
    choices = saved()
    news.refresh()
    lookHome()
    let keys = ways.keys
    for one in choices.servers where one.web != nil && one.isOn {
      Task {
        do {
          _ = try await keys.key(for: one)
          lost.remove(one.id)
        } catch WebTransport.KeyProblem.signedOut { lost.insert(one.id) } catch {}
      }
    }
  }

  /// The window has closed.
  func close() {
    home.rest()
    news.rest()
    newSecret = ""
  }

  /// Looks for the owner's home, or watches the line to it, only while its page shows.
  private func lookHome() {
    if page == .home { home.look(for: choices.home) } else { home.rest() }
  }

  private func change(_ edit: (inout ConnectorChoices) -> Void) {
    let old = saved()
    var new = old
    edit(&new)
    choices = new
    guard new != old else { return }
    save(new)
    lookHome()
  }

  // MARK: The pages

  /// Along the bottom: the services, the home, then the owner's own.
  var pages: [Page] {
    Service.all.map { .service($0.id) } + [.home, .news]
      + choices.servers.filter { $0.service == nil }.map { .own($0.id) }
  }

  func show(named name: String?) {
    guard let name else { return }
    if let one = choices.servers.first(where: { Service.isSame($0.name, name) }) {
      page = one.page
    } else if let service = Service.named(name) {
      page = .service(service.id)
    } else if name.lowercased().contains("home") {
      page = .home
    } else if name.lowercased().contains("news") {
      page = .news
    }
  }

  func connector(_ page: Page) -> Connector? {
    switch page {
    case .service(let id): choices.servers.first { $0.service == id }
    case .own(let id): choices.servers.first { $0.id == id }
    case .home, .news, .add: nil
    }
  }

  func name(_ page: Page) -> String {
    switch page {
    case .service(let id): Service.with(id)?.name ?? id
    case .own: connector(page)?.name ?? ""
    case .home: "Home Assistant"
    case .news: "News"
    case .add: "Something else"
    }
  }

  func stage(_ page: Page) -> Stage {
    if let signing, signing.page == page { return .signingIn(code: signing.code) }
    if page == .home {
      if home.isSigningIn { return .signingIn(code: nil) }
      if choices.home.account != nil { return home.status == .signedOut ? .signedOut : .connected }
      return choices.home.isOn ? .finding : .before
    }
    // Nothing to connect to: its page is its switches.
    if page == .news { return .connected }
    guard let one = connector(page) else { return .before }
    return lost.contains(one.id) ? .signedOut : .connected
  }

  /// It is connected and used: its mark on the logo.
  func isInUse(_ page: Page) -> Bool {
    if page == .news { return !news.setting.inUse.isEmpty }
    return page == .home
      ? choices.home.inUse != nil && stage(page) == .connected && !home.words.isProblem
      : connector(page)?.isOn == true && stage(page) == .connected
  }

  /// In a line, for Settings.
  static func summary(_ choices: ConnectorChoices) -> String {
    let names = choices.connectorsInUse.map(\.name) + (choices.home.inUse == nil ? [] : ["Home Assistant"])
    return names.isEmpty ? "None yet" : names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
  }

  // MARK: Connecting

  /// From the window.
  func connect() {
    if page == .home {
      // Signed out there: again, to the same one, and what the owner chose is kept.
      if let account = choices.home.account { joinHome(at: account.url) } else { change { $0.home.isOn = true } }
    } else {
      begin(page)
    }
  }

  /// From a conversation: signs in to a service, or to one of the owner's own by its id, and says how it went.
  func connect(id: String) async -> ConnectEnd {
    let page = Page.of(id)
    if signing?.page != page { begin(page) }
    guard signing?.page == page, let work else { return .failed("it can't be signed in to") }
    return await withTaskCancellationHandler {
      await work.value
    } onCancel: {
      work.cancel()
    }
  }

  /// A code is typed on the service's page, so the window must be there to show it.
  static func showsCode(_ id: String) -> Bool {
    if case .code? = Service.with(id)?.way { true } else { false }
  }

  private func begin(_ page: Page) {
    switch page {
    case .service(let id): begin(page) { [self] in try await signIn(id) }
    case .own:
      guard let one = connector(page), let web = one.web else { return }
      begin(page) { [self] in try await keep(one, await ways.signIn(web, one.name, opener())) }
    case .home, .news, .add: break
    }
  }

  private func begin(_ page: Page, _ act: @escaping () async throws -> Void) {
    // One at a time: the last asked for.
    work?.cancel()
    turn += 1
    (signing, problems[page], sent) = ((page, nil), nil, nil)
    let (name, mine) = (name(page), turn)
    work = Task {
      let why: String?
      do {
        try await act()
        why = nil
      } catch {
        why = Self.words(error, name)
      }
      // Another has begun, or the owner pressed Cancel.
      guard turn == mine else { return .failed("it was stopped") }
      signing = nil
      // Stop, from the conversation that asked.
      guard !Task.isCancelled else { return .failed("it was stopped") }
      problems[page] = why.map { "Not connected: \($0)." }
      return why.map { .failed($0) } ?? .connected
    }
  }

  private static func words(_ error: any Error, _ name: String) -> String {
    switch error {
    case SignInFailure.failed(let why): why
    case SignInFailure.signedOut, ConnectorClient.Failure.signedOut: "\(name) said no"
    case ConnectorClient.Failure.failed(let why), ConnectorClient.Failure.refused(let why): why
    case WebTransport.KeyProblem.failed(let why): why
    case is APIKeyStore.Failure: "its key couldn’t be kept in your Keychain"
    case let error as URLError where error.code == .notConnectedToInternet: "this Mac is offline"
    default: "\(name) can’t be reached now"
    }
  }

  private func signIn(_ id: String) async throws {
    guard let service = Service.with(id) else { return }
    let key: ServiceKey?
    switch service.way {
    case .browser: key = try await ways.signIn(service.url, service.name, opener())
    case .code(let client, let start, let token, let scope):
      let code = try await ways.code(client, start, scope, service.name)
      try Task.checkCancellation()
      signing?.code = code.words
      ways.copy(code.words)
      send(to: code.page)
      key = try await ways.typed(code, client, token, service.name)
    }
    let old = choices.servers.first { $0.service == id }
    let one =
      old ?? Connector(name: service.name, web: service.url, service: service.id, signsIn: key != nil)
    try await keep(one, key)
  }

  private func opener() -> @Sendable (URL) -> Void {
    { [weak self] url in Task { @MainActor in self?.send(to: url) } }
  }

  private func send(to url: URL) {
    sent = url
    ways.open(url)
  }

  func openAgain() { sent.map(ways.open) }

  /// Its key first, then a look at whether it works, and only then is it Sosia's to use.
  private func keep(_ connector: Connector, _ key: ServiceKey?) async throws {
    var one = connector
    (one.isOn, one.since, one.signsIn) = (true, .now, key != nil)
    let isNew = !choices.servers.contains { $0.id == one.id }
    var old: ServiceKey?
    do {
      try Task.checkCancellation()
      if one.web != nil { old = try await ways.keys.keep(key, for: one) }
      counts[one.id] = try await ways.count(one)
      try Task.checkCancellation()
    } catch {
      // What doesn't work leaves nothing behind, here or there.
      if isNew { forget(one) } else if let old { _ = try? await ways.keys.keep(old, for: one) }
      if !isNew || Task.isCancelled { tell(key) }
      throw error
    }
    lost.remove(one.id)
    tell(old)
    change { choices in
      // One the owner added earlier under this service's name would be taken for it.
      for index in choices.servers.indices
      where one.service != nil && choices.servers[index].id != one.id
        && Service.isSame(choices.servers[index].name, one.name)
      {
        choices.servers[index].name += " (yours)"
      }
      if let index = choices.servers.firstIndex(where: { $0.id == one.id }) {
        choices.servers[index] = one
      } else {
        choices.servers.append(one)
      }
    }
  }

  func cancel() {
    guard page == .home else {
      guard signing?.page == page else { return }
      work?.cancel()
      turn += 1
      signing = nil
      return
    }
    home.cancel()
    if choices.home.account == nil { change { $0.home.isOn = false } }
  }

  func disconnect() {
    if page == .home { return leaveHome() }
    guard let one = connector(page) else { return }
    let left = page
    change { $0.servers.removeAll { $0.id == one.id } }
    lost.remove(one.id)
    if case .own = left { page = .add }
    forget(one)
  }

  /// In a task of its own: a sign-in that was stopped must still be ended there.
  private func forget(_ one: Connector) {
    let shown = page
    Task {
      do {
        if one.web == nil { try one.secret.remove() } else { tell(try await ways.keys.drop(one)) }
      } catch {
        problems[shown] =
          "The key to \(one.name) couldn’t be taken out of your Keychain. In Keychain Access it is “Sosia: \(one.name)”."
      }
    }
  }

  /// Asks the service to forget a key.
  private func tell(_ key: ServiceKey?) {
    guard let key, !key.access.isEmpty else { return }
    Task { await ways.forget(key) }
  }

  // MARK: What it may do

  func set(_ path: WritableKeyPath<Connector, Bool>, _ isSet: Bool) {
    guard let id = connector(page)?.id else { return }
    change { choices in
      if let index = choices.servers.firstIndex(where: { $0.id == id }) {
        choices.servers[index][keyPath: path] = isSet
      }
    }
  }

  // MARK: The home

  func editHome(_ edit: (inout HomeSetting) -> Void) { change { edit(&$0.home) } }

  func joinHome(at url: URL? = nil) {
    home.start(at: url) { [weak self] account in self?.editHome { ($0.account, $0.isOn) = (account, true) } }
  }

  /// The owner says this network is theirs too.
  func allowHomeHere() { editHome { $0.account?.networks.formUnion(HomeNetwork.marks()) } }

  func leaveHome() {
    guard let account = choices.home.account else { return }
    // What was let through belongs to that home.
    editHome { ($0.account, $0.free, $0.leftOut, $0.isOn) = (nil, [], [], false) }
    home.leave(account)
  }

  // MARK: Something else

  enum Kind: Hashable { case web, program }
  var newKind = Kind.web
  var newName = ""
  var newAddress = ""
  var newCommand = ""
  var newSecret = ""

  var canAdd: Bool {
    func isGiven(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }
    return signing == nil && isGiven(newName) && isGiven(newKind == .web ? newAddress : newCommand)
  }

  func add() {
    guard canAdd else { return }
    let name = Notebook.oneLine(newName)
    guard
      !(choices.servers.map(\.name) + Service.all.map(\.name)).contains(where: { Service.isSame($0, name) })
    else {
      problems[page] = "There is one called \(name) already."
      return
    }
    let one: Connector
    if newKind == .web {
      guard let web = Self.address(newAddress) else {
        problems[page] = "That isn’t an address Sosia can use. It must begin with https."
        return
      }
      one = Connector(name: name, web: web)
    } else {
      one = Connector(
        id: UUID().uuidString, name: name, command: newCommand.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let secret = newSecret.trimmingCharacters(in: .whitespacesAndNewlines)
    begin(.add) { [self] in
      if let web = one.web {
        try await keep(one, await ways.signIn(web, name, opener()))
      } else {
        if !secret.isEmpty {
          guard ConnectorClient.setting(secret) != nil else {
            throw SignInFailure.failed("the secret is given as NAME=value")
          }
          try one.secret.save(text: secret)
        }
        try await keep(one, nil)
      }
      (newName, newAddress, newCommand, newSecret) = ("", "", "", "")
      if page == .add { page = .own(one.id) }
    }
  }

  /// `https`, or this Mac itself, which is how one being made is tried.
  static func address(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: text.contains("://") ? text : "https://" + text), let host = url.host(),
      url.user() == nil,
      url.scheme == "https" || (url.scheme == "http" && HomeAddress.isThisMac(host))
    else { return nil }
    return url
  }
}

nonisolated extension Connector {
  @MainActor fileprivate var page: ConnectorsModel.Page {
    service.flatMap { Service.with($0) == nil ? nil : .service($0) } ?? .own(id)
  }
}
