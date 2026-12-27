import Synchronization

/// The calls of one reply of the model's, as they are known: a step can then tell whether another comes after it, and leave
/// the look at the screen to that one (plan 100). A brain that doesn't say keeps every look.
public final class ReplyAhead: Sendable {
  /// A call's place in its reply. Nil where the brain doesn't say.
  public struct Place: Sendable {
    let reply: ReplyAhead
    let id: String

    fileprivate init(_ reply: ReplyAhead, _ id: String) { (self.reply, self.id) = (reply, id) }

    /// Whether one of `tools` is called later in the reply. The model may still be writing it: it is waited for, but no
    /// longer than `limit`.
    public func isFollowed(by tools: Set<String>, limit: Duration = .milliseconds(400)) async -> Bool {
      let end = ContinuousClock.now + limit
      while true {
        let (later, isOver) = reply.calls.withLock { state in
          (state.calls.drop { $0.id != id }.dropFirst().contains { tools.contains($0.name) }, state.isOver)
        }
        if later { return true }
        if isOver || ContinuousClock.now >= end || Task.isCancelled { return false }
        try? await Task.sleep(for: .milliseconds(15))
      }
    }
  }

  @TaskLocal public static var place: Place?

  private let calls: Mutex<(calls: [(id: String, name: String)], isOver: Bool)>

  /// A reply still being written.
  init() { calls = Mutex((calls: [], isOver: false)) }
  /// A whole reply.
  public init(calls: [(id: String, name: String)]) { self.calls = Mutex((calls: calls, isOver: true)) }

  public func place(_ id: String) -> Place { Place(self, id) }

  func began(_ id: String, _ name: String) { calls.withLock { $0.calls.append((id, name)) } }
  func ended() { calls.withLock { $0.isOver = true } }
}
