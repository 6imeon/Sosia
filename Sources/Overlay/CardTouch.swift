import Synchronization

/// Whether the owner's pointer is on a note or a widget that takes clicks (plan 63), for the input tap's own thread. The
/// pointer comes to a card before it can press it, so this is known in time.
public nonisolated final class CardTouch: Sendable {
  private let state = Mutex(false)

  public init() {}

  public var isOn: Bool { state.withLock { $0 } }
  func set(_ on: Bool) { state.withLock { $0 = on } }
}
