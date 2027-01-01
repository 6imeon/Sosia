import AXKit
import ApplicationServices
import Foundation

public enum SnapshotError: Error, Sendable, Equatable {
  case notTrusted
  case noWindow
  case notFound(String)
  case excluded
  case failed(AXFailure)

  public var words: String {
    switch self {
    case .notTrusted: "not_trusted: Sosia doesn't have Accessibility permission yet"
    case .noWindow: "no_window: the app has no window open"
    case .notFound(let what): "not_found: \(what)"
    case .excluded: "excluded: Sosia doesn't look at this app"
    case .failed(let failure): failure.words
    }
  }
}

/// Takes accessibility snapshots (SPEC §8.1.1). All the reading happens on `AXService`'s queue, and the elements
/// are kept there under their ids for Hands.
public struct Snapshotter: Sendable {
  public let ax: AXService
  public var limits: SnapshotLimits
  /// Whether the safety rules would ask before pressing the node: shown as `risk`.
  public var isRisky: @Sendable (UINode, AppInfo) -> Bool
  /// Apps never read.
  public var excluded: @Sendable () -> Set<String>
  /// Whether a thin Chromium or Electron tree may be switched on (research §1.5). `restoreTrees()` puts it back.
  public var enablesTrees = true
  private let enabler: TreeEnabler

  public init(
    ax: AXService, limits: SnapshotLimits = SnapshotLimits(),
    isRisky: @escaping @Sendable (UINode, AppInfo) -> Bool = { _, _ in false },
    excluded: @escaping @Sendable () -> Set<String> = { [] }
  ) {
    self.ax = ax
    self.limits = limits
    self.isRisky = isRisky
    self.excluded = excluded
    self.enabler = TreeEnabler()
  }

  public func snapshot(of app: AppInfo, scope: SnapshotScope = .window) async throws(SnapshotError) -> UISnapshot {
    // The exclusion list first: an excluded app is refused the same way with or without Accessibility.
    if let bundle = app.bundleID, excluded().contains(bundle) { throw .excluded }
    guard AXIsProcessTrusted() else { throw .notTrusted }
    let result = await ax.run { service in
      Result { () throws(SnapshotError) -> UISnapshot in try take(app: app, scope: scope, service: service) }
    }
    return try result.get()
  }

  /// The app's window as it is now, for Sosia's own check before it sends a message (plan 80). It keeps no ids, so it
  /// can't push out the ones the model is using, and reads longer texts than the model is shown. Nil when it can't be
  /// read.
  public func peek(at app: AppInfo) async -> UISnapshot? {
    if let bundle = app.bundleID, excluded().contains(bundle) { return nil }
    guard AXIsProcessTrusted() else { return nil }
    var looker = self
    looker.limits.text = 2_000
    looker.limits.staticText = 2_000
    looker.limits.lines = 800
    // The newest message is the last of a chat's children.
    looker.limits.children = 500
    return await ax.run { [looker] service in
      try? looker.walk(
        app: app, appElement: AXRead.app(app.pid), scope: .window, service: service, start: .now, keepsIDs: false)
    }
  }

  /// Whether the window `look` was taken in is still its app's window in use (plan 118). It is told by the window itself, as a
  /// title changes with what is in it. False when that can't be said.
  public func isInUse(windowOf look: UISnapshot) async -> Bool {
    guard AXIsProcessTrusted(), let first = look.nodes.first?.id else { return false }
    return await ax.run { service in
      guard let element = try? service.entry(first).element, let now = AXRead.window(of: AXRead.app(look.app.pid))
      else { return false }
      return CFEqual(AXRead.element(element, kAXWindowAttribute) ?? element, now)
    }
  }

  /// The last words in `app`'s web page that `matches` takes, such as a label in its bottom bar. It starts from the page and
  /// from its end, so a browser full of tabs can't use up the time first, as it can for a look (plan 100). Keeps no ids.
  public func lastInPage(of app: AppInfo, where matches: @escaping @Sendable (String) -> Bool) async -> String? {
    if let bundle = app.bundleID, excluded().contains(bundle) { return nil }
    guard AXIsProcessTrusted() else { return nil }
    return await ax.run { _ in
      let element = AXRead.app(app.pid)
      let search = PageSearch(source: AXNodeSource())
      guard let page = Self.page(around: element) ?? AXRead.window(of: element).flatMap(search.page) else { return nil }
      return search.last(in: page, where: matches)
    }
  }

  /// The page the keyboard is in, found by going up from there. The outermost: a page may hold others.
  private static func page(around app: AXUIElement) -> AXUIElement? {
    var here = AXRead.element(app, kAXFocusedUIElementAttribute)
    var page: AXUIElement?
    for _ in 0..<60 {
      guard let now = here else { break }
      if AXRead.string(AXRead.copy(now, kAXRoleAttribute)) == PageSearch<AXNodeSource>.page { page = now }
      here = AXRead.element(now, kAXParentAttribute)
    }
    return page
  }

