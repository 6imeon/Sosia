import Synchronization

/// Early start (SPEC §9, docs/research/feel.md §2): a turn goes to the brain as soon as the listener ends it, but
/// it may only act once it is confirmed. Until then only read-only tools run; acting tools and `ask_confirm` wait
/// on `confirmed()`.
///
/// A turn is confirmed once `settle` has passed since it was sent and the user is quiet. Speech that starts after
/// it holds it: if the speech comes to nothing, the turn stands (confirmed, once the settle is over too); if it
/// becomes a turn, that one supersedes it. A superseded turn, or one whose reply was cut, never acts.
/// Once confirmed it stays confirmed: the user talking later is an interruption, or steers the task (plan 17). While
/// they talk, its acting steps still wait, for up to `hold`, so none lands under their words; a stop then ends the
/// turn before the next step.
nonisolated final class TurnGate: Sendable {
  struct Timing: Sendable {
    var settle: Duration = .milliseconds(500)
    /// How often a waiting tool looks again, so it notices a new turn or speech at once.
    var poll: Duration = .milliseconds(25)
    /// The longest a confirmed turn's steps wait for the user to finish speaking, in case the end is never heard.
    var hold: Duration = .seconds(8)
  }

  private struct State {
    var turn = 0
    var open = false
    var sentAt = ContinuousClock.now
    var speaking = false
    var speechAt = ContinuousClock.now
    var confirmed = false
    /// The owner is typing to Sosia (plan 69): no step lands under their fingers, however long they take, and
    /// whichever turn it belongs to.
    var typing = false
    /// When the turn first did something the user can see, for its timing line.
    var seenAt: ContinuousClock.Instant?
  }

  private let timing: Timing
  private let state = Mutex(State())

  init(timing: Timing = Timing()) {
    self.timing = timing
  }

  /// A turn has been sent: tools from now on belong to it, and any still waiting for an older one give up.
  func begin() {
    state.withLock {
      $0.turn += 1
      $0.open = true
      $0.sentAt = .now
      $0.speaking = false
      $0.confirmed = false
      $0.seenAt = nil
    }
  }

  /// The turn's reply was cut (a new turn, Stop, sleep or an interruption): its waiting tools give up.
  func end() {
    state.withLock {
      $0.turn += 1
      $0.open = false
    }
  }

  /// The user started speaking again. Before the turn is confirmed this holds it: if the speech becomes a turn,
  /// that turn supersedes this one.
  func speechStarted() {
    state.withLock {
      // A turn whose settle passed with the user quiet was confirmed then, whether or not a tool asked.
      if $0.open, !$0.speaking, .now >= $0.sentAt + timing.settle { $0.confirmed = true }
      if !$0.speaking { $0.speechAt = .now }
      $0.speaking = true
    }
  }

  /// The user's speech came to nothing: the turn they ended before still stands.
  func speechCameToNothing() {
    state.withLock { $0.speaking = false }
  }

  /// The field for typing opened, or closed.
  func typing(_ on: Bool) {
    state.withLock { $0.typing = on }
  }

  /// Whether the current turn has been confirmed, without waiting.
  var isConfirmed: Bool {
    state.withLock { $0.open && ($0.confirmed || (!$0.speaking && .now >= $0.sentAt + timing.settle)) }
  }

  /// The owner is talking or typing to Sosia now.
  var hearsOwner: Bool { state.withLock { $0.speaking || $0.typing } }

  /// Waits until the current turn is confirmed (true), or superseded or cancelled (false). Returns at once if it
  /// already is either.
  func confirmed() async -> Bool {
    if Task.isCancelled { return false }
    let mine = state.withLock { $0.turn }
    while true {
      let wait = state.withLock { state -> Duration? in
        guard state.open, state.turn == mine else { return .zero }
        if state.typing { return timing.poll }
        if state.confirmed {
          let held = state.speaking && .now < state.speechAt + timing.hold
          return held ? timing.poll : nil
        }
        if state.speaking { return timing.poll }
        let left = state.sentAt + timing.settle - .now
        guard left > .zero else {
          state.confirmed = true
          return nil
        }
        return min(left, timing.poll)
      }
      guard let wait else { return true }
      if wait == .zero { return false }
      try? await Task.sleep(for: wait)
      if Task.isCancelled { return false }
    }
  }

  /// Waits while the field for typing is open.
  func typingEnds() async {
    while !Task.isCancelled, state.withLock({ $0.typing }) { try? await Task.sleep(for: timing.poll) }
  }

  /// The current turn did something the user can see: a step got past the gate, or a mark went up. Only the
  /// first counts.
  func seen(at time: ContinuousClock.Instant = .now) {
    state.withLock {
      if $0.open, $0.seenAt == nil { $0.seenAt = time }
    }
  }

  /// When the current turn first did something the user can see, if it has.
  var firstSeen: ContinuousClock.Instant? { state.withLock { $0.open ? $0.seenAt : nil } }
}
