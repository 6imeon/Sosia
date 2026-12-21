import Brain
import Foundation
import Observation
import os

/// The models the owner's account offers on each path (plan 42, docs/research/model-list.md). Path A's list comes
/// with every start of Claude Code; Path B's from `GET /v1/models` with the key. Both are kept between launches,
/// so the settings window shows them before Claude next starts.
@Observable
final class ModelCatalog {
  static let key = "models.v1"
  /// Path B's list is fetched again at most this often, unless the key or the path changed.
  static let refetchAfter: TimeInterval = 600
  /// After a failed fetch, the next try waits this long.
  static let retryAfter: TimeInterval = 60

  private struct Saved: Codable {
    var claudeCode: [PlanModel] = []
    var claudeAPI: [PlanModel] = []
  }

  /// Nil keeps the lists in memory only, for tests.
  private let defaults: UserDefaults?
  private(set) var claudeCode: [PlanModel]
  private(set) var claudeAPI: [PlanModel]
  /// Why the last fetch of Path B's list failed, in the window's words; nil once one succeeds.
  private(set) var apiProblem: String?
  @ObservationIgnored private var nextFetch: Date?
  @ObservationIgnored private var fetching = false
  /// A forced fetch asked for while another ran: it runs when that one ends, as the key may have changed.
  @ObservationIgnored private var forcedWaiting = false
  private static let log = Logger(subsystem: "app.sosia", category: "models")

  init(defaults: UserDefaults? = .standard) {
    self.defaults = defaults
    let saved = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    claudeCode = saved?.claudeCode ?? []
    claudeAPI = saved?.claudeAPI ?? []
  }

  func models(on brain: BrainChoice) -> [PlanModel] { brain == .claudeCode ? claudeCode : claudeAPI }

  /// The account's entry for `model` on that path; nil when it doesn't list it, or no list has come yet.
  func entry(for model: String, on brain: BrainChoice) -> PlanModel? {
    models(on: brain).first { $0.value == model }
  }

  /// Claude Code's list, from its latest `initialize`.
  func setClaudeCode(_ models: [PlanModel]) {
    guard !models.isEmpty, models != claudeCode else { return }
    claudeCode = models
    save()
  }

  /// The key was removed or replaced: its list is not the next key's.
  func forgetAPI() {
    claudeAPI = []
    apiProblem = nil
    nextFetch = nil
    save()
  }

  /// Fetches Path B's list with the key: at most every `refetchAfter`, or a minute after a failure, unless `force`.
  /// A failure keeps the last list and says why.
  func refreshAPI(
    key: @escaping @Sendable () -> String?, force: Bool = false, get: @escaping ModelList.Get = ModelList.live
  ) async {
    guard !fetching else {
      if force { forcedWaiting = true }
      return
    }
    if !force, let nextFetch, Date() < nextFetch { return }
    fetching = true
    await fetch(key: key, get: get)
    while forcedWaiting {
      forcedWaiting = false
      await fetch(key: key, get: get)
    }
    fetching = false
  }

  private func fetch(key: @escaping @Sendable () -> String?, get: @escaping ModelList.Get) async {
    // Off the main actor: a Keychain prompt would otherwise hold up the window.
    guard let key = await Task.detached(operation: { key() }).value, !key.isEmpty else { return }
    do {
      let models = try await ModelList.fetch(key: key, get: get)
      nextFetch = Date().addingTimeInterval(Self.refetchAfter)
      apiProblem = nil
      guard models != claudeAPI else { return }
      claudeAPI = models
      save()
    } catch let failure as ModelList.Failure {
      Self.log.error("the API's model list didn't load: HTTP \(failure.status, privacy: .public)")
      failed(Self.problem(status: failure.status))
    } catch {
      Self.log.error("the API's model list didn't load: \(String(describing: type(of: error)), privacy: .public)")
      failed("Your key's models couldn't be loaded. Sosia will try again.")
    }
  }

  private func failed(_ problem: String) {
    nextFetch = Date().addingTimeInterval(Self.retryAfter)
    apiProblem = problem
  }

  static func problem(status: Int) -> String {
    status == 401 || status == 403
      ? "The API refused the key, so its models can't be listed."
      : "Your key's models couldn't be loaded (error \(status)). Sosia will try again."
  }

  private func save() {
    guard let defaults, let data = try? JSONEncoder().encode(Saved(claudeCode: claudeCode, claudeAPI: claudeAPI))
    else { return }
    defaults.set(data, forKey: Self.key)
  }
}
