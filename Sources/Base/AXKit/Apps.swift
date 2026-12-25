import AppKit

/// Finding the app to look at or act in (docs/research/eyes-hands-safety.md §1.1). Never Sosia itself.
public enum Apps {
  public static let ownPID = ProcessInfo.processInfo.processIdentifier

  public static func info(_ app: NSRunningApplication) -> AppInfo {
    AppInfo(
      pid: app.processIdentifier, bundleID: app.bundleIdentifier,
      name: app.localizedName ?? app.bundleIdentifier ?? "app \(app.processIdentifier)")
  }

  /// The front app, unless it is Sosia; then the system-wide focused application.
  public static func front() -> AppInfo? {
    if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID { return info(app) }
    guard let element = AXRead.element(AXRead.systemWide(), kAXFocusedApplicationAttribute),
      let pid = AXRead.pid(element), pid != ownPID, let app = NSRunningApplication(processIdentifier: pid)
    else { return nil }
    return info(app)
  }

  /// A running app by name (case and accents ignored) or bundle id.
  public static func running(named name: String) -> AppInfo? {
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    let apps = NSWorkspace.shared.runningApplications.filter {
      $0.activationPolicy == .regular && $0.processIdentifier != ownPID
    }
    let match =
      apps.first { $0.bundleIdentifier?.compare(name, options: .caseInsensitive) == .orderedSame }
      ?? apps.first { $0.localizedName?.compare(name, options: options) == .orderedSame }
    return match.map(info)
  }

  public static func info(pid: pid_t) -> AppInfo? {
    NSRunningApplication(processIdentifier: pid).map(info)
  }
}
