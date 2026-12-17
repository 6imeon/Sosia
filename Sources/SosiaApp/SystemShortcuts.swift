import Carbon.HIToolbox
import Foundation

/// macOS's own keyboard shortcuts that can take ours first.
enum SystemShortcuts {
  /// Symbolic hot key 60 is "Select the previous input source", ⌃Space by default.
  static let previousInputSource = "60"

  /// Whether the system's "previous input source" shortcut is on and bound to `combo`. Nil when the system has
  /// no record of it, which happens on accounts that never changed the setting; it is then on by default, but
  /// only takes the key when more than one input source is enabled.
  static func inputSourceShortcutClashes(with combo: KeyCombo) -> Bool? {
    let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
    return clash(entry: hotKeys?[previousInputSource] as? [String: Any], combo: combo)
  }

  /// The pure part, for tests. An entry looks like
  /// `{enabled = 1; value = {parameters = (32, 49, 262144); type = standard;};}`: character, key code, and
  /// Cocoa modifier flags.
  static func clash(entry: [String: Any]?, combo: KeyCombo) -> Bool? {
    guard let entry else { return nil }
    guard (entry["enabled"] as? Bool) == true else { return false }
    guard let value = entry["value"] as? [String: Any], let parameters = value["parameters"] as? [Int],
      parameters.count == 3
    else { return true }  // Enabled, but unreadable: assume the default binding.
    return UInt32(parameters[1]) == combo.keyCode && UInt32(parameters[2]) == combo.cocoaModifiers
  }
}
