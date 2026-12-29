import AXKit
import AppKit
import ApplicationServices
import Synchronization

/// Turns on the accessibility tree of apps that hide it until asked (docs/research/eyes-hands-safety.md §1.5).
///
/// - Electron: `AXManualAccessibility = true` on the app element, Electron's documented switch.
/// - Chromium: `AXEnhancedUserInterface = true`. Undocumented, and it can break window animations, so it is set
///   only while Sosia is awake, and put back by `restoreAll` when it sleeps.
///
/// Its methods make accessibility calls: use them only on `AXService`'s queue.
final class TreeEnabler: Sendable {
  static let chromium: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.brave.Browser", "com.microsoft.edgemac",
    "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.spotify.client",
  ]

  /// An app that shows almost nothing until its switch is set.
  static func isThin(_ app: AppInfo) -> Bool {
    app.bundleID.map(chromium.contains) == true || isElectron(pid: app.pid)
  }

  private struct State {
    var tried: Set<pid_t> = []
    var chromium: Set<pid_t> = []
    /// When each app's switch was set: its tree takes a moment to fill in after.
    var switchedOn: [pid_t: ContinuousClock.Instant] = [:]
  }

  private let state = Mutex(State())

  /// Sets the app's switch, once per process. Returns true when it set one.
  @discardableResult
  func enable(app: AppInfo, element: AXUIElement) -> Bool {
    let first = state.withLock { $0.tried.insert(app.pid).inserted }
    guard first else { return false }
    var set = false
    if let bundle = app.bundleID, Self.chromium.contains(bundle) {
      set = AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) == .success
      if set { state.withLock { _ = $0.chromium.insert(app.pid) } }
    } else if Self.isElectron(pid: app.pid) {
      set = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
    }
    if set { switchedOn(pid: app.pid) }
    return set
  }

  /// Notes that the app's switch was set at `time`.
  func switchedOn(pid: pid_t, at time: ContinuousClock.Instant = .now) {
    state.withLock { $0.switchedOn[pid] = time }
  }

  /// How much longer the app's tree needs after its switch was set, or nil if it was never set or has had
  /// `settle` already: then a thin tree is all there is.
  func stillFilling(pid: pid_t, settle: Duration) -> Duration? {
    guard let at = state.withLock({ $0.switchedOn[pid] }) else { return nil }
    let left = at + settle - .now
    return left > .zero ? left : nil
  }

  func restoreAll() {
    let pids = state.withLock { state in
      defer { state = State() }
      return state.chromium
    }
    for pid in pids {
      AXUIElementSetAttributeValue(AXRead.app(pid), "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
    }
  }

  static func isElectron(pid: pid_t) -> Bool {
    guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return false }
    let framework = url.appending(path: "Contents/Frameworks/Electron Framework.framework")
    return FileManager.default.fileExists(atPath: framework.path)
  }
}
