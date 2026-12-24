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
  /// ⌃⌥M, the mute shortcut's default (plan 44).
  static let controlOptionM = KeyCombo(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey))

  /// ⌃⌥W (write) and ⌃⌥H (hold), for typing to Sosia and for hold-to-talk (plan 69).
  static let controlOptionW = KeyCombo(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(controlKey | optionKey))
  static let controlOptionH = KeyCombo(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(controlKey | optionKey))

  /// A key press seen by the input watch (plan 44). Only the four modifiers a hot key uses count; Caps Lock, Fn and
  /// the keypad flag are left out.
  init(keyCode: Int64, flags: CGEventFlags) {
    var modifiers = 0
    if flags.contains(.maskCommand) { modifiers |= cmdKey }
    if flags.contains(.maskShift) { modifiers |= shiftKey }
    if flags.contains(.maskAlternate) { modifiers |= optionKey }
    if flags.contains(.maskControl) { modifiers |= controlKey }
    self.init(keyCode: UInt32(truncatingIfNeeded: keyCode), modifiers: UInt32(modifiers))
  }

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
  var display: String { caps.joined() }

  /// Each key on its own, for pictures of keys: "⌃", "Space".
  var caps: [String] {
    var caps: [String] = []
    if modifiers & UInt32(controlKey) != 0 { caps.append("⌃") }
    if modifiers & UInt32(optionKey) != 0 { caps.append("⌥") }
    if modifiers & UInt32(shiftKey) != 0 { caps.append("⇧") }
    if modifiers & UInt32(cmdKey) != 0 { caps.append("⌘") }
    return caps + [Self.keyName(keyCode)]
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
    default: letters[Int(code)].map(String.init) ?? "Key \(code)"
    }
  }

  /// The letter keys by their key code (US layout, as `kVK_ANSI_*` names them).
  private static let letters: [Int: Character] = [
    kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
    kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
    kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
    kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
    kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
  ]
}
