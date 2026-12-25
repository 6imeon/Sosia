import AXKit
import AppKit
import Synchronization

/// Opening apps and links (docs/research/eyes-hands-safety.md §8). Through Launch Services, which isn't held back by
/// the cooperative activation rules that make a background agent's `activate()` fail silently.
public final class AppLauncher: Sendable {
  static let folders = [
    "/Applications", "/System/Applications", "/System/Applications/Utilities",
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
    FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications").path,
  ]

  private let index = Mutex<[String: URL]?>(nil)

  public init() {}

  /// Finds an app by bundle id or name: running apps first, then the installed ones. Case and accents are ignored.
  /// A name that only starts an app's name picks the shortest such app ("Pages" over "Pages Helper").
  public func find(_ name: String) -> URL? {
    let key = Self.key(name)
    guard !key.isEmpty else { return nil }
    if name.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
    if let running = Apps.running(named: name),
      let url = NSRunningApplication(processIdentifier: running.pid)?.bundleURL
    {
      return url
    }
    let apps = index.withLock { cached in
      if let cached { return cached }
      let built = Self.build()
      cached = built
      return built
    }
    return apps[key] ?? Self.shortestMatch(key, in: apps)
  }

  static func shortestMatch(_ key: String, in apps: [String: URL]) -> URL? {
    apps.filter { $0.key.hasPrefix(key) }.min { ($0.key.count, $0.key) < ($1.key.count, $1.key) }?.value
  }

  /// Opens or switches to the app, then waits up to a second for it to be in front with a window. `behind`: the owner's app
  /// stays in front, and only the window is waited for.
  public func open(app url: URL, behind: Bool = false) async throws -> AppInfo {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = !behind
    let running = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    let info = Apps.info(running)
    await waitForWindow(info, inFront: !behind)
    return info
  }

  /// Puts a running app in front and doesn't wait to see it there (plan 76).
  public func giveFront(to app: AppInfo) async {
    guard let url = NSRunningApplication(processIdentifier: app.pid)?.bundleURL else { return }
    _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  /// Opens a link, in `app` if given; `behind` the owner's app, which stays in front.
  public func open(url: URL, with app: URL?, behind: Bool = false) async throws {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = !behind
    if let app {
      _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
    } else {
      _ = try await NSWorkspace.shared.open(url, configuration: configuration)
    }
  }

  /// Brings an app forward for typing or keys: Launch Services first, then the accessibility switch.
  public func bringToFront(_ app: AppInfo) async {
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid { return }
    if let url = NSRunningApplication(processIdentifier: app.pid)?.bundleURL {
      _ = try? await open(app: url)
    }
    if NSWorkspace.shared.frontmostApplication?.processIdentifier != app.pid {
      AXUIElementSetAttributeValue(AXRead.app(app.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
      try? await Task.sleep(for: .milliseconds(150))
    }
  }

  private func waitForWindow(_ app: AppInfo, inFront: Bool) async {
    for _ in 0..<20 {
      let root = AXRead.app(app.pid)
      if inFront
        ? NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid
          && AXRead.element(root, kAXFocusedWindowAttribute) != nil
        : !AXRead.elements(root, kAXWindowsAttribute, limit: 1).isEmpty
      {
        return
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  static func key(_ name: String) -> String {
    name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
  }

  static func build() -> [String: URL] {
    var apps: [String: URL] = [:]
    let manager = FileManager.default
    for folder in folders {
      guard let names = try? manager.contentsOfDirectory(atPath: folder) else { continue }
      for name in names where name.hasSuffix(".app") {
        let url = URL(fileURLWithPath: folder).appending(path: name)
        let key = Self.key(name)
        if apps[key] == nil { apps[key] = url }
      }
    }
    return apps
  }
}
