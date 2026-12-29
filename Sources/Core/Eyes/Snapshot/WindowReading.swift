import AXKit
import ApplicationServices
import CoreGraphics

/// What a window says of itself, to find a place in it again (plan 106). Other people's words: never logged.
public struct WindowReading: Sendable, Equatable {
  public var title: String?
  /// A page's address, whole: what may be kept of it is the caller's to say.
  public var address: String?
  /// How far down the page is, from 0 to 1. Nil when all of it shows, or the app doesn't say.
  public var down: Double?

  public init(title: String? = nil, address: String? = nil, down: Double? = nil) {
    (self.title, self.address, self.down) = (title, address, down)
  }
}

/// What is under a point in an app.
public struct PointedAt: Sendable, Equatable {
  /// In a word: "button", "image".
  public var role: String
  public var label: String?
  /// A page's own names for it.
  public var domID: String?
  public var classes: [String]
  /// In Quartz points.
  public var frame: CGRect

  public init(role: String, label: String? = nil, domID: String? = nil, classes: [String] = [], frame: CGRect) {
    (self.role, self.label, self.domID, self.classes, self.frame) = (role, label, domID, classes, frame)
  }
}

extension Snapshotter {
  /// The window of `app` at `frame`, or its front one. Keeps no ids. Nothing is read of an app the owner hides.
  public func reading(of app: AppInfo, at frame: CGRect?) async -> WindowReading {
    guard isReadable(app) else { return WindowReading() }
    return await ax.run { _ in
      let element = AXRead.app(app.pid)
      let here = frame.flatMap { frame in Self.windows(of: element, at: frame) }.flatMap {
        $0.count == 1 ? $0.first : nil
      }
      guard let window = here ?? AXRead.window(of: element) else { return WindowReading() }
      var reading = WindowReading(title: AXRead.string(AXRead.copy(window, kAXTitleAttribute)))
      guard let first = PageSearch(source: AXNodeSource()).page(in: window) else {
        reading.address = AXRead.string(AXRead.copy(window, kAXDocumentAttribute))
        return reading
      }
      // A browser can have more than one, some of them its own.
      let page = Self.mainPage(in: window)?.page ?? first
      reading.address = Self.url(AXRead.copy(page, kAXURLAttribute))
      // A browser's window can add the name of the owner's profile to the page's.
      if PageFrame.isOnTheWeb(reading.address),
        let title = AXRead.string(AXRead.copy(page, kAXTitleAttribute)), !title.isEmpty
      {
        reading.title = title
      }
      if let whole = AXRead.frame(page), let seen = AXRead.element(page, kAXParentAttribute).flatMap(AXRead.frame) {
        reading.down = Self.down(page: whole, seen: seen)
      }
      return reading
    }
  }

  /// What is at `point` in `app`: the control the words or the picture there belong to, when there is one.
  public func pointedAt(_ point: CGPoint, in app: AppInfo) async -> PointedAt? {
    guard isReadable(app) else { return nil }
    return await ax.run { _ in
      var found: AXUIElement?
      let element = AXRead.app(app.pid)
      guard AXUIElementCopyElementAtPosition(element, Float(point.x), Float(point.y), &found) == .success, let found,
        let first = Self.facts(found)
      else { return nil }
      var (best, here) = (first, found)
      for _ in 0..<4 {
        guard let up = AXRead.element(here, kAXParentAttribute), let facts = Self.facts(up) else { break }
        here = up
        if Self.controls.contains(facts.role) {
          best = facts
          best.label = facts.label ?? first.label
          break
        }
      }
      return best
    }
  }

  func isReadable(_ app: AppInfo) -> Bool {
    AXIsProcessTrusted() && app.bundleID.map { !excluded().contains($0) } != false
  }

  /// `page` is the whole of it, partly scrolled away; `seen` is what shows it.
  static func down(page: CGRect, seen: CGRect) -> Double? {
    let hidden = page.height - seen.height
    guard hidden > 20 else { return nil }
    return min(1, max(0, (seen.minY - page.minY) / hidden))
  }

  private static let controls: Set = ["button", "link", "image", "heading", "field", "menu button", "checkbox", "tab"]

  private static func facts(_ element: AXUIElement) -> PointedAt? {
    let values = AXRead.multiple(
      element,
      [
        kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, "AXDOMIdentifier",
        "AXDOMClassList", kAXSubroleAttribute,
      ])
    guard let role = AXRead.string(values[0]), let frame = AXRead.frame(element) else { return nil }
    let isSecret = AXRead.isSecure(role: role, subrole: AXRead.string(values[6]))
    // What is typed in a field is the owner's, not its name.
    let words = role == kAXStaticTextRole || role == "AXHeading" ? values[3] : nil
    let label = [values[1], values[2], isSecret ? nil : words].lazy.compactMap(AXRead.string).first { !$0.isEmpty }
    let id = AXRead.string(values[4]).flatMap { $0.isEmpty ? nil : $0 }
    let classes = (values[5] as? [String]) ?? []
    return PointedAt(role: name(role), label: label, domID: id, classes: classes, frame: frame)
  }

  /// "AXPopUpButton" is "menu button"; one with no name here is its own, without the "AX".
  static func name(_ role: String) -> String {
    switch role {
    case "AXStaticText": "text"
    case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": "field"
    case "AXPopUpButton", "AXMenuButton": "menu button"
    case "AXCheckBox": "checkbox"
    case "AXRadioButton": "tab"
    case "AXWebArea": "page"
    case "AXGroup", "AXScrollArea", "AXLayoutArea", "AXSplitGroup": "area"
    default: role.replacing(/^AX/, with: "").lowercased()
    }
  }

  static func url(_ value: CFTypeRef?) -> String? {
    guard let value else { return nil }
    if CFGetTypeID(value) == CFURLGetTypeID() { return (unsafeDowncast(value, to: CFURL.self) as URL).absoluteString }
    return AXRead.string(value)
  }
}
