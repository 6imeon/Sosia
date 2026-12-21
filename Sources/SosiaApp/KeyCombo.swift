import Carbon.HIToolbox
import Hands
import Safety

/// A key with Carbon modifier flags, as `RegisterEventHotKey` takes them.
nonisolated struct KeyCombo: Codable, Equatable, Hashable, Sendable {
  var keyCode: UInt32
  var modifiers: UInt32

  init(keyCode: UInt32, modifiers: UInt32) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  /// ⌃Space, the default wake shortcut (SPEC §10).
  static let controlSpace = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey))
  /// Esc with no modifiers, the stop key's fallback while awake.
  static let escape = KeyCombo(keyCode: UInt32(kVK_Escape), modifiers: 0)

  /// The combination a key Sosia presses makes, to match against its own shortcuts (plan 41). Fn has no Carbon
  /// flag and is left out.
  init?(_ chord: KeyChord) {
    guard let code = KeyCodes.code(for: chord.key) else { return nil }
    var flags = 0
    if chord.modifiers.contains(.cmd) { flags |= cmdKey }
    if chord.modifiers.contains(.shift) { flags |= shiftKey }
    if chord.modifiers.contains(.alt) { flags |= optionKey }
    if chord.modifiers.contains(.ctrl) { flags |= controlKey }
    self.init(keyCode: UInt32(code), modifiers: UInt32(flags))
  }

  /// Sosia's own shortcuts, set aside while Sosia presses the same keys (plan 41). A key that isn't one is told
  /// apart off the main actor, so it goes without a wait.
  static let ownShortcuts = OwnShortcuts(
    setAside: { chord in
      let watch = HotKeyCenter.watch
      guard let combo = KeyCombo(chord), watch.isOwn(combo) else { return nil }
      let code = UInt16(combo.keyCode)
      watch.expect(code)
      let ids = await MainActor.run { HotKeyCenter.shared.setAside(combo) }
      guard !ids.isEmpty else {
        watch.saw(code)
        return nil
      }
      return OwnShortcuts.Token(ids: ids, keyCode: code)
    },
    restore: { token, pressed in
      if pressed { await HotKeyCenter.watch.arrival(of: token.keyCode) }
      await MainActor.run { HotKeyCenter.shared.restore(token.ids) }
    })

  /// For menus and logs, e.g. "⌃Space".
  var display: String {
    var text = ""
    if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
    if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
    if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
    if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
    return text + Self.keyName(keyCode)
  }

  /// The same modifiers as Cocoa's `NSEvent.ModifierFlags` raw values, as the system's shortcut plist stores them.
  var cocoaModifiers: UInt32 {
    var flags: UInt32 = 0
    if modifiers & UInt32(shiftKey) != 0 { flags |= 1 << 17 }
    if modifiers & UInt32(controlKey) != 0 { flags |= 1 << 18 }
    if modifiers & UInt32(optionKey) != 0 { flags |= 1 << 19 }
    if modifiers & UInt32(cmdKey) != 0 { flags |= 1 << 20 }
    return flags
  }

  /// macOS 15 and later refuse hot keys whose only modifiers are Option, or Option and Shift.
  var isAllowedAsHotKey: Bool {
    let onlyOption = modifiers == UInt32(optionKey) || modifiers == UInt32(optionKey | shiftKey)
    return !onlyOption
  }

  static func keyName(_ code: UInt32) -> String {
    switch Int(code) {
    case kVK_Space: "Space"
    case kVK_Escape: "Esc"
    case kVK_Return: "Return"
    case kVK_Tab: "Tab"
    default: "Key \(code)"
    }
  }
}
