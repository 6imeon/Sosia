import AXKit
import Foundation
import Synchronization

/// Who is working where the owner looks (plan 34): the conductor's turn, and any task whose turn runs in the app in
/// front. A background task's step that would bring its own app forward waits until the foreground has been quiet
/// for `quietAfter`, so the owner's work in front isn't broken up by app switches.
nonisolated final class Foreground: Sendable {
  /// A task's app, as its role names it: by bundle id when it has one, else by name.
  struct TaskApp: Sendable, Equatable {
    var name: String
    var bundleID: String?

    func matches(_ app: AppInfo) -> Bool {
      if let bundleID { return app.bundleID == bundleID }
      return app.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
  }

  private struct State {
    var conductorBusy = false
    /// The owner is typing to Sosia (plan 69), which counts as the conductor's turn.
    var typing = false
    /// A review is on (plan 106): the owner is looking at their app, and nothing comes in front of it.
    var reviewing = false
    var isTheirs: Bool { conductorBusy || typing || reviewing }
    var conductorEnded: ContinuousClock.Instant?
    /// The tasks whose turns run now, by board id.
    var turns: [Int: TaskApp] = [:]
    /// When each task's last turn ended, and in which app.
    var ended: [Int: (app: TaskApp, at: ContinuousClock.Instant)] = [:]
  }

  private let state = Mutex(State())
  /// How long after a turn in front ends a task waits before it switches apps.
  let quietAfter: Duration

  /// The owner has just seen what Sosia did, and often speaks again, or the task in front takes its next turn: a few
  /// seconds past the 4 s idle rule.
  static let quiet: Duration = .seconds(10)

  init(quietAfter: Duration = Foreground.quiet) {
    self.quietAfter = quietAfter
  }

  /// A turn of the conductor's is under way: no task acts, in front or not.
  var conductorBusy: Bool { state.withLock { $0.isTheirs } }

  /// The field for typing to Sosia opened or closed.
  func typing(_ on: Bool, at now: ContinuousClock.Instant = .now) {
    state.withLock { state in
      if state.typing, !on { state.conductorEnded = now }
      state.typing = on
    }
  }

  func reviewing(_ on: Bool, at now: ContinuousClock.Instant = .now) {
    state.withLock { state in
      if state.reviewing, !on { state.conductorEnded = now }
      state.reviewing = on
    }
  }

  /// The conductor's turn began or ended.
  func conductor(busy: Bool, at now: ContinuousClock.Instant = .now) {
    state.withLock { state in
      if state.conductorBusy, !busy { state.conductorEnded = now }
      state.conductorBusy = busy
    }
  }

  func turnStarted(_ job: Int, in app: TaskApp) {
    state.withLock { $0.turns[job] = app }
  }

  func turnEnded(_ job: Int, at now: ContinuousClock.Instant = .now) {
    state.withLock { state in
      guard let app = state.turns.removeValue(forKey: job) else { return }
      state.ended[job] = (app, now)
    }
  }

  /// Whether task `job` may bring its app forward over `front`: no turn of the conductor's is under way or ended in
  /// the last `quietAfter`, and no other task's turn runs, or ended in the last `quietAfter`, in the front app.
  func mayBringForward(_ job: Int, over front: AppInfo, at now: ContinuousClock.Instant = .now) -> Bool {
    state.withLock { state in
      if state.isTheirs { return false }
      if let ended = state.conductorEnded, now - ended < quietAfter { return false }
      if state.turns.contains(where: { $0.key != job && $0.value.matches(front) }) { return false }
      return !state.ended.contains { $0.key != job && $0.value.app.matches(front) && now - $0.value.at < quietAfter }
    }
  }
}
