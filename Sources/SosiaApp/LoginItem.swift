import ServiceManagement
import os

/// Whether Sosia starts at login, as the system reports it (docs/research/finish.md §4).
nonisolated enum LoginItemState: Equatable, Sendable {
  case on
  /// Registered, but the owner must allow it in System Settings, Login Items.
  case needsApproval
  case off
}

/// Starting at login. A protocol, so the settings window is tested without touching the real login items.
protocol LoginItem {
  var state: LoginItemState { get }
  func set(_ on: Bool) throws
  func openSystemSettings()
}

/// The real one: Sosia itself, through `SMAppService.mainApp`.
struct MainAppLoginItem: LoginItem {
  private static let log = Logger(subsystem: "app.sosia", category: "login-item")

  var state: LoginItemState {
    switch SMAppService.mainApp.status {
    case .enabled: .on
    case .requiresApproval: .needsApproval
    default: .off
    }
  }

  func set(_ on: Bool) throws {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    } catch {
      Self.log.error("changing the login item failed: \(String(describing: error), privacy: .public)")
      throw error
    }
  }

  func openSystemSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
