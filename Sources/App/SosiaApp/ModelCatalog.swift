import Brain
import Foundation
import Observation
import os

/// What each connection offers and how much of it is used (plans 42 and 47, docs/research/model-list.md). A plan's
/// models come with every start of its program; a key's are fetched. All are kept between launches, so the settings
/// window shows them before a brain next starts.
@Observable
final class ModelCatalog {
  static let key = "models.v1"
  /// A key's list is fetched again at most this often, unless the key changed.
  static let refetchAfter: TimeInterval = 600
  /// After a failed fetch, the next try waits this long.
  static let retryAfter: TimeInterval = 60
  /// A plan's program is asked how it stands at most this often: soon enough to notice a sign-in in Terminal.
  static let recheckAfter: TimeInterval = 2

  private struct Saved: Codable {
    var lists: [ConnectionID: [ModelInfo]] = [:]
    var usage: [ConnectionID: [UsageWindow]] = [:]

    init(lists: [ConnectionID: [ModelInfo]], usage: [ConnectionID: [UsageWindow]]) {
      (self.lists, self.usage) = (lists, usage)
    }

    private enum CodingKeys: String, CodingKey { case lists, usage }
    /// The two lists there were before plan 47.
    private enum OldKeys: String, CodingKey { case claudeCode, claudeAPI }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      usage = (try? container.decodeIfPresent([ConnectionID: [UsageWindow]].self, forKey: .usage)) ?? [:]
      if let lists = try container.decodeIfPresent([ConnectionID: [ModelInfo]].self, forKey: .lists) {
        self.lists = lists
        return
      }
      let old = try decoder.container(keyedBy: OldKeys.self)
      for (key, id) in [(OldKeys.claudeCode, ConnectionID.claudeCode), (.claudeAPI, .claudeAPI)] {
        lists[id] = try old.decodeIfPresent([ModelInfo].self, forKey: key)
      }
    }
  }

  /// One connection's fetches.
  private struct Fetches {
    var next: Date?
    var running = false
    /// A forced fetch asked for while another ran: it runs when that one ends, as the key may have changed.
    var forcedWaiting = false
    /// Counts the keys: a fetch begun with an earlier one has nothing to say.
    var keyNumber = 0
  }

  /// Nil keeps everything in memory only, for tests.
  private let defaults: UserDefaults?
  private let own: [any Connection]
  /// The models the owner added (plan 51), as they are now.
  private let added: () -> [any Connection]
  private var lists: [ConnectionID: [ModelInfo]]
  private var windows: [ConnectionID: [UsageWindow]]
  /// Why the last fetch of a key's list failed, in the window's words; none once one succeeds.
  private var problems: [ConnectionID: String] = [:]
  /// What each plan's program last said about itself. Not saved: it can change while Sosia isn't looking.
  private var states: [ConnectionID: PlanState] = [:]
  @ObservationIgnored private var checkingPlans = false
  @ObservationIgnored private var checkAgain = false
  @ObservationIgnored private var nextCheck: Date?
  @ObservationIgnored private var fetches: [ConnectionID: Fetches] = [:]
  private static let log = Logger(subsystem: "app.sosia", category: "models")

  init(
    defaults: UserDefaults? = .standard, connections: [any Connection] = Connections.all,
    added: @escaping () -> [any Connection] = { [] }
  ) {
    self.defaults = defaults
    own = connections
    self.added = added
    let saved = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    lists = saved?.lists ?? [:]
    windows = saved?.usage ?? [:]
  }

  func models(on id: ConnectionID) -> [ModelInfo] { lists[id] ?? [] }

  /// The account's entry for `model` on that connection; nil when it doesn't list it, or no list has come yet.
  func entry(for model: String, on id: ConnectionID) -> ModelInfo? { models(on: id).first { $0.value == model } }

  /// A list a brain learnt as it started. An empty one never replaces one.
  func set(_ models: [ModelInfo], on id: ConnectionID) {
    guard !models.isEmpty, models != lists[id] else { return }
    lists[id] = models
    save()
  }

  /// A plan's usage, as its latest request said.
  func set(_ usage: PlanUsage, on id: ConnectionID) {
    guard !usage.windows.isEmpty, usage.windows != windows[id] else { return }
    windows[id] = usage.windows
    save()
  }

  /// The plan's limits that haven't started afresh since they were read.
  func usage(on id: ConnectionID, now: Date = Date()) -> [UsageWindow] {
    (windows[id] ?? []).filter { $0.resetsAt.map { $0 > now } ?? true }
  }

  func problem(on id: ConnectionID) -> String? { problems[id] }

  func planState(on id: ConnectionID) -> PlanState? { states[id] }

  func set(_ state: PlanState, on id: ConnectionID) {
    if states[id] != state { states[id] = state }
  }

  /// Asks each plan's program whether it is there and signed in, one after another: at most every `recheckAfter`, as
  /// the window asks each time it comes forward. Off the main actor, since each starts a program.
  func checkPlans() async {
    guard !checkingPlans else {
      checkAgain = true
      return
    }
    if let nextCheck, Date() < nextCheck { return }
    checkingPlans = true
    for connection in own where connection.payment == .plan {
      // No answer this time says nothing new.
      if let state = await Task.detached(operation: { await connection.planState() }).value {
        set(state, on: connection.id)
      }
    }
    nextCheck = Date().addingTimeInterval(Self.recheckAfter)
    checkingPlans = false
    // Asked for meanwhile: the owner may have just signed in.
    guard checkAgain else { return }
    checkAgain = false
    nextCheck = nil
    await checkPlans()
  }

  /// The key was removed or replaced: its list is not the next key's.
  func forget(_ id: ConnectionID) {
    lists[id] = nil
    problems[id] = nil
    fetches[id, default: Fetches()].next = nil
    fetches[id]?.keyNumber += 1
    save()
  }

  /// Fetches a key's list, or that of a server that takes no key: at most every `refetchAfter`, or a minute after a
  /// failure, unless `force`. A failure keeps the last list and says why. Does nothing for a plan.
  func refresh(_ id: ConnectionID, key: @escaping @Sendable () -> String?, force: Bool = false) async {
    guard let connection = (own + added()).first(where: { $0.id == id }),
      connection.payment != .plan
    else { return }
    guard fetches[id]?.running != true else {
      if force { fetches[id]?.forcedWaiting = true }
      return
    }
    if !force, let next = fetches[id]?.next, Date() < next { return }
    fetches[id, default: Fetches()].running = true
    await fetch(connection, key: key)
    while fetches[id]?.forcedWaiting == true {
      fetches[id]?.forcedWaiting = false
      await fetch(connection, key: key)
    }
    fetches[id]?.running = false
  }

  private func fetch(_ connection: any Connection, key: @escaping @Sendable () -> String?) async {
    let id = connection.id
    let keyNumber = fetches[id]?.keyNumber
    let takesKey = connection.payment == .key
    // Off the main actor: a Keychain prompt would otherwise hold up the window.
    let key = takesKey ? await Task.detached(operation: { key() }).value : nil
    guard !takesKey || key?.isEmpty == false else { return }
    do {
      let models = try await connection.models(key: key ?? "")
      guard let models, fetches[id]?.keyNumber == keyNumber else { return }
      fetches[id]?.next = Date().addingTimeInterval(Self.refetchAfter)
      problems[id] = nil
      guard models != lists[id] else { return }
      lists[id] = models
      save()
    } catch let failure as ModelListFailure {
      Self.log.error("a model list didn't load: HTTP \(failure.status, privacy: .public)")
      if fetches[id]?.keyNumber == keyNumber {
        failed(
          id,
          takesKey ? Self.problem(status: failure.status) : "Its models couldn't be listed (error \(failure.status)).")
      }
    } catch {
      Self.log.error("a model list didn't load: \(String(describing: type(of: error)), privacy: .public)")
      guard fetches[id]?.keyNumber == keyNumber else { return }
      failed(
        id,
        takesKey
          ? "Your key's models couldn't be loaded. Sosia will try again."
          : "\(connection.name) didn't answer, so its models can't be listed.")
    }
  }

  private func failed(_ id: ConnectionID, _ problem: String) {
    fetches[id]?.next = Date().addingTimeInterval(Self.retryAfter)
    problems[id] = problem
  }

  static func problem(status: Int) -> String {
    status == 401 || status == 403
      ? "The API refused the key, so its models can't be listed."
      : "Your key's models couldn't be loaded (error \(status)). Sosia will try again."
  }

  private func save() {
    guard let defaults, let data = try? JSONEncoder().encode(Saved(lists: lists, usage: windows)) else { return }
    defaults.set(data, forKey: Self.key)
  }
}
