import AXKit
import AppKit
import Foundation
import Hands
import Synchronization
import UniformTypeIdentifiers

/// A browser tab that a step of Sosia's opened (plan 109). Its title is screen text: never logged.
nonisolated struct OpenedTab: Sendable, Equatable {
  enum Purpose: Sendable, Equatable {
    /// Only to find something out: it goes by itself once that has been said.
    case look
    /// It stays until it is closed with the others.
    case stays
    /// The owner has used it, wants it kept, or was asked about a step in it. It goes only when it is named.
    case owners
  }

  /// "tab3", as the model names it. Never used twice.
  var number: Int
  var key: Int
  var app: AppInfo
  var title: String
  var purpose: Purpose
  /// The task that opened it and is still at work; nil for the conductor's.
  var job: Int?
  /// A press, a click or a key opened it, not an address.
  var isByLink: Bool
  /// The model has been told of it.
  var isTold = false

  var name: String { "tab\(number)" }
  var words: String {
    "\(name) “\(Notebook.oneLine(title).prefix(50))”" + (purpose == .owners ? " (theirs now)" : "")
  }
}

/// The tabs that Sosia and its tasks opened and that are still there, as far as it knows. They outlive a sleep.
nonisolated final class OpenedTabs: Sendable {
  private struct State {
    var tabs: [OpenedTab] = []
    var last = 0
    /// What the owner did in each browser was last looked at then, and this is what they saw there.
    var checked: [pid_t: (at: ContinuousClock.Instant, front: Int?)] = [:]
    /// The app the owner had in front before a page to look something up came over it.
    var cameFrom: AppInfo?
    /// By job, as a task and the conductor each work on their own.
    var finding: [Int?: Task<Void, Never>] = [:]
    var tidying: [Int?: Task<Void, Never>] = [:]
  }
  private let state = Mutex(State())

  func of(_ job: Int?) -> [OpenedTab] { state.withLock { $0.tabs.filter { $0.job == job } } }
  func hasAny(in app: pid_t) -> Bool { state.withLock { $0.tabs.contains { $0.app.pid == app } } }

  /// Adds one, unless another session has it already.
  func add(_ tab: BrowserTab, in app: AppInfo, _ purpose: OpenedTab.Purpose, job: Int?, isByLink: Bool) {
    state.withLock { state in
      guard !state.tabs.contains(where: { $0.key == tab.key }) else { return }
      state.last += 1
      state.tabs.append(
        OpenedTab(
          number: state.last, key: tab.key, app: app, title: tab.title, purpose: purpose, job: job, isByLink: isByLink))
      if tab.isShowing, let checked = state.checked[app.pid] { state.checked[app.pid] = (checked.at, tab.key) }
    }
  }

  func remove(_ number: Int) { state.withLock { $0.tabs.removeAll { $0.number == number } } }

  func change(_ purpose: OpenedTab.Purpose, where fits: (OpenedTab) -> Bool) {
    state.withLock { state in
      for index in state.tabs.indices where fits(state.tabs[index]) { state.tabs[index].purpose = purpose }
    }
  }

  /// What a browser shows now. Those that are closed go, the rest have their new titles, and one the owner has used since the
  /// last time is theirs: the one in front now, and the one that was in front then.
  func refresh(_ now: TabsNow, in app: pid_t, used: (_ since: ContinuousClock.Instant) -> Bool) {
    let titles = Dictionary(now.tabs.map { ($0.key, $0.title) }) { first, _ in first }
    let front = now.tabs.first(where: \.isInFront)?.key
    state.withLock { state in
      state.tabs.removeAll { $0.app.pid == app && titles[$0.key] == nil }
      let before = state.checked[app]
      let isUsed = before.map { used($0.at) } ?? false
      for index in state.tabs.indices where state.tabs[index].app.pid == app {
        let key = state.tabs[index].key
        state.tabs[index].title = titles[key] ?? state.tabs[index].title
        if isUsed, key == front || key == before?.front { state.tabs[index].purpose = .owners }
      }
      state.checked[app] = (.now, front)
    }
  }

  /// The new ones the model hasn't heard of yet: once.
  func takeUntold(_ job: Int?) -> [OpenedTab] {
    state.withLock { state in
      let untold = state.tabs.filter { $0.job == job && !$0.isTold }
      for index in state.tabs.indices where state.tabs[index].job == job { state.tabs[index].isTold = true }
      return untold
    }
  }

  /// The owner's app before a page to look at came in front of it. The first counts, not the browser at the second page.
  func cameFrom(_ app: AppInfo) { state.withLock { $0.cameFrom = $0.cameFrom ?? app } }
  @discardableResult func takeCameFrom() -> AppInfo? {
    state.withLock { state in
      defer { state.cameFrom = nil }
      return state.cameFrom
    }
  }

  // MARK: What goes on beside the talk

  func finding(_ job: Int?, _ task: Task<Void, Never>) { state.withLock { $0.finding[job] = task } }

  /// The last step's new tab is found now, or not at all, before another step opens one.
  func found(_ job: Int?) async {
    guard let task = state.withLock({ $0.finding.removeValue(forKey: job) }) else { return }
    task.cancel()
    await task.value
  }

  func tidying(_ job: Int?, _ work: @escaping @Sendable () async -> Void) {
    state.withLock { state in
      state.tidying[job]?.cancel()
      state.tidying[job] = Task { await work() }
    }
  }
  func isTidying(_ job: Int?) -> Bool { state.withLock { $0.tidying[job] != nil } }
  func stopTidying(_ job: Int?) async {
    guard let task = state.withLock({ $0.tidying.removeValue(forKey: job) }) else { return }
    task.cancel()
    await task.value
  }

  /// A task is over: what it leaves open is the conductor's to close when the owner asks.
  func handOver(_ job: Int) {
    state.withLock { state in
      for index in state.tabs.indices where state.tabs[index].job == job {
        state.tabs[index].job = nil
        if state.tabs[index].purpose == .look { state.tabs[index].purpose = .stays }
      }
      state.finding[job] = nil
      state.tidying[job] = nil
    }
  }

  /// The owner stopped Sosia: nothing it opened goes by itself, now or later.
  func stopped() {
    state.withLock { state in
      for task in state.tidying.values { task.cancel() }
      state.tidying = [:]
      state.cameFrom = nil
      for index in state.tabs.indices where state.tabs[index].purpose == .look { state.tabs[index].purpose = .stays }
    }
  }
}

/// The apps that are browsers: they open web addresses and pages both, as a terminal or a meeting app doesn't.
nonisolated enum Browsers {
  private static let known = Mutex<[String: Bool]>([:])

  static func isOne(_ bundleID: String) -> Bool {
    if let answer = known.withLock({ $0[bundleID] }) { return answer }
    func opens(_ apps: [URL]) -> Bool { apps.contains { Bundle(url: $0)?.bundleIdentifier == bundleID } }
    let answer =
      URL(string: "https://example.com").map { opens(NSWorkspace.shared.urlsForApplications(toOpen: $0)) } == true
      && opens(NSWorkspace.shared.urlsForApplications(toOpen: UTType.html))
    known.withLock { $0[bundleID] = answer }
    return answer
  }
}
