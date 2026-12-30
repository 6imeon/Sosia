import AXKit
import ApplicationServices
import Foundation
import Safety

/// What the safety rules are told about an element (docs/research/eyes-hands-safety.md §7.2), read live. Only on
/// `AXService`'s queue.
enum AXFacts {
  private static let names = [
    kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
    kAXHelpAttribute, kAXIdentifierAttribute, kAXRoleDescriptionAttribute,
  ]

  /// Roles a click sets off. A click on anything else (text, an image, a group) is checked against the nearest of
  /// these above it.
  static let actionable: Set<String> = [
    "AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox",
    "AXRadioButton", "AXSwitch", "AXDisclosureTriangle", "AXTab", "AXDockItem", "AXCell", "AXRow", "AXTextField",
    "AXTextArea", "AXSearchField", "AXComboBox", "AXSlider", "AXIncrementor", "AXSecureTextField",
  ]

  static func read(_ element: AXUIElement, app: AppInfo?) -> TargetFacts {
    let values = AXRead.multiple(element, names)
    let role = AXRead.string(values[0])
    let subrole = AXRead.string(values[1])
    let secure = AXRead.isSecure(role: role, subrole: subrole, roleDescription: AXRead.string(values[7]))
    // Title, description, placeholder and help: the first that says anything is the label; the rest are checked
    // for risky words too.
    var texts = values[2...5].compactMap { AXRead.string($0) }.filter {
      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    if role == "AXStaticText", !secure, let value = AXRead.string(AXRead.copy(element, kAXValueAttribute)) {
      texts.append(String(value.prefix(200)))
    }
    let label = texts.first
    return TargetFacts(
      bundleID: app?.bundleID, appName: app?.name, role: role, subrole: subrole, label: label,
      identifier: AXRead.string(values[6]), extraLabels: Array(texts.dropFirst()), isSecure: secure,
      isOwnApp: app?.pid == Apps.ownPID)
  }

  /// Facts about the element and the control it sits in: the nearest actionable ancestor, up to five levels up,
  /// with the names of everything in between.
  static func readActionable(_ element: AXUIElement, app: AppInfo?) -> TargetFacts {
    var facts = read(element, app: app)
    guard !actionable.contains(facts.role ?? "") else { return facts }
    var names = facts.names
    let own = names.count
    var current = element
    for _ in 0..<5 {
      guard let parent = AXRead.element(current, kAXParentAttribute) else { break }
      let above = read(parent, app: app)
      if actionable.contains(above.role ?? "") {
        var found = above
        found.extraLabels += names
        found.isSecure = found.isSecure || facts.isSecure
        return found
      }
      names += above.names
      current = parent
    }
    facts.extraLabels += names[own...]
    return facts
  }

  /// Facts about the app alone, when no element could be found.
  static func app(_ app: AppInfo?) -> TargetFacts {
    TargetFacts(bundleID: app?.bundleID, appName: app?.name, isOwnApp: app?.pid == Apps.ownPID)
  }

  /// The label of the focused window's default button, which Return presses.
  static func defaultButton(_ app: AXUIElement) -> String? {
    guard let window = AXRead.element(app, kAXFocusedWindowAttribute),
      let button = AXRead.element(window, kAXDefaultButtonAttribute)
    else { return nil }
    let values = AXRead.multiple(button, [kAXTitleAttribute, kAXDescriptionAttribute])
    return AXRead.string(values[0]) ?? AXRead.string(values[1])
  }
}

extension Hands {
  /// Roles a click sets off, such as buttons, links and menu items. A click on anything else is checked against
  /// the nearest of these above it.
  public static var controlRoles: Set<String> { AXFacts.actionable }
}

/// Which app's window is on top at a point, from the window server: what a click there would really land on.
public enum WindowOwner {
  /// The layer the window server draws the pointer in. The pointer is a window of its own there, above every
  /// other, so it is under whatever point the pointer rests on; a click never lands on it.
  static let pointerLayer = Int(CGWindowLevelForKey(.cursorWindow))

