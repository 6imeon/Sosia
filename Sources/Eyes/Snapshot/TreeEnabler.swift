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

  private struct State {
    var tried: Set<pid_t> = []
    var chromium: Set<pid_t> = []
  }

  private let state = Mutex(State())

  /// Sets the app's switch, once per process. Returns true when it set one, so the caller walks again.
  func enable(app: AppInfo, element: AXUIElement) -> Bool {
    let first = state.withLock { $0.tried.insert(app.pid).inserted }
    guard first else { return false }
    if let bundle = app.bundleID, Self.chromium.contains(bundle) {
      guard AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) == .success
      else { return false }
      state.withLock { _ = $0.chromium.insert(app.pid) }
      return true
    }
    if Self.isElectron(pid: app.pid) {
      return AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
    }
    return false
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
