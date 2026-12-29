import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Safety

/// Two presses within `window` seconds. Pure, so it can be tested.
struct DoubleTapDetector: Sendable {
  let window: Double
  private var last: Double?

  init(window: Double = 1.0) {
    self.window = window
  }

  /// Records a press at `time` (seconds). Returns true when it completes a double tap.
  mutating func press(at time: Double) -> Bool {
    if let last, time - last <= window, time >= last {
      self.last = nil
      return true
    }
    last = time
    return false
  }

  mutating func reset() { last = nil }
}

/// Esc twice within a second stops everything of Sosia's (SPEC §10). Armed only while awake. With Accessibility it watches
/// keys through `NSEvent` monitors and leaves Esc to the front app; without it, it falls back to a Carbon hot key
/// on Esc, which takes Esc from the front app while awake (docs/research/app-shell.md §4.2).
final class StopKeys {
  private static let hotKeyID = HotKeyCenter.ID.stop
  private var detector = DoubleTapDetector()
  private var monitors: [Any] = []
  private var usingHotKey = false
  private let onStop: () -> Void
  /// One Esc that no window can hear, as the hot key took it.
  private let onTaken: () -> Void

  init(onStop: @escaping () -> Void, onTaken: @escaping () -> Void = {}) {
    (self.onStop, self.onTaken) = (onStop, onTaken)
  }

  /// Arms the monitors when Accessibility is granted and the global monitor installs; otherwise the Carbon Esc
  /// hot key. Known gap: while Secure Input is on (a password field), global monitors get no keys, so Esc-Esc
  /// needs the hot key path or the island's Stop button (plan 08 revisits this).
  func arm() {
    disarm()
    if AXIsProcessTrusted(), armMonitors() {
      Log.keys.info("stop keys armed (monitor)")
      return
    }
    do {
      try HotKeyCenter.shared.register(.escape, id: Self.hotKeyID) { [weak self] in
        self?.escape(at: ProcessInfo.processInfo.systemUptime)
      }
      usingHotKey = true
      Log.keys.info("stop keys armed (hot key fallback)")
    } catch {
      Log.keys.error("stop keys: could not register Esc: \(String(describing: error), privacy: .public)")
    }
  }

  /// Both monitors, or neither. The local one alone is useless: Sosia never has key focus.
  private func armMonitors() -> Bool {
    let handle: (NSEvent) -> Void = { [weak self] event in
      // A held Esc repeats, and Sosia's own Esc presses carry its marker; only the user's own presses count.
      guard event.keyCode == UInt16(kVK_Escape), !event.isARepeat, !Self.isOurs(event) else { return }
      self?.escape(at: event.timestamp)
    }
    guard let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handle) else {
      Log.keys.error("stop keys: the global key monitor did not install")
      return false
    }
    monitors.append(global)
    let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      handle(event)
      return event
    }
    if let local { monitors.append(local) }
    return true
  }

  private static func isOurs(_ event: NSEvent) -> Bool {
    event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticMarker.value
  }

  func disarm() {
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    if usingHotKey {
      HotKeyCenter.shared.unregister(id: Self.hotKeyID)
      usingHotKey = false
    }
    detector.reset()
  }

  private func escape(at time: Double) {
    if detector.press(at: time) { onStop() } else if usingHotKey { onTaken() }
  }
}
