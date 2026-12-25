import AppKit
import Foundation
import Security

/// What `Sosia --diagnose` prints: enough for the agent to check the app's state without the GUI. No personal
/// data.
struct DiagnoseReport: Codable, Sendable {
  struct Screen: Codable, Sendable {
    var frame: [Double]
    var visibleFrame: [Double]
    var safeAreaTop: Double
    var scale: Double
  }

  var bundleID: String?
  var version: String?
  var build: String?
  var permissions: [String: String]
  var settings: SosiaSettings
  /// Nil when the system has no record of its input-source shortcut (see `SystemShortcuts`).
  var inputSourceShortcutClash: Bool?
  /// The designated requirement Sosia is signed with: a `cdhash` means ad hoc, and permissions reset per build.
  var signingRequirement: String?
  var screens: [Screen]

  static func current(settings: SosiaSettings) -> DiagnoseReport {
    let info = Bundle.main.infoDictionary
    let rect: (CGRect) -> [Double] = { [$0.origin.x, $0.origin.y, $0.width, $0.height].map(Double.init) }
    return DiagnoseReport(
      bundleID: Bundle.main.bundleIdentifier,
      version: info?["CFBundleShortVersionString"] as? String,
      build: info?["CFBundleVersion"] as? String,
      permissions: Dictionary(uniqueKeysWithValues: Permissions.report().map { ($0.key.rawValue, $0.value.rawValue) }),
      settings: settings,
      inputSourceShortcutClash: SystemShortcuts.inputSourceShortcutClashes(with: settings.wakeShortcut),
      signingRequirement: signingRequirement(),
      screens: NSScreen.screens.map {
        Screen(
          frame: rect($0.frame), visibleFrame: rect($0.visibleFrame), safeAreaTop: Double($0.safeAreaInsets.top),
          scale: Double($0.backingScaleFactor))
      })
  }

  static func signingRequirement() -> String? {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
    var requirement: SecRequirement?
    guard SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement
    else { return nil }
    var text: CFString?
    guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess else { return nil }
    return text as String?
  }

  func json() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }
}
