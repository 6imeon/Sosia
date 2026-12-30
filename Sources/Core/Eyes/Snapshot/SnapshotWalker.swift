import AXKit
import CoreGraphics
import Foundation

// The accessibility walk (docs/research/eyes-hands-safety.md §1.2–1.4). It works over a `NodeSource`, so the same
// code walks a real app and a fake tree in the tests.

/// One element's attributes as read, before pruning.
public struct RawNode: Sendable, Equatable {
  public var axRole: String
  public var axSubrole: String?
  public var title: String?
  public var description: String?
  /// The value as text, if it was a string or a number.
  public var value: String?
  public var placeholder: String?
  public var identifier: String?
  public var help: String?
  /// Quartz global points.
  public var frame: CGRect?
  public var enabled: Bool?
  public var focused: Bool?
  public var selected: Bool?
  public var expanded: Bool?
  public var hidden: Bool?

  public init(
    axRole: String, axSubrole: String? = nil, title: String? = nil, description: String? = nil, value: String? = nil,
    placeholder: String? = nil, identifier: String? = nil, help: String? = nil, frame: CGRect? = nil,
    enabled: Bool? = nil, focused: Bool? = nil, selected: Bool? = nil, expanded: Bool? = nil, hidden: Bool? = nil
  ) {
    self.axRole = axRole
    self.axSubrole = axSubrole
    self.title = title
    self.description = description
    self.value = value
    self.placeholder = placeholder
    self.identifier = identifier
    self.help = help
    self.frame = frame
    self.enabled = enabled
    self.focused = focused
    self.selected = selected
    self.expanded = expanded
    self.hidden = hidden
  }
}

/// Where the walk reads elements from.
public protocol NodeSource {
  associatedtype Node
  func read(_ node: Node) -> RawNode
  /// At most `limit` children: the visible rows only for tables, lists and outlines. `total` is the full count when
  /// it differs.
  func children(of node: Node, raw: RawNode, limit: Int) -> (nodes: [Node], total: Int?)
  /// The text of a separate label element, for a field with no label of its own.
  func titleElementText(of node: Node) -> String?
}

public struct SnapshotLimits: Sendable, Equatable {
  public var depth = 30
  public var nodes = 2_000
  public var lines = 200
  public var children = 50
  public var time: Duration = .milliseconds(400)
  public var text = 60
  public var staticText = 120

  public init() {}

  /// For a look that only Sosia's own steps read, by a control's words: the model is sent none of it, so it goes on
  /// to the end of a long page, where a page often keeps its panels and dialogs (plan 112).
  public static let whole = {
    var limits = SnapshotLimits()
    limits.nodes = 8_000
    limits.lines = 2_000
    limits.children = 500
    limits.time = .seconds(1)
    return limits
  }()
}

public struct WalkResult<Node> {
  public var nodes: [UINode] = []
  /// The element behind each node, in the same order.
  public var elements: [Node] = []
  public var seen = 0
  /// The node or time cap ended the walk early.
  public var partial = false
  /// The line cap ended the walk early.
  public var cut = false
  /// Something of the window wasn't read: rows or parts out of view, more children than the limit, a level too deep, or a
  /// text that was shortened. Words not found may still be there.
  public var hasUnread = false
}

public struct SnapshotWalker<Source: NodeSource> {
  public var source: Source
  public var limits = SnapshotLimits()
  /// Elements outside this (the window on its display, Quartz) are skipped. Nil keeps everything, as for menus.
  public var clip: CGRect?
  /// Close, minimise and zoom buttons are kept only for the whole-app scope.
  public var keepWindowButtons = false
  /// Flags a node `risk` when the safety rules would ask before pressing it.
  public var isRisky: (UINode) -> Bool = { _ in false }

  private var result = WalkResult<Source.Node>()
  private var nextIndex = 1
  private var deadline = ContinuousClock.now

  public init(source: Source, firstID: ElementID, clip: CGRect? = nil) {
    self.source = source
    self.nextIndex = firstID.index
    self.clip = clip
  }

  public mutating func walk(_ root: Source.Node) -> WalkResult<Source.Node> {
    result = WalkResult()
    deadline = .now + limits.time
    visit(root, depth: 0, level: 0, parentLabel: nil)
    return result
  }

  /// `depth` counts every level walked; `level` counts the levels kept, for the indent.
  private mutating func visit(_ node: Source.Node, depth: Int, level: Int, parentLabel: String?) {
    guard !stopped else { return }
    result.seen += 1
    if result.seen > limits.nodes || ContinuousClock.now > deadline {
      result.partial = true
      return
    }
    let raw = source.read(node)
    if raw.hidden == true || Pruning.isDecorative(raw, keepWindowButtons: keepWindowButtons) { return }
    if let clip, let frame = raw.frame {
      if frame.width <= 0 || frame.height <= 0 { return }
      if !frame.intersects(clip) {
        result.hasUnread = true
        return
      }
    }

    var label = Pruning.label(raw, limit: limits.text, staticLimit: limits.staticText)
    if label == nil, Pruning.wantsTitleElement(raw) {
      label = source.titleElementText(of: node).flatMap { Pruning.clean($0, limit: limits.text) }
    }
    let value = Pruning.value(raw, limit: limits.text)
    let (children, total) =
      depth < limits.depth ? source.children(of: node, raw: raw, limit: limits.children) : ([], nil)
    if depth >= limits.depth || (total ?? 0) > children.count || [label, value].contains(where: Pruning.isShortened) {
      result.hasUnread = true
    }

    if Pruning.flattens(raw, label: label, value: value) {
      for child in children { visit(child, depth: depth + 1, level: level, parentLabel: parentLabel) }
      return
    }
    if raw.axRole == "AXStaticText", let label, label == parentLabel { return }
    guard result.nodes.count < limits.lines else {
      result.cut = true
      return
    }

    var line = UINode(
      id: ElementID(nextIndex), axRole: raw.axRole, axSubrole: raw.axSubrole, label: label, value: value,
      identifier: raw.identifier, frame: raw.frame, flags: Pruning.flags(raw), depth: level,
      note: total.map { "rows=\($0) shown=\(children.count)" })
    if isRisky(line) { line.flags.insert(.risk) }
    nextIndex += 1
    result.nodes.append(line)
    result.elements.append(node)
    for child in children { visit(child, depth: depth + 1, level: level + 1, parentLabel: label) }
  }

  private var stopped: Bool { result.partial || result.cut }
}
