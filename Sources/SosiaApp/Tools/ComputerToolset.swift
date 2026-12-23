import Brain
import Foundation

/// A computer toolset's actions, as Sosia's own tool calls. The shape is that of Claude's toolset
/// (docs/research/claude-api-brain.md §4.2, §4.3); a brain whose provider has another turns it into this one (plan 47).
/// Each member becomes one of Sosia's tools, so it goes through the same gate, risk rules, confirm row, Stop and
/// action log. Coordinates are already Sosia's model space: no maths.
///
/// The toolset has no `because` field, so every action counts as asked for by the user. The prompt tells the model
/// to call `ask_confirm` first when the idea came from the screen (research §4.2; an owner check).
nonisolated enum ComputerToolset {
  enum Translation: Equatable, Sendable {
    /// Run this Sosia call instead.
    case call(ToolCall)
    /// The `wait` member: a pause, then "OK".
    case wait(Duration)
    /// Not run: the words say why.
    case refuse(String)
  }

  /// The toolset's name on its calls.
  static let name = ToolCall.computerToolset

  static func translate(_ call: ToolCall) -> Translation {
    let input = call.arguments
    func sosia(_ name: String, _ arguments: [String: JSONValue]) -> Translation {
      .call(ToolCall(id: call.id, name: name, arguments: .object(arguments)))
    }
    do {
      switch call.name {
      case "screenshot":
        return sosia("screenshot", [:])
      case "zoom":
        guard let region = numbers(input["region"], count: 4), region[2] > region[0], region[3] > region[1] else {
          return .refuse("bad_args: zoom needs region [x0, y0, x1, y1] with x1 > x0 and y1 > y0")
        }
        let box = [region[0], region[1], region[2] - region[0], region[3] - region[1]]
        return sosia("screenshot", ["region": .array(box.map(JSONValue.number))])
      case "left_click", "right_click", "middle_click", "double_click", "triple_click":
        guard let at = try coordinate(input["coordinate"]) else { return .refuse(Self.noCoordinate) }
        let button = ["right_click": "right", "middle_click": "middle"][call.name] ?? "left"
        let count: Double = ["double_click": 2.0, "triple_click": 3.0][call.name] ?? 1
        return sosia(
          "click",
          try holding(
            input["text"],
            [
              "x": .number(at[0]), "y": .number(at[1]), "because": "user", "button": .string(button),
              "count": .number(count),
            ]))
      case "left_click_drag":
        guard let from = try coordinate(input["start_coordinate"]), let to = try coordinate(input["coordinate"]) else {
          return .refuse("bad_args: left_click_drag needs start_coordinate and coordinate")
        }
        return sosia(
          "click",
          try holding(
            input["text"],
            [
              "x": .number(from[0]), "y": .number(from[1]), "drag_to": [.number(to[0]), .number(to[1])],
              "because": "user",
            ]))
      case "scroll":
        guard let at = try coordinate(input["coordinate"]) else { return .refuse(Self.noCoordinate) }
        guard let direction = input["scroll_direction"]?.string, ["up", "down", "left", "right"].contains(direction)
        else { return .refuse("bad_args: scroll_direction must be up, down, left or right") }
        guard try modifiers(input["text"]).isEmpty else {
          return .refuse("bad_args: Sosia can't scroll with keys held")
        }
        let amount = clamped(input["scroll_amount"]?.number, default: 3)
        return sosia(
          "scroll",
          [
            "x": .number(at[0]), "y": .number(at[1]), "direction": .string(direction),
            "amount": .number(Double(amount)),
          ])
      case "type":
        guard let text = input["text"]?.string, !text.isEmpty else { return .refuse("bad_args: type needs text") }
        return sosia("type", ["text": .string(text), "because": "user"])
      case "key":
        guard let text = input["text"]?.string, !text.isEmpty else { return .refuse("bad_args: key needs text") }
        let keys = try keyName(text)
        let times = clamped(input["repeat"]?.number, default: 1)
        return sosia("key", ["keys": .string(keys), "repeat": .number(Double(times)), "because": "user"])
      case "wait":
        let seconds = min(max(input["duration"]?.number ?? 1, 0), 10)
        return .wait(.milliseconds(Int((seconds * 1000).rounded())))
      default:
        // `mouse_move`, `left_mouse_down`, `left_mouse_up`, `cursor_position` and `hold_key` are switched off: they
        // would move or hold the user's own pointer and keys.
        return .refuse("unknown_tool: Sosia doesn't offer \(call.name)")
      }
    } catch {
      return .refuse(error.words)
    }
  }

  /// The overlay's step label.
  static func summary(_ call: ToolCall, inner: (ToolCall) -> String) -> String {
    switch translate(call) {
    case .call(let sosia): inner(sosia)
    case .wait: "Waiting"
    case .refuse: call.name
    }
  }

  static let noCoordinate = "bad_args: give a coordinate; Sosia has no pointer to act where it is"

  // MARK: - Keys

  /// The toolset's key names (xdotool's) as `KeyChord` takes them. "ctrl+Return" becomes "ctrl+return".
  static func keyName(_ text: String) throws(Bad) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.contains(" ") else { throw Bad("bad_args: one key or chord per call, such as ctrl+s") }
    let parts = trimmed.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
    guard !parts.contains(where: \.isEmpty) else { throw Bad("bad_args: \(text) isn't a key chord") }
    return parts.map(Self.key).joined(separator: "+")
  }

  private static func key(_ name: String) -> String {
    // Case matters for one name: xdotool's `Delete` is the forward delete, and `BackSpace` is the Mac's delete.
    if name == "Delete" { return "forwarddelete" }
    let lower = name.lowercased()
    if let mapped = keyNames[lower] { return mapped }
    return lower.replacingOccurrences(of: "_", with: "")
  }

  private static let keyNames: [String: String] = [
    "super": "cmd", "meta": "cmd", "win": "cmd", "cmd": "cmd", "command": "cmd",
    "ctrl": "ctrl", "control": "ctrl", "alt": "alt", "option": "alt", "shift": "shift", "fn": "fn",
    "return": "return", "kp_enter": "keypadenter", "backspace": "delete", "delete": "forwarddelete",
    "escape": "escape", "prior": "pageup", "next": "pagedown",
    "period": ".", "comma": ",", "slash": "/", "backslash": "\\", "semicolon": ";", "apostrophe": "'",
    "bracketleft": "[", "bracketright": "]", "grave": "`", "equal": "=", "minus": "-",
  ]

  /// A click's arguments with the keys held during it, if the toolset's `text` names any.
  private static func holding(_ text: JSONValue?, _ arguments: [String: JSONValue]) throws(Bad) -> [String: JSONValue] {
    let held = try modifiers(text)
    guard !held.isEmpty else { return arguments }
    var arguments = arguments
    arguments["modifiers"] = .array(held.map(JSONValue.string))
    return arguments
  }

  /// Held keys for a click, from the toolset's `text` ("shift", "ctrl+shift").
  private static func modifiers(_ value: JSONValue?) throws(Bad) -> [String] {
    guard let text = value?.string, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
    let names = try keyName(text).split(separator: "+").map(String.init)
    let known: Set<String> = ["cmd", "shift", "alt", "ctrl", "fn"]
    guard names.allSatisfy(known.contains) else {
      throw Bad("bad_args: text for a click names held keys, such as shift")
    }
    return names
  }

  // MARK: - Numbers

  /// A count from 1 to 20. Clamped before it becomes an `Int`, which traps on a number too large for it.
  private static func clamped(_ value: Double?, default fallback: Int) -> Int {
    guard let value, value.isFinite else { return fallback }
    return Int(min(max(value, 1), 20))
  }

  private static func coordinate(_ value: JSONValue?) throws(Bad) -> [Double]? {
    guard let value, value != .null else { return nil }
    guard let point = numbers(value, count: 2) else { throw Bad("bad_args: a coordinate is [x, y]") }
    return point
  }

  private static func numbers(_ value: JSONValue?, count: Int) -> [Double]? {
    guard let items = value?.array, items.count == count else { return nil }
    let numbers = items.compactMap(\.number)
    guard numbers.count == count, numbers.allSatisfy(\.isFinite) else { return nil }
    return numbers
  }

  struct Bad: Error {
    var words: String
    init(_ words: String) { self.words = words }
  }
}