  /// The owner of the frontmost window under `point` (Quartz), skipping Sosia's own click-through overlay, the
  /// pointer, and windows that can't be seen.
  public static func at(_ point: CGPoint) -> AppInfo? {
    guard
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]]
    else { return nil }
    return frontmost(in: windows, at: point, own: Apps.ownPID).flatMap { Apps.info(pid: $0) }
  }

  /// The pid owning the frontmost window in `windows` (the window server's list, front to back) that a click at
  /// `point` would land on.
  static func frontmost(in windows: [[String: Any]], at point: CGPoint, own: pid_t) -> pid_t? {
    top(in: windows, at: point, own: own)?.pid
  }

  /// The same window's owner and its frame (Quartz).
  public static func window(at point: CGPoint) -> (app: AppInfo, frame: CGRect)? {
    guard
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]], let top = top(in: windows, at: point, own: Apps.ownPID),
      let app = Apps.info(pid: top.pid)
    else { return nil }
    return (app, top.frame)
  }

  private static func top(in windows: [[String: Any]], at point: CGPoint, own: pid_t) -> (pid: pid_t, frame: CGRect)? {
    for window in windows {
      guard let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != own,
        let layer = window[kCGWindowLayer as String] as? Int, layer >= 0, layer < pointerLayer,
        (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let bounds = window[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point)
      else { continue }
      return (pid, rect)
    }
    return nil
  }
}

extension Hands {
  /// The snapshot element `id`, its app, and its frame now (Quartz).
  public func facts(of id: ElementID) async throws(HandsError) -> (facts: TargetFacts, app: AppInfo, frame: CGRect?) {
    try await ax.run { service throws(HandsError) in
      let entry: AXService.Entry
      do throws(AXFailure) { entry = try service.entry(id) } catch { throw .ax(error) }
      var facts = AXFacts.read(entry.element, app: entry.app)
      if facts.label == nil { facts.label = entry.node.label }
      facts.isSecure = facts.isSecure || entry.node.isSecure
      facts.defaultButtonLabel = AXFacts.defaultButton(AXRead.app(entry.app.pid))
      return (facts, entry.app, AXRead.frame(entry.element) ?? entry.node.frame)
    }
  }

  /// The focused element of `app`: what typing and keys would go to.
  public func focusedFacts(in app: AppInfo) async -> TargetFacts {
    await ax.run { _ in
      let appElement = AXRead.app(app.pid)
      var facts =
        AXRead.element(appElement, kAXFocusedUIElementAttribute).map { AXFacts.read($0, app: app) }
        ?? AXFacts.app(app)
      facts.defaultButtonLabel = AXFacts.defaultButton(appElement)
      return facts
    }
  }

  /// Where that is (Quartz). Nil when nothing has the keyboard, or it has no place.
  public func focusedFrame(in app: AppInfo) async -> CGRect? {
    await ax.run { _ in
      AXRead.element(AXRead.app(app.pid), kAXFocusedUIElementAttribute).flatMap(AXRead.frame).flatMap {
        $0.isEmpty ? nil : $0
      }
    }
  }

  /// The control under `point` (Quartz) and its app: what a click there would hit. When accessibility can't say
  /// (canvas apps, or the hit lands on Sosia's own overlay), the app is the owner of the window there, so the
  /// excluded-app rule still holds; only the model's own confirm and the provenance rule then protect (research
  /// §7.2).
  public func facts(at point: CGPoint) async -> (facts: TargetFacts, app: AppInfo?) {
    await ax.run { _ in
      var hit: AXUIElement?
      let error = AXUIElementCopyElementAtPosition(AXRead.systemWide(), Float(point.x), Float(point.y), &hit)
      if error == .success, let hit, let pid = AXRead.pid(hit), pid != Apps.ownPID {
        let app = Apps.info(pid: pid)
        var facts = AXFacts.readActionable(hit, app: app)
        if let app { facts.defaultButtonLabel = AXFacts.defaultButton(AXRead.app(app.pid)) }
        return (facts, app)
      }
      let owner = WindowOwner.at(point)
      return (AXFacts.app(owner), owner)
    }
  }
}

extension Hands {
  /// The frame (Quartz) of the window Sosia would look at or act in for `app`; nil when it has none.
  public func windowFrame(of app: AppInfo) async -> CGRect? {
    await ax.run { _ in AXRead.window(of: AXRead.app(app.pid)).flatMap(AXRead.frame) }
  }

