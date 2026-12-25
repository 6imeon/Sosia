/// Awake or asleep: the one place later plans hang wake and sleep on.
enum SessionState: Sendable, Equatable {
  case asleep
  case awake
}

final class Session {
  private(set) var state: SessionState = .asleep
  /// Called after every change, with the new state.
  var onChange: ((SessionState) -> Void)?

  init() {}

  func wake() { set(.awake) }
  func sleep() { set(.asleep) }
  func toggle() { set(state == .awake ? .asleep : .awake) }

  private func set(_ new: SessionState) {
    guard new != state else { return }
    state = new
    onChange?(new)
  }
}
