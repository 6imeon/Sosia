import AXKit
import CoreGraphics
import Foundation

/// What a snapshot looks at.
public enum SnapshotScope: Sendable, Equatable {
  /// The focused window, sheets and dialogs included.
  case window
  /// The focused element and what is inside it.
  case focused
  /// The menu bar's menus, or the items of the menu at `path`.
  case menubar(path: [String])
  /// Every window of the app.
  case app
  /// One element from a recent snapshot, walked again.
  case element(ElementID)

  public var name: String {
    switch self {
    case .window: "window"
    case .focused: "focused"
    case .menubar: "menubar"
    case .app: "app"
    case .element: "element"
    }
  }
}

/// One accessibility snapshot, ready to show the model (docs/research/eyes-hands-safety.md §1.4).
public struct UISnapshot: Sendable, Equatable {
  public var app: AppInfo
  public var display: DisplayInfo
  public var scope: SnapshotScope
  public var nodes: [UINode]
  public var seen: Int
  public var partial: Bool
  public var cut: Bool
  /// Some of the window wasn't read (`WalkResult.hasUnread`): words not found may still be there.
  public var hasUnread: Bool
  public var elapsed: Duration

  public init(
    app: AppInfo, display: DisplayInfo, scope: SnapshotScope, nodes: [UINode], seen: Int, partial: Bool = false,
    cut: Bool = false, hasUnread: Bool = false, elapsed: Duration = .zero
  ) {
    self.app = app
    self.display = display
    self.scope = scope
    self.nodes = nodes
    self.seen = seen
    self.partial = partial
    self.cut = cut
    self.hasUnread = hasUnread
    self.elapsed = elapsed
  }

  /// Elements the model can act on.
  public var actionableCount: Int { nodes.count { Pruning.actionable.contains($0.axRole) } }

  /// Too little to act on by id: a screenshot goes with it (SPEC §8.1 "attach, don't ask").
  public var isThin: Bool { actionableCount < 5 }

  /// Every label and value, for the provenance backstop. Screen text: never logged.
  public var screenText: String {
    nodes.flatMap { [$0.label, $0.value].compactMap { $0 } }.joined(separator: "\n")
  }

  public func node(_ id: ElementID) -> UINode? { nodes.first { $0.id == id } }

  /// The compact line format.
  public func render() -> String { SnapshotFormatter.render(self) }

  /// The smallest element whose frame holds `point` (Quartz), the deeper one on a tie: what a click there landed
  /// on, as the snapshot saw it. Nil when no element holds it.
  public func innermostNode(at point: CGPoint) -> UINode? {
    nodes.compactMap { node -> (node: UINode, area: CGFloat)? in
      guard let frame = node.frame, frame.contains(point) else { return nil }
      return (node, frame.width * frame.height)
    }
    .min { ($0.area, -$0.node.depth) < ($1.area, -$1.node.depth) }?
    .node
  }
}

/// `id role "label" =value note [x,y,w,h] flags`, one line per element, indented one space per level, under a header
/// line. Frames are in model space (`AXKit.Geometry`).
public enum SnapshotFormatter {
  public static func render(_ snapshot: UISnapshot) -> String {
    var lines = [header(snapshot)]
    lines += snapshot.nodes.map { line($0, display: snapshot.display) }
    if let note = limitNote(snapshot) { lines.append(note) }
    if snapshot.nodes.isEmpty { lines.append("(nothing readable: use screenshot)") }
    return lines.joined(separator: "\n")
  }

  /// What a look that doesn't have everything says of it.
  static func limitNote(_ snapshot: UISnapshot) -> String? {
    if snapshot.cut {
      return "… cut at \(snapshot.nodes.count) lines; use scope=element with a container's id to see inside it"
    }
    return snapshot.partial
      ? "… partial: the app is large or slow; use scope=focused or scope=element to narrow it" : nil
  }

  static func header(_ snapshot: UISnapshot) -> String {
    let display = snapshot.display
    let size = display.modelSize
    let bundle = snapshot.app.bundleID.map { " (\($0))" } ?? ""
    return
      "app \(snapshot.app.name)\(bundle) · \(snapshot.scope.name) · display \(display.number) "
      + "\(Int(size.width))x\(Int(size.height)) @\(format(display.scale)) · \(snapshot.seen) seen, "
      + "\(snapshot.nodes.count) shown"
  }

  static func line(_ node: UINode, display: DisplayInfo) -> String {
    var parts = [String(repeating: " ", count: node.depth) + node.id.description, role(node)]
    if let label = node.label { parts.append(quote(label)) }
    if let value = node.value {
      parts.append(["on", "off", "mixed"].contains(value) || Double(value) != nil ? "=\(value)" : "=" + quote(value))
    } else if node.isSecure {
      parts.append("=<secure>")
    }
    if let note = node.note { parts.append(note) }
    if let frame = node.frame {
      let r = Geometry.toModel(frame, on: display)
      parts.append(
        "[\(Int(r.minX.rounded())),\(Int(r.minY.rounded())),\(Int(r.width.rounded())),\(Int(r.height.rounded()))]")
    }
    parts += flagWords(node.flags)
    return parts.joined(separator: " ")
  }

  static let roleNames: [String: String] = [
    "AXStaticText": "text", "AXPopUpButton": "popup", "AXCheckBox": "checkbox", "AXRadioButton": "radio",
    "AXDisclosureTriangle": "disclosure", "AXSecureTextField": "textfield",
  ]

  /// Subroles shown after a slash, because they change what the element is.
  static let subroleNames: [String: String] = [
    "AXSearchField": "search", "AXSecureTextField": "secure", "AXCloseButton": "close",
    "AXMinimizeButton": "minimise", "AXZoomButton": "zoom", "AXFullScreenButton": "fullscreen", "AXDialog": "dialog",
    "AXSystemDialog": "dialog", "AXSwitch": "switch", "AXToggle": "toggle", "AXTabButton": "tab",
    "AXSortButton": "sort", "AXTextLink": "link",
  ]

  static func role(_ node: UINode) -> String { role(node.axRole, subrole: node.axSubrole) }

  /// The short role the model sees, such as `button`, `checkbox` or `textfield/search`.
  public static func role(_ axRole: String, subrole: String?) -> String {
    let base = roleNames[axRole] ?? (axRole.hasPrefix("AX") ? String(axRole.dropFirst(2)) : axRole).lowercased()
    if axRole == "AXSecureTextField" { return "textfield/secure" }
    guard let subrole, let short = subroleNames[subrole] else { return base }
    return "\(base)/\(short)"
  }

  static func flagWords(_ flags: UIFlags) -> [String] {
    [
      (UIFlags.focused, "focused"), (.selected, "selected"), (.disabled, "disabled"), (.expanded, "expanded"),
      (.risk, "risk"), (.secure, "secure"),
    ].compactMap { flags.contains($0.0) ? $0.1 : nil }
  }

  static func quote(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  static func format(_ scale: Double) -> String {
    scale == 1 ? "1.0" : String(format: "%.2f", scale)
  }
}
