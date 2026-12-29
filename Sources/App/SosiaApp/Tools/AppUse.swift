import AppKit
import Foundation
import Hands
import Safety
import Synchronization

/// Notes which app the owner clicks, types or scrolls in: a page they have used is theirs (plan 109). Only which app and when,
/// never what.
nonisolated final class AppUse: Sendable {
  private let idle: OwnerIdle
  private let last = Mutex(ContinuousClock.now)

  init(_ idle: OwnerIdle) { self.idle = idle }

  /// Called on the input tap's thread, so the window server is asked elsewhere, and for a scroll or a run of keys only now and
  /// then.
  func input(_ input: InputWatcher.Input, isForSosia: Bool) {
    guard !isForSosia, input.kind != .move, !input.isShortcut, !input.isToSosia, !input.isSwitch else { return }
    let isDue = last.withLock { last in
      guard input.kind == .click || ContinuousClock.now - last > .milliseconds(300) else { return false }
      last = .now
      return true
    }
    guard isDue else { return }
    Task.detached { [idle] in
      // A click may be in another app than the one in front.
      let app =
        input.kind == .key
        ? NSWorkspace.shared.frontmostApplication?.processIdentifier : WindowOwner.at(input.location)?.pid
      if let app { idle.use(of: app) }
    }
  }
}
