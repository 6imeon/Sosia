import AXKit
import ApplicationServices
import Foundation

/// An accessibility action on a snapshot element (docs/research/eyes-hands-safety.md §2.1).
public enum UIAction: Sendable, Equatable {
  case press
  case confirm
  case showMenu
  case pick
  case setValue(String)
  case focus
  case select
  case expand(Bool)
  case raise
  case increment
  case decrement
  case cancel

  /// The tool's name for it.
  public var verb: String {
    switch self {
    case .press: "press"
    case .confirm: "confirm"
    case .showMenu: "show_menu"
    case .pick: "pick"
    case .setValue: "set_value"
    case .focus: "focus"
    case .select: "select"
    case .expand(let open): open ? "expand" : "collapse"
    case .raise: "raise"
    case .increment: "increment"
    case .decrement: "decrement"
    case .cancel: "cancel"
    }
  }

  public init?(verb: String, value: String?) {
    switch verb {
    case "press": self = .press
    case "confirm": self = .confirm
    case "show_menu": self = .showMenu
    case "pick": self = .pick
    case "set_value": self = .setValue(value ?? "")
    case "focus": self = .focus
    case "select": self = .select
    case "expand": self = .expand(true)
    case "collapse": self = .expand(false)
    case "raise": self = .raise
    case "increment": self = .increment
    case "decrement": self = .decrement
    case "cancel": self = .cancel
    default: return nil
    }
  }
}

/// The calls behind each `UIAction`, with the next verb tried when an element refuses one (research §2.2). Only on
/// `AXService`'s queue.
enum AXActions {
  static func perform(_ action: UIAction, on element: AXUIElement) throws(AXFailure) {
    switch action {
    case .press: try first([kAXPressAction, kAXPickAction, kAXConfirmAction], on: element)
    case .confirm: try first([kAXConfirmAction, kAXPressAction], on: element)
    case .showMenu: try first([kAXShowMenuAction, kAXPressAction], on: element)
    case .pick: try first([kAXPickAction, kAXPressAction], on: element)
    case .increment: try act(kAXIncrementAction, on: element)
    case .decrement: try act(kAXDecrementAction, on: element)
    case .cancel: try act(kAXCancelAction, on: element)
    case .setValue(let text):
      guard settable(element, kAXValueAttribute) else { throw .unsettable }
      try set(element, kAXValueAttribute, text as CFString)
    case .focus:
      try set(element, kAXFocusedAttribute, kCFBooleanTrue)
    case .select:
      do {
        try set(element, kAXSelectedAttribute, kCFBooleanTrue)
      } catch {
        // Rows are often selected through their table.
        guard let table = AXRead.element(element, kAXParentAttribute) else { throw error }
        try set(table, kAXSelectedRowsAttribute, [element] as CFArray)
      }
    case .expand(let open):
      do {
        try set(element, kAXExpandedAttribute, open ? kCFBooleanTrue : kCFBooleanFalse)
      } catch {
        try act(kAXPressAction, on: element)
      }
    case .raise:
      try act(kAXRaiseAction, on: element)
      _ = AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
  }

  /// Presses the menu bar item at `path`, such as ["File", "Save"]. Some apps fill a menu only when it opens, so
  /// a missing item opens the menu once and looks again.
  static func menu(_ path: [String], app: AXUIElement) throws(AXFailure) {
    guard let bar = AXRead.element(app, kAXMenuBarAttribute), !path.isEmpty else { throw .noValue }
    var container = bar
    var parentItem: AXUIElement?
    var opened: AXUIElement?
    // A menu opened only to fill it is closed again, unless the press closed it.
    defer { if let opened { AXUIElementPerformAction(opened, kAXCancelAction as CFString) } }
    for (index, title) in path.enumerated() {
      var item = child(of: container, titled: title)
      if item == nil, opened == nil, let parentItem {
        AXUIElementPerformAction(parentItem, kAXPressAction as CFString)
        opened = container
        Thread.sleep(forTimeInterval: 0.1)
        item = child(of: container, titled: title)
      }
      guard let item else { throw .noValue }
      if index == path.count - 1 {
        try act(kAXPressAction, on: item)
        opened = nil
        return
      }
      guard let submenu = AXRead.elements(item, kAXChildrenAttribute, limit: 1).first else { throw .noValue }
      parentItem = item
      container = submenu
    }
    throw .noValue
  }

  private static func child(of container: AXUIElement, titled title: String) -> AXUIElement? {
    AXRead.elements(container, kAXChildrenAttribute, limit: 300).first {
      let name = AXRead.string(AXRead.copy($0, kAXTitleAttribute)) ?? ""
      return name.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        || name.replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespaces)
          .compare(title.replacingOccurrences(of: "...", with: ""), options: .caseInsensitive) == .orderedSame
    }
  }

  private static func first(_ actions: [String], on element: AXUIElement) throws(AXFailure) {
    var last = AXFailure.unsupported
    for action in actions {
      do {
        try act(action, on: element)
        return
      } catch .unsupported {
        last = .unsupported
      } catch {
        throw error
      }
    }
    throw last
  }

  private static func act(_ action: String, on element: AXUIElement) throws(AXFailure) {
    var result = AXUIElementPerformAction(element, action as CFString)
    if result == .cannotComplete {
      // Busy: once more after a moment (research §2.2).
      Thread.sleep(forTimeInterval: 0.15)
      result = AXUIElementPerformAction(element, action as CFString)
    }
    guard result == .success else { throw AXFailure(result) }
  }

  private static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) throws(AXFailure) {
    let result = AXUIElementSetAttributeValue(element, attribute as CFString, value)
    guard result == .success else { throw AXFailure(result) }
  }

  static func settable(_ element: AXUIElement, _ attribute: String) -> Bool {
    var settable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
  }

  /// A cheap fingerprint of what an action might change: the target's state, the app's focus and windows.
  static func fingerprint(_ element: AXUIElement, app: AXUIElement) -> [String] {
    let target = AXRead.multiple(
      element, [kAXValueAttribute, kAXSelectedAttribute, kAXExpandedAttribute, kAXFocusedAttribute])
    let window = AXRead.element(app, kAXFocusedWindowAttribute)
    let focused = AXRead.element(app, kAXFocusedUIElementAttribute)
    return target.map { $0.map { String(describing: $0) } ?? "-" } + [
      window.map { AXRead.string(AXRead.copy($0, kAXTitleAttribute)) ?? "untitled" } ?? "-",
      focused.map { String(CFHash($0)) } ?? "-",
      String(AXRead.count(app, kAXWindowsAttribute) ?? 0),
      window.map { String(AXRead.count($0, kAXChildrenAttribute) ?? 0) } ?? "-",
    ]
  }
}
