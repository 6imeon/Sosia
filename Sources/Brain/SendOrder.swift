import Synchronization

/// Which of a brain's sends may run (plans 02, 09 and 48). Sends are numbered in `send` itself, before its task runs,
/// because tasks may reach the brain in any order. Only the newest runs; one that was stopped, or that the caller
/// stopped listening to, never starts.
final class SendOrder: Sendable {
  private struct State {
    var issued = 0
    /// Sends numbered up to here were stopped before they could begin.
    var stopped = 0
    var closed = false
    var abandoned: Set<Int> = []
  }

  private let state = Mutex(State())

  /// The brain has been shut down.
  var isClosed: Bool { state.withLock { $0.closed } }

  func next() -> Int {
    state.withLock { state in
      state.issued += 1
      return state.issued
    }
  }

  func abandon(_ number: Int) { state.withLock { _ = $0.abandoned.insert(number) } }

  /// None of the sends so far may start.
  func stopAll() { state.withLock { $0.stopped = $0.issued } }

  /// Nor any after them.
  func close() {
    state.withLock { state in
      state.closed = true
      state.stopped = state.issued
    }
  }

  func isWanted(_ number: Int) -> Bool {
    state.withLock { state in
      !state.closed && state.issued == number && number > state.stopped && !state.abandoned.contains(number)
    }
  }

  /// Tells the caller how the send ended, once. Nothing need be remembered of it after.
  func end(_ number: Int, _ continuation: AsyncStream<BrainEvent>.Continuation, _ end: TurnEnd) {
    continuation.yield(.done(end))
    continuation.finish()
    state.withLock { _ = $0.abandoned.remove(number) }
  }
}
