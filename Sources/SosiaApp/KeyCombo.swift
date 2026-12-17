import Carbon.HIToolbox

/// A key with Carbon modifier flags, as `RegisterEventHotKey` takes them.
struct KeyCombo: Codable, Equatable, Hashable, Sendable {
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
