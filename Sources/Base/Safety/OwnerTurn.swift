import CoreGraphics
import Synchronization

/// Waits while the owner does a step Sosia showed them (plan 26; docs/research/guided-steps.md §5): until they
/// click, press Return, finish typing or speak; or until Stop or the time. One wait at a time.
public final class OwnerTurn: Sendable {
  public enum Outcome: Sendable, Equatable {
    /// Where, in Quartz points.
    case clicked(at: CGPoint)
    case pressedReturn
    case typed
    case spoke
    case stopped
    case timedOut
    /// Another wait was already under way.
    case busy
  }

  /// What one input does to a wait: end it, start or restart the typing timer, or nothing. Pure, for tests.
  public enum Effect: Sendable, Equatable {
    case end(Outcome)
    case typing
    case none
  }

  public static func effect(of input: InputWatcher.Input) -> Effect {
    switch input.kind {
    case .click: .end(.clicked(at: input.location))
    // Sosia's own shortcut (mute, plan 44) is not the owner doing the step.
    case .key: input.isReturn ? .end(.pressedReturn) : input.isShortcut ? .none : .typing
    case .scroll, .move: .none
    }
  }

  /// Typing is done once no key comes for this long.
  public static let typingSettles: Duration = .milliseconds(1500)

  private struct State {
    var waiting: CheckedContinuation<Outcome, Never>?
    /// Counts the waits, so each has its own number.
    var lastWaitID = 0
    /// The number of the wait under way, set before its continuation is stored.
    var currentWait: Int?
    /// Bumped by each key, so an old typing timer can tell more keys came.
    var keys = 0
    /// The time-out and the typing timer, cancelled when the wait ends.
    var timeOut: Task<Void, Never>?
    var typing: Task<Void, Never>?
  }

  private let state = Mutex(State())
  private let settles: Duration

  public init(typingSettles: Duration = OwnerTurn.typingSettles) {
    settles = typingSettles
  }

  public var isWaiting: Bool { state.withLock { $0.waiting != nil } }

  /// Waits up to `limit` for the owner. Cancelling the task ends it as `.stopped`.
  public func wait(for limit: Duration) async -> Outcome {
    // Claim the wait first, so a refused second wait can never end this one.
    let waitID = state.withLock { state -> Int? in
      guard state.currentWait == nil else { return nil }
      state.lastWaitID += 1
      state.currentWait = state.lastWaitID
      return state.lastWaitID
    }
    guard let waitID else { return .busy }
    let mine: @Sendable (State) -> Bool = { $0.currentWait == waitID }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        // The continuation is stored first, so even a time-out that fires at once finds it.
        state.withLock { $0.waiting = continuation }
        let timeOut = Task { [weak self] in
          guard (try? await Task.sleep(for: limit)) != nil else { return }
          self?.end(.timedOut, if: mine)
        }
        state.withLock { state in
          if mine(state) { state.timeOut = timeOut } else { timeOut.cancel() }
        }
        // A cancel that came before the continuation was stored found nothing to end.
        if Task.isCancelled { end(.stopped, if: mine) }
      }
    } onCancel: {
      end(.stopped, if: mine)
    }
  }

  /// The user's input, from the tap's thread: quick, and nothing at all unless a wait is under way.
  public func input(_ input: InputWatcher.Input) {
    switch Self.effect(of: input) {
    case .none: return
    case .end(let outcome): end(outcome)
    case .typing:
      let mark = state.withLock { state -> (keys: Int, waitID: Int)? in
        guard state.waiting != nil, let waitID = state.currentWait else { return nil }
        state.keys += 1
        state.typing?.cancel()
        return (state.keys, waitID)
      }
      guard let mark else { return }
      // Still the same wait, and no key since this one.
      let latest: @Sendable (State) -> Bool = { $0.keys == mark.keys && $0.currentWait == mark.waitID }
      let settles = settles
      let typing = Task { [weak self] in
        guard (try? await Task.sleep(for: settles)) != nil else { return }
        self?.end(.typed, if: latest)
      }
      state.withLock { state in
        if latest(state), state.waiting != nil { state.typing = typing } else { typing.cancel() }
      }
    }
  }

  /// The owner spoke: their words steer the turn.
  public func spoke() { end(.spoke) }

  /// Stop, or the session ending.
  public func stopped() { end(.stopped) }

  /// Ends the wait with `outcome`, if `still` holds: a timer or a cancel checks the wait is still its own.
  private func end(_ outcome: Outcome, if still: (State) -> Bool = { _ in true }) {
    let waiting = state.withLock { state -> CheckedContinuation<Outcome, Never>? in
      guard still(state), let waiting = state.waiting else { return nil }
      state.waiting = nil
      state.currentWait = nil
      state.timeOut?.cancel()
      state.typing?.cancel()
      (state.timeOut, state.typing) = (nil, nil)
      return waiting
    }
    waiting?.resume(returning: outcome)
  }
}