  /// Switches on a thin app's tree ahead of the snapshot, while the user is still talking (docs/plan/08-feel.md).
  /// It reads nothing and keeps no ids, so it can't push out the snapshot the model is acting on. It does set the
  /// app's tree switch, as a snapshot would. `isAwake` is asked on the accessibility queue, so a warm that lands
  /// after Sosia has slept does nothing.
  public func warm(_ app: AppInfo, isAwake: @escaping @Sendable () -> Bool) async {
    guard enablesTrees, AXIsProcessTrusted() else { return }
    if let bundle = app.bundleID, excluded().contains(bundle) { return }
    let enabler = enabler
    await ax.run { _ in
      guard isAwake() else { return }
      enabler.enable(app: app, element: AXRead.app(app.pid))
    }
  }

  /// Puts every Chromium app's tree switch back. Called when Sosia sleeps.
  public func restoreTrees() async {
    let enabler = enabler
    await ax.run { _ in enabler.restoreAll() }
  }

  // MARK: - On the accessibility queue

  /// How long a tree takes to fill in after its switch is set.
  static let treeSettle = Duration.milliseconds(300)

  private func take(app: AppInfo, scope: SnapshotScope, service: isolated AXService) throws(SnapshotError)
    -> UISnapshot
  {
    let start = ContinuousClock.now
    let appElement = AXRead.app(app.pid)
    var snapshot = try walk(app: app, appElement: appElement, scope: scope, service: service, start: start)
    // Electron and Chromium apps show almost nothing until asked (research §1.5). The switch may have been set
    // already, by a warm while the user talked: then only what is left of the wait remains.
    if enablesTrees, snapshot.seen < 8 {
      enabler.enable(app: app, element: appElement)
      if let wait = enabler.stillFilling(pid: app.pid, settle: Self.treeSettle) {
        Thread.sleep(forTimeInterval: wait.seconds)
        // The first walk's ids go, so the second doesn't push out the snapshot the model is acting on.
        service.discardLatest()
        snapshot = try walk(app: app, appElement: appElement, scope: scope, service: service, start: start)
      }
    }
    return snapshot
  }

  private func walk(
    app: AppInfo, appElement: AXUIElement, scope: SnapshotScope, service: isolated AXService,
    start: ContinuousClock.Instant, keepsIDs: Bool = true
  ) throws(SnapshotError) -> UISnapshot {
    let displays = Displays.current()
    guard let primary = displays.first else { throw .noWindow }
    var limits = limits
    var root: AXUIElement
    var clip: CGRect?
    var keepWindowButtons = false
    switch scope {
    case .window:
      guard let window = AXRead.window(of: appElement) else {
        if AXRead.copy(appElement, kAXRoleAttribute) == nil, !AXIsProcessTrusted() { throw .notTrusted }
        throw .noWindow
      }
      root = window
      clip = AXRead.frame(window)
    case .focused:
      guard let focused = AXRead.element(appElement, kAXFocusedUIElementAttribute) else {
        throw .notFound("nothing has focus in \(app.name)")
      }
      root = focused
      clip = AXRead.window(of: appElement).flatMap(AXRead.frame)
    case .menubar(let path):
      guard let bar = AXRead.element(appElement, kAXMenuBarAttribute) else { throw .notFound("no menu bar") }
      root = bar
      if path.isEmpty {
        limits.depth = 1
      } else {
        guard let menu = Self.menu(at: path, in: bar) else {
          throw .notFound("no menu \(path.joined(separator: " → "))")
        }
        root = menu
        limits.depth = 2
      }
    case .app:
      root = appElement
      keepWindowButtons = true
      limits.lines = min(limits.lines, 300)
    case .element(let id):
      do {
        root = try service.entry(id).element
      } catch {
        throw .failed(error)
      }
      clip = AXRead.window(of: appElement).flatMap(AXRead.frame)
    }
    let display = Geometry.display(for: clip ?? AXRead.frame(root) ?? primary.frame, in: displays) ?? primary
    let screenClip = clip.map { $0.intersection(display.frame) }
    var walker = SnapshotWalker(source: AXNodeSource(), firstID: service.nextID(), clip: screenClip)
    walker.limits = limits
    walker.keepWindowButtons = keepWindowButtons
    let isRisky = isRisky
    walker.isRisky = { isRisky($0, app) }
    let result = walker.walk(root)
    let nodes =
      keepsIDs
      ? service.keep(Array(zip(result.elements, result.nodes)).map { (element: $0.0, node: $0.1) }, app: app)
      : result.nodes
    return UISnapshot(
      app: app, display: display, scope: scope, nodes: nodes, seen: result.seen, partial: result.partial,
      cut: result.cut, hasUnread: result.hasUnread, elapsed: .now - start)
  }

  /// The menu under a path of titles, such as ["File", "Open Recent"]. Case is ignored.
  static func menu(at path: [String], in bar: AXUIElement) -> AXUIElement? {
    var item: AXUIElement? = nil
    var container = bar
    for title in path {
      let items = AXRead.elements(container, kAXChildrenAttribute, limit: 200)
      guard
        let found = items.first(where: {
          AXRead.string(AXRead.copy($0, kAXTitleAttribute))?.compare(title, options: .caseInsensitive) == .orderedSame
        })
      else { return nil }
      item = found
      guard let menu = AXRead.elements(found, kAXChildrenAttribute, limit: 1).first else { return found }
      container = menu
    }
    return item.map { _ in container }
  }
}
