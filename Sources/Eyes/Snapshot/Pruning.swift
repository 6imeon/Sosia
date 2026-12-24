import AXKit
import Foundation

/// What the walk keeps, and how each element is shortened (docs/research/eyes-hands-safety.md §1.2, §1.3).
public enum Pruning {
  /// Containers with nothing of their own: not shown, their children are walked at the same level.
  static let flattenable: Set<String> = ["AXGroup", "AXSplitGroup", "AXScrollArea", "AXLayoutArea", "AXUnknown"]
  static let decorative: Set<String> = ["AXSplitter", "AXGrowArea", "AXScrollBar", "AXValueIndicator"]
  static let windowButtons: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"]
  /// Controls whose label may live in a separate static text (`AXTitleUIElement`).
  static let titledControls: Set<String> = ["AXTextField", "AXTextArea", "AXPopUpButton", "AXComboBox", "AXSlider"]
  /// Containers that can hold thousands of rows: only the visible ones are read.
  public static let bigContainers: Set<String> = ["AXTable", "AXOutline", "AXList", "AXBrowser", "AXGrid"]
  /// Roles the model can act on, for the coverage count and the thin-tree rule.
  public static let actionable: Set<String> = [
    "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXTextArea",
    "AXComboBox", "AXSlider", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXRow", "AXCell", "AXTab",
    "AXDisclosureTriangle", "AXSearchField", "AXIncrementor", "AXSegmentedControl",
  ]

  static func isDecorative(_ raw: RawNode, keepWindowButtons: Bool) -> Bool {
    if decorative.contains(raw.axRole) { return true }
    if raw.axRole == "AXImage", label(raw, limit: 60, staticLimit: 120) == nil { return true }
    if !keepWindowButtons, let subrole = raw.axSubrole, windowButtons.contains(subrole) { return true }
    return false
  }

  static func flattens(_ raw: RawNode, label: String?, value: String?) -> Bool {
    flattenable.contains(raw.axRole) && label == nil && value == nil
  }

  static func wantsTitleElement(_ raw: RawNode) -> Bool { titledControls.contains(raw.axRole) }

  /// First non-empty of title, description, placeholder and help. Static text's label is its text.
  static func label(_ raw: RawNode, limit: Int, staticLimit: Int) -> String? {
    if raw.axRole == "AXStaticText" {
      return [raw.value, raw.title, raw.description].lazy.compactMap { clean($0, limit: staticLimit) }.first
    }
    return [raw.title, raw.description, raw.placeholder, raw.help].lazy.compactMap { clean($0, limit: limit) }.first
  }

  /// Strings and numbers; on or off for checkboxes and radio buttons; never a secure field's value.
  static func value(_ raw: RawNode, limit: Int) -> String? {
    if raw.axRole == "AXStaticText" || isSecure(raw) { return nil }
    guard let value = raw.value else { return nil }
    if ["AXCheckBox", "AXRadioButton", "AXSwitch"].contains(raw.axRole) || raw.axSubrole == "AXSwitch" {
      return value == "0" ? "off" : value == "1" ? "on" : "mixed"
    }
    if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(raw.axRole) {
      // Every line separator, not only "\n": a value can't start a line of its own in the render (plan 33).
      return truncate(String(value.map { $0.isNewline ? " " : $0 }), limit: limit)
    }
    return clean(value, limit: limit)
  }

  static func flags(_ raw: RawNode) -> UIFlags {
    var flags: UIFlags = []
    if raw.focused == true { flags.insert(.focused) }
    if raw.selected == true { flags.insert(.selected) }
    if raw.enabled == false { flags.insert(.disabled) }
    if raw.expanded == true { flags.insert(.expanded) }
    if isSecure(raw) { flags.insert(.secure) }
    return flags
  }

  static func isSecure(_ raw: RawNode) -> Bool {
    AXRead.isSecure(role: raw.axRole, subrole: raw.axSubrole)
  }

  /// One line, trimmed, cut to `limit` characters with a count of the rest. Empty becomes nil.
  static func clean(_ text: String?, limit: Int) -> String? {
    guard let text else { return nil }
    let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    return flat.isEmpty ? nil : truncate(flat, limit: limit)
  }

  /// Field values keep an empty string: an empty field is worth knowing about.
  static func truncate(_ text: String, limit: Int) -> String {
    guard text.count > limit else { return text }
    return String(text.prefix(limit)) + "…(+\(text.count - limit))"
  }

  static func isShortened(_ text: String?) -> Bool { text?.contains("…(+") == true }
}
