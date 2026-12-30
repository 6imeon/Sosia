import AXKit
import ApplicationServices
import Foundation

/// A browser's tab (plan 109). Its title is screen text: never logged.
public struct BrowserTab: Sendable, Equatable {
  public var key: Int
  public var title: String
  /// The one its window shows.
  public var isShowing: Bool
  /// Its window is the browser's front one too, so it is what the owner sees there.
  public var isInFront: Bool

  public init(key: Int, title: String, isShowing: Bool, isInFront: Bool = false) {
    (self.key, self.title, self.isShowing, self.isInFront) = (key, title, isShowing, isInFront)
  }
}

public enum TabEnd: Sendable, Equatable {
  case closed
  /// It was closed already.
  case gone
  /// The page asks before it is left, or the browser has no way to close it that is sure.
  case stays
}

/// A browser's tabs at one moment.
public struct TabsNow: Sendable, Equatable {
  public var tabs: [BrowserTab]
  /// The highest key given so far: a tab with a higher one was never seen until later.
  public var newest: Int

  public init(_ tabs: [BrowserTab], newest: Int) { (self.tabs, self.newest) = (tabs, newest) }
}

extension Hands {
  /// Every tab of the browser. Never looks inside a page. Nil when it couldn't all be read, as from a browser that is busy: that
  /// isn't the same as having none. A window with no row of tabs, as Safari's with one page, has none here.
  public func tabs(in app: AppInfo) async -> TabsNow? {
    await ax.run { service in
      guard let found = try? AXTabs.all(AXRead.app(app.pid)) else { return nil }
      let tabs = found.map { tab in
        BrowserTab(
          key: service.number(ofTab: tab.element, in: app.pid), title: tab.title, isShowing: tab.isShowing,
          isInFront: tab.isInFront)
      }
      service.forgetTabs(besides: Set(tabs.map(\.key)), in: app.pid) { !AXTabs.isThere($0) }
      return TabsNow(tabs, newest: service.newestTab)
    }
  }

  /// The address of the page in the window that shows this tab; nil when it isn't the one showing or says none.
  public func address(ofTab key: Int, in app: AppInfo) async -> URL? {
    await ax.run { service in service.tab(key, in: app.pid).flatMap(AXTabs.address) }
  }

