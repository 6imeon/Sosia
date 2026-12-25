import AppKit
import Carbon.HIToolbox
import Foundation
import Safety

/// Global shortcuts through Carbon's `RegisterEventHotKey`, which needs no permission
/// (docs/research/app-shell.md §4.1). The hot key is consumed, so the front app never sees it.
final class HotKeyCenter {
  static let shared = HotKeyCenter()

  /// Each shortcut's id, in one place so two never share one.
  nonisolated enum ID {
    static let wake: UInt32 = 1
    static let stop: UInt32 = 2
    static let mute: UInt32 = 3
    static let type: UInt32 = 4
    static let hold: UInt32 = 5
  }

  enum Failure: Error, Equatable {
    case notAllowed(String)
    case status(OSStatus)
  }

  private struct Registration {
    let ref: EventHotKeyRef
    let combo: KeyCombo
    let action: () -> Void
    /// The keys were let go.
    let released: () -> Void
  }

  /// A shortcut taken off while Sosia presses the same keys itself (plan 41), with how many presses hold it off.
  private struct Aside {
    let combo: KeyCombo
    var action: () -> Void
    var released: () -> Void
    var presses: Int
  }

  private static let signature = OSType(0x534F_5349)  // "SOSI"
  /// Sosia's shortcuts, readable off the main actor, and Sosia's own presses seen reaching an app (plan 41).
  nonisolated static let watch = ShortcutWatch()
  private var registrations: [UInt32: Registration] = [:]
  private var asideNow: [UInt32: Aside] = [:]
  /// Sees Sosia's own key presses reach the front app while a shortcut is aside.
  private var pressMonitor: Any?
  private var handler: EventHandlerRef?

  private init() {}

  /// Registers `combo` under `id`. A combination already registered under `id` stays in place until the new
  /// one has registered, so a failed change keeps the old shortcut working.
  /// `released` runs when the keys are let go.
  func register(
    _ combo: KeyCombo, id: UInt32, released: @escaping () -> Void = {}, action: @escaping () -> Void
  ) throws(Failure) {
    guard combo.isAllowedAsHotKey else { throw .notAllowed(combo.display) }
    try installHandlerIfNeeded()
    // Aside for a press now: it comes back with this action once the press has arrived.
    if asideNow[id]?.combo == combo {
      asideNow[id]?.action = action
      asideNow[id]?.released = released
      return
    }
    if let old = registrations[id], old.combo == combo {
      registrations[id] = Registration(ref: old.ref, combo: combo, action: action, released: released)
      return
    }
    var ref: EventHotKeyRef?
    let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
    let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
    guard status == noErr, let ref else { throw .status(status) }
    unregister(id: id)
    registrations[id] = Registration(ref: ref, combo: combo, action: action, released: released)
    Self.watch.set(id, combo)
  }

  func unregister(id: UInt32) {
    asideNow[id] = nil
    Self.watch.set(id, nil)
    if let old = registrations.removeValue(forKey: id) { UnregisterEventHotKey(old.ref) }
    stopWatchingIfDone()
  }

  /// Whether a shortcut is registered and working now.
  func isRegistered(id: UInt32) -> Bool { registrations[id] != nil }

  /// Takes off every shortcut on `combo` while Sosia presses it itself, so the press reaches the front app rather
  /// than firing Sosia's own action (plan 41). Returns the ids it holds off; each needs a `restore`. One already
  /// aside for another press stays off until both are restored.
  func setAside(_ combo: KeyCombo) -> [UInt32] {
    var ids: [UInt32] = []
    for (id, registration) in registrations where registration.combo == combo {
      UnregisterEventHotKey(registration.ref)
      registrations[id] = nil
      asideNow[id] = Aside(
        combo: combo, action: registration.action, released: registration.released, presses: 1)
      ids.append(id)
    }
    for (id, aside) in asideNow where aside.combo == combo && !ids.contains(id) {
      asideNow[id]?.presses += 1
      ids.append(id)
    }
    if !ids.isEmpty { watchPresses() }
    return ids
  }

  /// Puts back what one `setAside` took off, once no other press holds it. One that won't register again is
  /// logged and left off.
  func restore(_ ids: [UInt32]) {
    for id in ids {
      guard var entry = asideNow[id] else { continue }
      entry.presses -= 1
      guard entry.presses <= 0 else {
        asideNow[id] = entry
        continue
      }
      asideNow[id] = nil
      do { try register(entry.combo, id: id, released: entry.released, action: entry.action) } catch {
        Self.watch.set(id, nil)
        Log.keys.error(
          "shortcut \(entry.combo.display, privacy: .public) could not come back: \(String(describing: error), privacy: .public)"
        )
      }
    }
    stopWatchingIfDone()
  }

  /// Sosia's own key presses carry its marker; a global monitor sees them once they reach an app, past the
  /// system's shortcut check. Only while a shortcut is aside, and it keeps only the key code.
  private func watchPresses() {
    guard pressMonitor == nil else { return }
    pressMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
      guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticMarker.value else { return }
      Self.watch.saw(event.keyCode)
    }
  }

  private func stopWatchingIfDone() {
    guard asideNow.isEmpty, let monitor = pressMonitor else { return }
    NSEvent.removeMonitor(monitor)
    pressMonitor = nil
  }

  fileprivate func fire(_ id: UInt32, released: Bool) {
    if released { registrations[id]?.released() } else { registrations[id]?.action() }
  }

  private func installHandlerIfNeeded() throws(Failure) {
    guard handler == nil else { return }
    let specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    let status = InstallEventHandler(
      GetApplicationEventTarget(), hotKeyCallback, specs.count, specs, nil, &handler)
    guard status == noErr else {
      handler = nil
      throw .status(status)
    }
  }
}

/// Carbon calls this on the main thread, through the application event target. It is `nonisolated` so it can be a
/// C function pointer; it hops onto the main actor with `assumeIsolated`, which traps if Carbon ever breaks that.
nonisolated private func hotKeyCallback(
  _: EventHandlerCallRef?, _ event: EventRef?, _: UnsafeMutableRawPointer?
) -> OSStatus {
  guard let event else { return OSStatus(eventNotHandledErr) }
  var hotKeyID = EventHotKeyID()
  let status = GetEventParameter(
    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
    MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
  guard status == noErr else { return status }
  let id = hotKeyID.id
  let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
  MainActor.assumeIsolated { HotKeyCenter.shared.fire(id, released: released) }
  return noErr
}
