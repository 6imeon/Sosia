import Darwin
import Synchronization

// One mouse, one keyboard, one owner (docs/research/long-tasks.md, "The hard limit"; docs/plan/30-background-tasks.md).
// Only one of Sosia's sessions acts at a time: the conductor, which hears the owner, or one background task.

/// Who holds the hands.
public enum HandsHolder: Sendable, Hashable {
  case conductor
  /// A background task, by its board id.
  case task(Int)
}

/// Who gets the hands next. Pure, so the order can be tested: the conductor goes first, and blocks tasks while it
/// waits; a task goes only when the hands are free, the conductor isn't waiting and the task is ready (the owner
/// idle, no turn of the conductor's under way).
public struct HandsQueue: Sendable, Equatable {
  public private(set) var holder: HandsHolder?
  /// The conductor is waiting for the hands.
  public private(set) var conductorWaiting = false

  public init() {}

  /// Asks for the hands; true when granted.
  public mutating func take(_ who: HandsHolder, ready: Bool = true) -> Bool {
    if holder == who { return true }
    switch who {
    case .conductor:
      guard holder == nil else {
        conductorWaiting = true
        return false
      }
      conductorWaiting = false
      holder = .conductor
      return true
    case .task:
      guard holder == nil, !conductorWaiting, ready else { return false }
      holder = who
      return true
    }
  }

  /// Whether `who` could be granted the hands now, if ready.
  public func couldGrant(_ who: HandsHolder) -> Bool {
    holder == who || (holder == nil && (who == .conductor || !conductorWaiting))
  }

  /// The conductor stopped waiting (its step was cut).
  public mutating func gaveUp(_ who: HandsHolder) {
    if who == .conductor { conductorWaiting = false }
  }

  public mutating func release(_ who: HandsHolder) {
    if holder == who { holder = nil }
  }
}

/// The hands, shared by every session. `take` waits, checking every `poll`, until the queue grants them or the
/// caller's task is cancelled or `stillWanted` says no (Stop).
public final class HandsLock: Sendable {
  private let queue = Mutex(HandsQueue())
  private let poll: Duration

  public init(poll: Duration = .milliseconds(100)) {
    self.poll = poll
  }

  public var holder: HandsHolder? { queue.withLock { $0.holder } }

  /// Waits for the hands. `ready` is asked at each check, for a task: the owner idle and the conductor quiet.
  /// Returns false if the wait was given up.
  public func take(
    _ who: HandsHolder, ready: @Sendable () -> Bool = { true }, stillWanted: @Sendable () -> Bool = { true }
  ) async -> Bool {
    while true {
      // Asked outside the lock, and only when it could matter: it may ask the system which app is in front (plan 34).
      let asks = who != .conductor && queue.withLock { $0.couldGrant(who) }
      let isReady = asks && ready()
      let granted = queue.withLock { $0.take(who, ready: isReady) }
      if granted { return true }
      if Task.isCancelled || !stillWanted() {
        queue.withLock { $0.gaveUp(who) }
        return false
      }
      try? await Task.sleep(for: poll)
    }
  }

  public func release(_ who: HandsHolder) {
    queue.withLock { $0.release(who) }
  }
}

/// When the owner last used the mouse or keyboard (plan 30): a background task acts only once they have been idle a
/// while. Fed by the input watcher's callback, which may run on the event tap's thread.
public final class OwnerIdle: Sendable {
  private let last = Mutex<ContinuousClock.Instant?>(nil)
  private let lastReach = Mutex<ContinuousClock.Instant?>(nil)
  /// When the owner last clicked, typed or scrolled in each app (plan 109).
  private let uses = Mutex<[pid_t: ContinuousClock.Instant]>([:])

  public init() {}

  /// `mayReachAnApp`: a click, Return or an app-switching shortcut, which can bring another app forward (plan 76).
  public func input(mayReachAnApp: Bool = false, at now: ContinuousClock.Instant = .now) {
    last.withLock { $0 = now }
    if mayReachAnApp { lastReach.withLock { $0 = now } }
  }

  /// Whether the owner did something within `time` that could have brought another app forward.
  public func reached(within time: Duration, now: ContinuousClock.Instant = .now) -> Bool {
    lastReach.withLock { $0 }.map { now - $0 <= time } ?? false
  }

  public func use(of app: pid_t, at now: ContinuousClock.Instant = .now) { uses.withLock { $0[app] = now } }

  /// Whether the owner has clicked, typed or scrolled in that app since `time`.
  public func used(_ app: pid_t, since time: ContinuousClock.Instant) -> Bool {
    uses.withLock { $0[app] }.map { $0 >= time } ?? false
  }

  /// Whether the owner has used nothing for `quiet`. True if they haven't used anything since Sosia started.
  public func idle(for quiet: Duration, now: ContinuousClock.Instant = .now) -> Bool {
    guard let last = last.withLock({ $0 }) else { return true }
    return now - last >= quiet
  }
}