  /// Shows that very tab in its window, and looks that it does. Sosia moves only to tabs a presentation opened (plan 112).
  public func show(tab key: Int, in app: AppInfo) async -> Bool {
    let isPressed = await ax.run { service in
      guard let element = service.tab(key, in: app.pid), AXTabs.isThere(element) else { return false }
      return AXTabs.show(element)
    }
    guard isPressed else { return false }
    for _ in 0..<20 {
      if await ax.run({ service in service.tab(key, in: app.pid).map(AXTabs.isShowing) ?? false }) { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return false
  }

  /// Loads the page in the browser's front window again. False: it has no such item in its menus.
  public func reload(_ app: AppInfo) async -> Bool {
    await ax.run { _ in AXTabs.reload(AXRead.app(app.pid)) }
  }

  /// Closes that very tab, in front or not, and looks that it went. It answers no question the page asks, and with no sure
  /// way to close this one it closes nothing: another tab may be the owner's.
  public func close(tab key: Int, in app: AppInfo) async -> TabEnd {
    let told = await ax.run { service -> Bool? in
      guard let element = service.tab(key, in: app.pid), AXTabs.isThere(element) else { return nil }
      return AXTabs.close(element, app: AXRead.app(app.pid))
    }
    guard let told else { return .gone }
    guard told else { return .stays }
    for _ in 0..<20 {
      let isThere = await ax.run { service in service.tab(key, in: app.pid).map(AXTabs.isThere) ?? false }
      if !isThere { return .closed }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return .stays
  }
}

/// Tabs in the accessibility tree. Only on `AXService`'s queue.
enum AXTabs {
  struct Found {
    var element: AXUIElement
    var title: String
    var isShowing: Bool
    var isInFront = false
  }

  /// Something wasn't read, so what was may not be all.
  struct Unread: Error {}

  /// How far down a window its row of tabs may be, and how much is read to find it.
  private static let depth = 12
  private static let mostRead = 600

  static func all(_ app: AXUIElement) throws(Unread) -> [Found] {
    let main = AXRead.element(app, kAXMainWindowAttribute)
    var found: [Found] = []
    for window in try elements(app, kAXWindowsAttribute, limit: 60) {
      let isInFront = main.map { CFEqual($0, window) } ?? false
      for var tab in try tabs(in: window) {
        tab.isInFront = isInFront && tab.isShowing
        found.append(tab)
      }
    }
    return found
  }

  /// Looked for level by level, as the row of tabs is near the top and a side bar can be long. Pages aren't entered.
  private static func tabs(in window: AXUIElement) throws(Unread) -> [Found] {
    var level = [window]
    var read = 0
    for _ in 0..<depth {
      var next: [AXUIElement] = []
      for element in level {
        read += 1
        guard read < mostRead else { throw Unread() }
        let role = string(element, kAXRoleAttribute)
        if role == "AXWebArea" { continue }
        if role == kAXTabGroupRole {
          let tabs = try members(of: element)
          if !tabs.isEmpty { return tabs }
        }
        next += try elements(element, kAXChildrenAttribute, limit: 100)
      }
      guard !next.isEmpty else { return [] }
      level = next
    }
    return []
  }

  /// The tabs in a row of them. A browser may put some in groups of the owner's own.
  private static func members(of row: AXUIElement, deeper: Int = 2) throws(Unread) -> [Found] {
    var found: [Found] = []
    for child in try elements(row, kAXChildrenAttribute, limit: 1_000) {
      let values = AXRead.multiple(
        child, [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXSelectedAttribute])
      let role = AXRead.string(values[0])
      if role == kAXRadioButtonRole {
        let title = [values[1], values[2]].compactMap(AXRead.string).first { !$0.isEmpty } ?? ""
        found.append(
          Found(
            element: child, title: title, isShowing: AXRead.bool(values[3]) ?? AXRead.bool(values[4]) ?? false))
      } else if role != "AXWebArea", deeper > 0 {
        found += try members(of: child, deeper: deeper - 1)
      }
    }
    return found
  }

  /// The list, empty when the element has none; an app that didn't answer in time throws.
  private static func elements(_ element: AXUIElement, _ attribute: String, limit: Int) throws(Unread) -> [AXUIElement]
  {
    var values: CFArray?
    let result = AXUIElementCopyAttributeValues(element, attribute as CFString, 0, limit, &values)
    guard result != .cannotComplete else { throw Unread() }
    guard result == .success, let list = values as [AnyObject]? else { return [] }
    return list.compactMap { item in
      CFGetTypeID(item) == AXUIElementGetTypeID() ? unsafeDowncast(item, to: AXUIElement.self) : nil
    }
  }

  static func isThere(_ element: AXUIElement) -> Bool {
    var role: CFTypeRef?
    // A browser too busy to answer hasn't closed it.
    return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) != .invalidUIElement
  }

  /// Tells the browser to close this one. False: there was no sure way to.
  static func close(_ element: AXUIElement, app: AXUIElement) -> Bool {
    // Its own close button, which works for a tab that isn't showing too. One that plays sound has a second button, before it.
    let buttons = AXRead.elements(element, kAXChildrenAttribute, limit: 10).filter {
      string($0, kAXRoleAttribute) == kAXButtonRole
    }
    if let button = buttons.max(by: { (AXRead.frame($0)?.minX ?? 0) < (AXRead.frame($1)?.minX ?? 0) }), press(button) {
      return true
    }
    return closeByMenu(element, app: app)
  }

  static func show(_ element: AXUIElement) -> Bool {
    if let window = AXRead.element(element, kAXWindowAttribute) {
      AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
      AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }
    return isShowing(element) || press(element)
  }

  static func reload(_ app: AXUIElement) -> Bool { menuItem(app, key: "R", among: 7).map(press) ?? false }

  /// A browser that shows no close button to others: the tab is shown, and the menu's ⌘W pressed once it is certain that this
  /// is the one it would close.
  private static func closeByMenu(_ element: AXUIElement, app: AXUIElement) -> Bool {
    guard let window = AXRead.element(element, kAXWindowAttribute), let item = menuItem(app, key: "W", among: 5) else {
      return false
    }
    if !isShowing(element) {
      guard press(element) else { return false }
      for _ in 0..<10 where !isShowing(element) { Thread.sleep(forTimeInterval: 0.03) }
    }
    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    guard isShowing(element), let main = AXRead.element(app, kAXMainWindowAttribute), CFEqual(main, window) else {
      return false
    }
    return press(item)
  }

  /// The menu bar's item for ⌘W or another key, by that: its name is in the owner's language. `among`: the first menus.
  private static func menuItem(_ app: AXUIElement, key: String, among: Int) -> AXUIElement? {
    guard let bar = AXRead.element(app, kAXMenuBarAttribute) else { return nil }
    for title in AXRead.elements(bar, kAXChildrenAttribute, limit: among) {
      guard let menu = AXRead.elements(title, kAXChildrenAttribute, limit: 1).first else { continue }
      for item in AXRead.elements(menu, kAXChildrenAttribute, limit: 60)
      where string(item, kAXMenuItemCmdCharAttribute)?.uppercased() == key
        && AXRead.number(AXRead.copy(item, kAXMenuItemCmdModifiersAttribute)) == 0
      {
        return item
      }
    }
    return nil
  }

  /// The page's address, when the window this tab is in shows it.
  static func address(of element: AXUIElement) -> URL? {
    guard isShowing(element), let window = AXRead.element(element, kAXWindowAttribute) else { return nil }
    var level = [window]
    var read = 0
    for _ in 0..<depth + 4 {
      // Chrome gives it to a group near the top as well as to the page.
      for element in level {
        for name in [kAXURLAttribute, kAXDocumentAttribute] {
          guard let value = AXRead.copy(element, name) else { continue }
          let url =
            CFGetTypeID(value) == CFURLGetTypeID()
            ? unsafeDowncast(value, to: CFURL.self) as URL : AXRead.string(value).flatMap(URL.init)
          if let url, url.scheme != nil { return url }
        }
      }
      read += level.count
      guard read < mostRead else { return nil }
      level = level.flatMap { AXRead.elements($0, kAXChildrenAttribute, limit: 60) }
    }
    return nil
  }

  static func isShowing(_ tab: AXUIElement) -> Bool {
    AXRead.bool(AXRead.copy(tab, kAXValueAttribute)) ?? AXRead.bool(AXRead.copy(tab, kAXSelectedAttribute)) ?? false
  }

  private static func press(_ element: AXUIElement) -> Bool {
    let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
    // It may be busy closing the page, or asking about it: what follows looks whether it went.
    return result == .success || result == .cannotComplete
  }

  private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    AXRead.string(AXRead.copy(element, attribute))
  }
}
