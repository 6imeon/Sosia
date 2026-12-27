import Brain
import Synchronization

/// The brain, made when first needed: if its program is missing or signed out at launch, the next turn tries again
/// instead of the app needing a restart. Until it exists, a turn says why it can't.
nonisolated final class LaunchingBrain: Brain {
  typealias Make = @Sendable () async throws -> any Brain

  private struct State {
    /// The attempt under way or done.
    var attempt: Task<any Brain, any Error>?
    /// The brain, once made.
    var ready: (any Brain)?
    /// Bumped by every interrupt and fresh start: a turn sent before one is dropped, even if its brain was still
    /// being made then (SPEC §11: Stop reaches every turn).
    var stops = 0
  }

  private let make: Make
  private let state = Mutex(State())

  init(make: @escaping Make) { self.make = make }

  private func brain() async throws -> any Brain {
    let attempt = state.withLock { state in
      if let attempt = state.attempt { return attempt }
      let attempt = Task { try await make() }
      state.attempt = attempt
      return attempt
    }
    do {
      let brain = try await attempt.value
      state.withLock { if $0.attempt == attempt { $0.ready = brain } }
      return brain
    } catch {
      // Try again next time: the user may install it or sign in meanwhile.
      state.withLock { if $0.attempt == attempt { $0.attempt = nil } }
      throw error
    }
  }

  /// Whoever made the brain in use; nobody in particular before there is one.
  var maker: String { state.withLock { $0.ready }?.maker ?? "The model" }

  func prepare() async throws { try await brain().prepare() }

  func send(_ input: TurnInput) -> AsyncStream<BrainEvent> {
    let (ready, stops) = state.withLock { ($0.ready, $0.stops) }
    if let ready { return ready.send(input) }
    let (stream, continuation) = AsyncStream.makeStream(of: BrainEvent.self)
    let task = Task {
      do {
        let brain = try await brain()
        // Sent under the lock, so an interrupt either sees this turn running or stops it from being sent.
        let events = state.withLock { $0.stops == stops ? brain.send(input) : nil }
        guard let events else {
          continuation.yield(.done(.interrupted))
          continuation.finish()
          return
        }
        for await event in events { continuation.yield(event) }
      } catch {
        continuation.yield(.done(.failed((error as? BrainFailure)?.words ?? TalkWords.notStarting)))
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  /// Only a brain already made can have a turn to steer.
  func steer(_ input: TurnInput) async -> Bool {
    guard let ready = state.withLock({ $0.ready }) else { return false }
    return await ready.steer(input)
  }

  func interrupt() async {
    let ready = state.withLock { state in
      state.stops += 1
      return state.ready
    }
    await ready?.interrupt()
  }

  /// Ends the conversation: the brain is shut down and a new one made, so the next wake starts fresh but warm
  /// (SPEC §7.2, §9 point 7).
  func startOver() async {
    let (attempt, ready) = state.withLock { state in
      state.stops += 1
      defer { (state.attempt, state.ready) = (nil, nil) }
      return (state.attempt, state.ready)
    }
    var old = ready
    if old == nil, let attempt { old = try? await attempt.value }
    await old?.shutdown()
    try? await prepare()
  }

  /// Another brain, ready to talk, while this one stays in use (plan 100). Nil if it couldn't be made.
  func spare() async -> (any Brain)? {
    guard let brain = try? await make() else { return nil }
    do { try await brain.prepare() } catch {
      await brain.shutdown()
      return nil
    }
    return brain
  }

  /// `spare` takes over. The one before has no turn under way, and ends by itself.
  func use(_ spare: any Brain) {
    let old = state.withLock { state in
      defer { (state.attempt, state.ready) = (Task { spare }, spare) }
      return state.ready
    }
    Task { await old?.shutdown() }
  }

  func shutdown() async {
    let ready = state.withLock { state in
      state.stops += 1
      return state.ready
    }
    await ready?.shutdown()
  }
}
