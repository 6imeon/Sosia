import Synchronization

/// Halts Hands at once, locally (SPEC §11; docs/research/eyes-hands-safety.md §5, §7.5). Stop and the user's own
/// input both end every run that is acting: Hands checks its ticket before each primitive step (a click, a key, a
/// character), so nothing more is posted after `stop()` returns. No actor hop and no model round trip.
///
/// A halt is latched: no new step starts until `resume()`, which comes with the user's next turn or the next wake.
/// So the model can't carry on with the next step of a task the user has just taken over. A takeover, never Stop, is also
/// lifted once they have been still a while (`liftTakeover`).
public final class StopController: Sendable {
  public enum Halt: Error, Sendable, Equatable {
    case stopped
    /// The user moved, clicked, scrolled or typed while Sosia was acting, or between its steps.
    case userTookOver

    public var words: String {
      switch self {
      case .stopped: "stopped: the user stopped Sosia"
      case .userTookOver: "interrupted_by_user: the user took over the mouse or keyboard; don't resume unless asked"
      }
    }
  }

  /// One acting run, or one step on its way to acting (`mark()`).
  public struct Ticket: Sendable, Equatable {
    let generation: Int
    let resumes: Int
  }

  /// A pause the owner's input made: which one it is, and what they have done since it began (plan 118).
  public struct Takeover: Sendable, Equatable {
    let resumes: Int
    let inputs: Int
    /// They typed in an app since it began.
    public let typed: Bool

    /// The same pause, whatever they did in it.
    public func isSame(as other: Takeover) -> Bool { resumes == other.resumes }
  }

  private struct State {
    var generation = 0
    /// Bumped by `resume()`: a step from before the user's new turn or a new wake must not carry on.
    var resumes = 0
    var reason = Halt.stopped
    var acting = 0
    /// Set by a halt; cleared by `resume()`.
    var latched: Halt?
    /// Counts the user's input, so a pause is lifted only if nothing came since it was judged (plan 118).
    var inputs = 0
    /// The user typed in an app during the latched takeover.
    var typed = false
    /// Sosia has acted since the user's last turn, so their input between steps is a takeover too.
    var actedThisTurn = false
    /// The step acts in an app behind the owner's (plan 76): what they do in their own is no takeover.
    var isBehind = false
  }

  private let state = Mutex(State())

  public init() {}

  /// Starts an acting run. While any run is acting, the user's input halts it.
  public func begin() -> Ticket {
    state.withLock { state in
      state.acting += 1
      state.actedThisTurn = true
      return Ticket(generation: state.generation, resumes: state.resumes)
    }
  }

  /// A ticket for a step that hasn't started acting yet (it is waiting for the pointer or the confirm). `check`
  /// fails if a halt came meanwhile, even one that a new turn or wake has since lifted.
  public func mark() -> Ticket {
    state.withLock { Ticket(generation: $0.generation, resumes: $0.resumes) }
  }

  public func end(_ ticket: Ticket) {
    state.withLock { $0.acting = max(0, $0.acting - 1) }
  }

  /// Throws if the run was halted since it began, a halt is latched, or the user has had a new turn since.
  public func check(_ ticket: Ticket) throws(Halt) {
    let halted = state.withLock { state in
      state.latched
        ?? (state.generation == ticket.generation && state.resumes == ticket.resumes ? nil : state.reason)
    }
    if let halted { throw halted }
  }

  /// The latched halt, if any: no step may start while there is one.
  public var halted: Halt? { state.withLock { $0.latched } }

  public var isActing: Bool { state.withLock { $0.acting > 0 } }

  /// Esc-Esc or the Stop control.
  public func stop() {
    state.withLock { state in
      state.generation += 1
      state.reason = .stopped
      state.latched = .stopped
    }
  }

  /// Real input from the user. It halts a run that is acting, and latches once Sosia has acted this turn. Returns
  /// true when it newly latched a takeover, so the overlay can say so once. `isTyping`: a key typed in an app.
  @discardableResult
  public func userInput(isTyping: Bool = false) -> Bool {
    state.withLock { state in
      state.inputs += 1
      if isTyping, state.latched != nil { state.typed = true }
      if state.isBehind { return false }
      if state.acting > 0 {
        state.generation += 1
        state.reason = .userTookOver
      } else if !state.actedThisTurn {
        return false
      }
      guard state.latched == nil else { return false }
      state.latched = .userTookOver
      state.typed = isTyping
      return true
    }
  }

  /// A step begins or ends in an app behind the owner's (plan 76). Stop still ends it at once.
  public func behind(_ on: Bool) { state.withLock { $0.isBehind = on } }

  /// Sosia hands the screen to the user, to do a step it showed (plan 26): their input from now on is theirs to give,
  /// not a takeover, until Sosia acts again. A step that is acting still halts on any input, and a latched halt
  /// stays.
  public func handOver() {
    state.withLock { state in
      guard state.acting == 0 else { return }
      state.actedThisTurn = false
    }
  }

  /// A background task takes the hands once the owner is idle again (plan 30): a pause from their input is lifted, so
  /// the step can go, and their input from now on pauses it, even before it acts (while its app comes forward).
  /// Stop stays latched.
  public func liftTakeover() {
    state.withLock { state in
      state.actedThisTurn = true
      guard state.latched == .userTookOver else { return }
      state.latched = nil
      state.resumes += 1
    }
  }

  /// The pause the user's input made, while it lasts. Nil after Stop.
  public var takeover: Takeover? {
    state.withLock { state in
      guard state.latched == .userTookOver else { return nil }
      return Takeover(resumes: state.resumes, inputs: state.inputs, typed: state.typed)
    }
  }

  /// Lifts that pause once the user has been still a while (plan 118). False, with nothing lifted, if Stop, a new turn or
  /// any input of theirs came since `takeover` was read. Steps from before stay halted, and their next input pauses again.
  public func liftTakeover(_ takeover: Takeover) -> Bool {
    state.withLock { state in
      guard state.latched == .userTookOver, state.resumes == takeover.resumes, state.inputs == takeover.inputs else {
        return false
      }
      state.latched = nil
      state.actedThisTurn = true
      state.resumes += 1
      return true
    }
  }

  /// The user's next turn, or a new wake: steps may start again.
  public func resume() {
    state.withLock { state in
      state.latched = nil
      state.actedThisTurn = false
      state.resumes += 1
    }
  }
}
