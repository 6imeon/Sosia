import AXKit
import ApplicationServices

/// The real tree: one batched read per element (docs/research/eyes-hands-safety.md §1.2). Used only on
/// `AXService`'s queue.
struct AXNodeSource: NodeSource {
  func read(_ element: AXUIElement) -> RawNode {
    let v = AXRead.multiple(element, AXNames.walk)
    func at(_ index: AXNames.Index) -> CFTypeRef? { v[index.rawValue] }
    var frame: CGRect?
    if let origin = AXRead.point(at(.position)), let size = AXRead.size(at(.size)) {
      frame = CGRect(origin: origin, size: size)
    }
    let role = AXRead.string(at(.role)) ?? "AXUnknown"
    let subrole = AXRead.string(at(.subrole))
    let secure = AXRead.isSecure(role: role, subrole: subrole)
    return RawNode(
      axRole: role, axSubrole: subrole, title: AXRead.string(at(.title)),
      description: AXRead.string(at(.description)),
      // Never read a secure field's value, even though it is empty anyway.
      value: secure ? nil : Self.text(at(.value)),
      placeholder: AXRead.string(at(.placeholder)), identifier: AXRead.string(at(.identifier)),
      help: AXRead.string(at(.help)), frame: frame, enabled: AXRead.bool(at(.enabled)),
      focused: AXRead.bool(at(.focused)), selected: AXRead.bool(at(.selected)),
      expanded: AXRead.bool(at(.expanded)), hidden: AXRead.bool(at(.hidden)))
  }

  func children(of element: AXUIElement, raw: RawNode, limit: Int) -> (nodes: [AXUIElement], total: Int?) {
    if Pruning.bigContainers.contains(raw.axRole) {
      for attribute in [kAXVisibleRowsAttribute, kAXVisibleChildrenAttribute] {
        let visible = AXRead.elements(element, attribute, limit: limit)
        if !visible.isEmpty {
          let total = AXRead.count(element, kAXRowsAttribute) ?? AXRead.count(element, kAXChildrenAttribute)
          return (visible, total)
        }
      }
    }
    let children = AXRead.elements(element, kAXChildrenAttribute, limit: limit)
    var total: Int?
    if children.count == limit, let count = AXRead.count(element, kAXChildrenAttribute), count > limit {
      total = count
    }
    return (children, total)
  }

  func titleElementText(of element: AXUIElement) -> String? {
    guard let title = AXRead.element(element, kAXTitleUIElementAttribute) else { return nil }
    return AXRead.string(AXRead.copy(title, kAXValueAttribute)) ?? AXRead.string(AXRead.copy(title, kAXTitleAttribute))
  }

  /// Strings and numbers as text.
  static func text(_ value: CFTypeRef?) -> String? {
    if let string = AXRead.string(value) { return string }
    if let number = AXRead.number(value) {
      return number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
    }
    return nil
  }
}
