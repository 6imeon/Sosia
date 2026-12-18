import AXKit
import AppKit
import Eyes
import Synchronization

/// Prepares while the user talks (SPEC §9 tactic 6, docs/research/feel.md §5): when their words so far name a
/// running app, that app's accessibility tree is switched on, so the first snapshot of an Electron or Chromium app
/// doesn't wait for it. It never launches, activates or reads an app; the one change it makes is the tree switch
/// the first snapshot would set anyway, and only in an app the user named (plan 08, "Different from the design").
/// Each app once per session.
nonisolated final class AppWarmer: Sendable {
  typealias Warm = @Sendable (AppInfo, _ isAwake: @escaping @Sendable () -> Bool) async -> Void

  private struct State {
    var awake = false
    var warmed: Set<pid_t> = []
  }

  private let running: @Sendable () -> [AppInfo]
  private let warm: Warm
  private let state = Mutex(State())

  init(running: @escaping @Sendable () -> [AppInfo] = AppWarmer.runningApps, warm: @escaping Warm) {
    self.running = running
    self.warm = warm
  }

  convenience init(snapshotter: Snapshotter) {
    self.init { app, isAwake in await snapshotter.warm(app, isAwake: isAwake) }
  }

  private var isAwake: Bool { state.withLock { $0.awake } }

  func wake() { state.withLock { $0 = State(awake: true) } }

  /// Before the trees are put back: a warm still queued then does nothing.
  func sleep() { state.withLock { $0 = State() } }

  /// The user's words so far in this utterance. Holds what was said: never log it.
  func heard(_ words: String) {
    guard isAwake else { return }
    let named = Self.named(in: words, among: running())
    let fresh = state.withLock { state in named.filter { state.warmed.insert($0.pid).inserted } }
    guard !fresh.isEmpty else { return }
    for app in fresh {
      Task.detached { [self] in await warm(app) { self.isAwake } }
    }
  }

  /// The apps whose name the words say, as whole words, ignoring case and punctuation. A vendor's app also
  /// answers to its own name ("Chrome" for Google Chrome).
  static func named(in words: String, among apps: [AppInfo]) -> [AppInfo] {
    let said = " " + normalised(words) + " "
    return apps.filter { app in
      names(for: app.name).contains { said.contains(" " + $0 + " ") }
    }
  }

  static let vendors: Set<String> = ["google", "microsoft", "adobe", "apple"]

  static func names(for name: String) -> [String] {
    let full = normalised(name)
    guard full.count >= 3 else { return [] }
    let parts = full.split(separator: " ")
    if parts.count > 1, let first = parts.first, vendors.contains(String(first)) {
      let rest = parts.dropFirst().joined(separator: " ")
      return rest.count >= 3 ? [full, rest] : [full]
    }
    return [full]
  }

  static func normalised(_ text: String) -> String {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
  }

  /// The apps in the Dock, other than Sosia.
  @Sendable static func runningApps() -> [AppInfo] {
    let me = ProcessInfo.processInfo.processIdentifier
    return NSWorkspace.shared.runningApplications.compactMap { app in
      guard app.activationPolicy == .regular, !app.isTerminated, app.processIdentifier != me,
        let name = app.localizedName
      else { return nil }
      return AppInfo(pid: app.processIdentifier, bundleID: app.bundleIdentifier, name: name)
    }
  }
}
