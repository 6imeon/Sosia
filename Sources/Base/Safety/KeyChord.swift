// Key combinations as the tools name them ("cmd+shift+d", "return", "down"), parsed once and shared by the risk
// rules and by Hands (docs/research/eyes-hands-safety.md §4.3). Virtual key codes come from Carbon's Events.h.

import Foundation

public enum KeyModifier: String, Sendable, Hashable, CaseIterable, Comparable {
  case cmd, shift, alt, ctrl, fn

  public static func < (a: KeyModifier, b: KeyModifier) -> Bool {
    allCases.firstIndex(of: a) ?? 0 < allCases.firstIndex(of: b) ?? 0
  }
}

public struct KeyChord: Sendable, Hashable, CustomStringConvertible {
  public var modifiers: Set<KeyModifier>
  /// A named key ("return", "f5") or one character ("d", "1", ",").
  public var key: String

  public init(_ key: String, _ modifiers: Set<KeyModifier> = []) {
    self.key = key
    self.modifiers = modifiers
  }

  public enum ParseError: Error, Equatable, Sendable {
    case empty
    case unknownModifier(String)
    case unknownKey(String)
    case noKey
  }

  private static let modifierNames: [String: KeyModifier] = [
    "cmd": .cmd, "command": .cmd, "⌘": .cmd,
    "shift": .shift, "⇧": .shift,
    "alt": .alt, "option": .alt, "opt": .alt, "⌥": .alt,
    "ctrl": .ctrl, "control": .ctrl, "⌃": .ctrl,
    "fn": .fn,
  ]

  private static let aliases: [String: String] = [
    "enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
    "pgup": "pageup", "pgdown": "pagedown", "pgdn": "pagedown", "arrowup": "up", "arrowdown": "down",
    "arrowleft": "left",
    "arrowright": "right", "plus": "=", "minus": "-",
  ]

  /// Parses `cmd+shift+d`, `Return`, `ctrl+alt+right`. Case is ignored. Every part but the last is a modifier.
  public static func parse(_ text: String) throws(ParseError) -> KeyChord {
    let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !trimmed.isEmpty else { throw .empty }
    // "cmd++" means cmd and plus.
    var parts = trimmed.split(separator: "+", omittingEmptySubsequences: true).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    if trimmed.hasSuffix("++") { parts.append("=") }
    guard let last = parts.popLast() else { throw .noKey }
    var modifiers = Set<KeyModifier>()
    for part in parts {
      guard let modifier = modifierNames[part] else {
        throw .unknownModifier(part)
      }
      modifiers.insert(modifier)
    }
    // Page Down is also page_down, page-down, page down and pgdn (plan 100).
    let plain = last.count > 1 ? last.filter { !"_- ".contains($0) } : last
    let name = aliases[last] ?? aliases[plain] ?? (KeyCodes.code(for: last) == nil ? plain : last)
    guard KeyCodes.code(for: name) != nil else { throw .unknownKey(last) }
    return KeyChord(name, modifiers)
  }

  public var description: String {
    (modifiers.sorted().map(\.rawValue) + [key]).joined(separator: "+")
  }

  /// Return or keypad Enter.
  public var isReturn: Bool { key == "return" || key == "keypadenter" }

  /// The key would type a character: one character with no modifier but Shift (plan 30).
  public var typesCharacter: Bool { key.count == 1 && modifiers.isSubset(of: [.shift]) }

  /// A key that answers a prompt, as many apps' AIs and terminals take one: `y`, `n` or a digit, with no modifier.
  public var answersPrompt: Bool {
    modifiers.isEmpty && (key == "y" || key == "n" || (key.count == 1 && key.first?.isNumber == true))
  }
}

/// Virtual key codes (Carbon `kVK_*`). ANSI letter codes are physical positions; on a British or US layout the
/// letters match.
public enum KeyCodes {
  public static func code(for key: String) -> UInt16? { named[key] ?? characters[key] }

  public static let returnKey: UInt16 = 36
  public static let tab: UInt16 = 48
  public static let keypadEnter: UInt16 = 76

  static let named: [String: UInt16] = [
    "return": returnKey, "tab": tab, "space": 49, "delete": 51, "escape": 53, "forwarddelete": 117,
    "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    "keypadenter": keypadEnter,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109,
    "f11": 103, "f12": 111,
  ]

  static let characters: [String: UInt16] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
    "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
    "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
  ]
}
