import AVFoundation
import AppKit
import ApplicationServices
import CoreGraphics

/// The permissions Sosia needs (SPEC §11). Checks never prompt; `request` asks for one at a time.
enum PermissionKind: String, Codable, CaseIterable, Sendable {
  case microphone
  case screenRecording
  case accessibility
  /// For the listen-only tap that notices your own mouse and keyboard while Sosia acts (plan 06).
  case inputMonitoring

  /// One line of why, shown before the system prompt.
  var reason: String {
    switch self {
    case .microphone: "Sosia listens only while it is awake, after you press the shortcut."
    case .screenRecording: "Sosia looks at the screen so it can see what you are asking about."
    case .accessibility: "Sosia reads and presses buttons in apps for you, and notices Esc twice to stop."
    case .inputMonitoring: "Sosia notices when you use the mouse or keyboard, so it stops and lets you take over."
    }
  }

  /// The System Settings pane for this permission.
  var settingsURL: URL? {
    let anchor =
      switch self {
      case .microphone: "Privacy_Microphone"
      case .screenRecording: "Privacy_ScreenCapture"
      case .accessibility: "Privacy_Accessibility"
      case .inputMonitoring: "Privacy_ListenEvent"
      }
    return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
  }
}

enum PermissionState: String, Codable, Sendable {
  case granted
  case denied
  case notDetermined
  /// The API can say "granted" or "not granted" but not whether it was asked.
  case notGranted
}

enum Permissions {
  /// Checks without prompting.
  static func check(_ kind: PermissionKind) -> PermissionState {
    switch kind {
    case .microphone:
      switch AVCaptureDevice.authorizationStatus(for: .audio) {
      case .authorized: .granted
      case .denied, .restricted: .denied
      case .notDetermined: .notDetermined
      @unknown default: .notGranted
      }
    case .screenRecording: CGPreflightScreenCaptureAccess() ? .granted : .notGranted
    case .accessibility: AXIsProcessTrusted() ? .granted : .notGranted
    case .inputMonitoring: CGPreflightListenEventAccess() ? .granted : .notGranted
    }
  }

  /// Asks for one permission. Returns the state after asking. Screen Recording and Accessibility answer later,
  /// through System Settings; poll `check` for those.
  @MainActor
  static func request(_ kind: PermissionKind) async -> PermissionState {
    Log.permissions.info("asking for \(kind.rawValue, privacy: .public)")
    switch kind {
    case .microphone:
      _ = await AVCaptureDevice.requestAccess(for: .audio)
    case .screenRecording:
      _ = CGRequestScreenCaptureAccess()
    case .accessibility:
      let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    case .inputMonitoring:
      _ = CGRequestListenEventAccess()
    }
    return check(kind)
  }

  /// Asks macOS first, because System Settings lists Sosia only once it has asked. Opens the pane if that
  /// didn't grant it.
  @MainActor
  static func allow(_ kind: PermissionKind) async {
    if await request(kind) == .granted { return }
    openSettings(for: kind)
  }

  @MainActor
  static func openSettings(for kind: PermissionKind) {
    if let url = kind.settingsURL { NSWorkspace.shared.open(url) }
  }

  static func report() -> [PermissionKind: PermissionState] {
    Dictionary(uniqueKeysWithValues: PermissionKind.allCases.map { ($0, check($0)) })
  }
}
