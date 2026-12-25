import Foundation
import Synchronization

/// Sosia's shortcuts by id, readable from any thread, and the key codes of Sosia's own presses seen reaching an
/// app while a shortcut is aside (plan 41). Holds key codes only, never what the user types.
nonisolated final class ShortcutWatch: Sendable {
  private struct State {
    var combos: [UInt32: KeyCombo] = [:]
    var waiting: Set<UInt16> = []
  }

  private let state = Mutex(State())

  /// The longest a shortcut stays off waiting for its press to arrive. The press normally arrives within a few
  /// milliseconds; a busy window server or a slow event tap can hold it longer.
  static let arrivalCap: Duration = .seconds(1)
  static let poll: Duration = .milliseconds(5)

  func set(_ id: UInt32, _ combo: KeyCombo?) {
    state.withLock { $0.combos[id] = combo }
  }

  func isOwn(_ combo: KeyCombo) -> Bool {
    state.withLock { $0.combos.values.contains(combo) }
  }

  /// The shortcuts for typing and holding to talk (plan 69): the owner turns to Sosia, not to the app.
  func isToSosia(_ combo: KeyCombo) -> Bool {
    state.withLock { $0.combos[HotKeyCenter.ID.type] == combo || $0.combos[HotKeyCenter.ID.hold] == combo }
  }

  /// A press of this key is about to go.
  func expect(_ keyCode: UInt16) {
    _ = state.withLock { $0.waiting.insert(keyCode) }
  }

  /// One of Sosia's presses reached an app.
  func saw(_ keyCode: UInt16) {
    _ = state.withLock { $0.waiting.remove(keyCode) }
  }

  func isWaiting(for keyCode: UInt16) -> Bool {
    state.withLock { $0.waiting.contains(keyCode) }
  }

  /// Returns once the press has reached an app, or after `arrivalCap`. A cancelled turn doesn't cut it short: the
  /// press is already on its way, and the shortcut must stay off until it has gone past.
  func arrival(of keyCode: UInt16, cap: Duration = arrivalCap) async {
    await Task.detached { [self] in
      let end = ContinuousClock.now + cap
      while isWaiting(for: keyCode), ContinuousClock.now < end {
        try? await Task.sleep(for: Self.poll)
      }
      saw(keyCode)
    }.value
  }
}