  /// Moves `app`'s window to the frame `place` gives for where it is now (plan 28), waiting up to 3 s for a window
  /// to appear after a launch. Stop and the owner's input end it at once, as they end any step. Returns the
  /// window's frame after the move, or nil when there was no window or it wouldn't move.
  public func placeWindow(of app: AppInfo, _ place: @escaping @Sendable (CGRect) -> CGRect) async throws(HandsError)
    -> CGRect?
  {
    try await run { check in
      let deadline = ContinuousClock.now + .seconds(3)
      while await windowFrame(of: app) == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(150))
        try check()
      }
      try check()
      return await ax.run { _ in
        guard let window = AXRead.window(of: AXRead.app(app.pid)), let now = AXRead.frame(window) else {
          return nil
        }
        let target = place(now)
        guard target != now else { return now }
        var origin = target.origin
        var size = target.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else {
          return nil
        }
        // Position first so the new size fits on the new screen, then the position again: a window can refuse a
        // place that its old size would push off the screen.
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        return AXRead.frame(window)
      }
    }
  }
}

/// What names the things a step touches, beyond its control's own labels (plan 68).
public struct Surroundings: Sendable, Equatable {
  public var texts: [String] = []
  /// The time or the count ran out first, so something may be missing.
  public var isCut = false

  public init() {}
}

extension Hands {
  /// The window's title and document in `app`, the rows selected in the focused list, and the texts in and around the
  /// control `id` and the ones at `points`. Read only to look for the owner's "never" words, before each step, so it has
  /// a limit in time and in how much it reads.
  public func surroundings(of id: ElementID?, at points: [CGPoint], in app: AppInfo?) async -> Surroundings {
    await ax.run { service in
      var reader = SurroundingsReader()
      if let app { reader.app(app.pid) }
      if let id, let element = try? service.entry(id).element { reader.control(element) }
      for point in points {
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(AXRead.systemWide(), Float(point.x), Float(point.y), &hit) == .success,
          let hit
        {
          reader.control(hit)
        }
      }
      return reader.found
    }
  }
}

/// Reads elements' texts until its time or its count runs out. Lives inside one `AXService.run`.
private struct SurroundingsReader {
  private(set) var found = Surroundings()
  private let end = ContinuousClock.now + .milliseconds(400)
  private var left = 400

  /// Counts one element; false once there is no room for it.
  private mutating func take() -> Bool {
    guard left > 0, ContinuousClock.now < end else {
      found.isCut = true
      return false
    }
    left -= 1
    return true
  }

  mutating func app(_ pid: pid_t) {
    let application = AXRead.app(pid)
    if let window = AXRead.element(application, kAXFocusedWindowAttribute) ?? AXRead.window(of: application) {
      own(window)
      if let document = AXRead.string(AXRead.copy(window, kAXDocumentAttribute)) {
        found.texts.append(document.removingPercentEncoding ?? document)
      }
    }
    guard let focused = AXRead.element(application, kAXFocusedUIElementAttribute) else { return }
    own(focused)
    // One more than there is room for, so a longer selection shows as cut.
    for list in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute, kAXSelectedCellsAttribute] {
      let rows = AXRead.elements(focused, list, limit: left + 1)
      for row in rows { all(in: row) }
      if !rows.isEmpty { break }
    }
  }

  /// The control, what is in it, and the row or item it is in.
  mutating func control(_ element: AXUIElement) {
    all(in: element)
    var above = element
    for _ in 0..<4 {
      guard let parent = AXRead.element(above, kAXParentAttribute),
        let role = AXRead.string(AXRead.copy(parent, kAXRoleAttribute)),
        !["AXWindow", "AXTable", "AXOutline", "AXList", "AXBrowser", "AXWebArea"].contains(role)
      else { return }
      if role == "AXRow" || role == "AXCell" { all(in: parent) } else { own(parent) }
      above = parent
    }
  }

  /// An element's label and, when it is short, its value: a file's name in Finder is one. Never a password field's.
  private mutating func own(_ element: AXUIElement) {
    guard take() else { return }
    let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXRoleAttribute, kAXSubroleAttribute]
    let values = AXRead.multiple(element, names)
    let secure = AXRead.isSecure(role: AXRead.string(values[3]), subrole: AXRead.string(values[4]))
    found.texts += values[..<(secure ? 2 : 3)].compactMap { AXRead.string($0) }.filter {
      !$0.isEmpty && $0.count <= 200
    }
  }

  /// The same for it and what is in it: three levels down, 30 things at most. A row's name is near its top.
  private mutating func all(in element: AXUIElement) {
    var (level, room) = ([element], 30)
    for _ in 0..<4 where !level.isEmpty && room > 0 {
      level = Array(level.prefix(room))
      room -= level.count
      for one in level { own(one) }
      guard !found.isCut else { return }
      level = level.flatMap { AXRead.elements($0, kAXChildrenAttribute, limit: 12) }
    }
  }
}
