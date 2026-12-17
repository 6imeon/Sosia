import Carbon.HIToolbox
import Foundation

/// Global shortcuts through Carbon's `RegisterEventHotKey`, which needs no permission
/// (docs/research/app-shell.md §4.1). The hot key is consumed, so the front app never sees it.
final class HotKeyCenter {
  static let shared = HotKeyCenter()

  enum Failure: Error, Equatable {
    case notAllowed(String)
    case status(OSStatus)
  }

  private struct Registration {
    let ref: EventHotKeyRef
    let combo: KeyCombo
    let action: () -> Void
  }

  private static let signature = OSType(0x534F_5349)  // "SOSI"
  private var registrations: [UInt32: Registration] = [:]
  private var handler: EventHandlerRef?

  private init() {}

  /// Registers `combo` under `id`. A combination already registered under `id` stays in place until the new
  /// one has registered, so a failed change keeps the old shortcut working.
  func register(_ combo: KeyCombo, id: UInt32, action: @escaping () -> Void) throws(Failure) {
    guard combo.isAllowedAsHotKey else { throw .notAllowed(combo.display) }
    try installHandlerIfNeeded()
    if let old = registrations[id], old.combo == combo {
      registrations[id] = Registration(ref: old.ref, combo: combo, action: action)
      return
    }
    var ref: EventHotKeyRef?
    let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
    let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
    guard status == noErr, let ref else { throw .status(status) }
    unregister(id: id)
    registrations[id] = Registration(ref: ref, combo: combo, action: action)
  }

  func unregister(id: UInt32) {
    if let old = registrations.removeValue(forKey: id) { UnregisterEventHotKey(old.ref) }
  }

  fileprivate func fire(_ id: UInt32) {
    registrations[id]?.action()
  }

  private func installHandlerIfNeeded() throws(Failure) {
    guard handler == nil else { return }
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let status = InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, nil, &handler)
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
  MainActor.assumeIsolated { HotKeyCenter.shared.fire(id) }
  return noErr
}
