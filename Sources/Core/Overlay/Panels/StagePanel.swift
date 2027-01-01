import AppKit

/// Every panel of the overlay. Debug builds only: in tests each shows behind the wallpaper, so they can run while the owner
/// works (plan 115).
class StagePanel: NSPanel {
  #if DEBUG
    static let isBehind = {
      let process = ProcessInfo.processInfo
      return isBehind(environment: process.environment, arguments: process.arguments)
    }()

    /// Always in a test process, however it was started. `SOSIA_OVERLAY_BEHIND=0` shows the panels there, and `1` hides them
    /// anywhere else.
    static func isBehind(environment: [String: String], arguments: [String]) -> Bool {
      if let asked = environment["SOSIA_OVERLAY_BEHIND"] { return asked != "0" }
      // Both of Swift's test runners are given the bundle, and Xcode names its own in the environment.
      return environment["XCTestConfigurationFilePath"] != nil || arguments.contains { $0.contains(".xctest") }
    }

    private static let behind = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 2)

    override func orderFrontRegardless() {
      if Self.isBehind { level = Self.behind }
      super.orderFrontRegardless()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
      if Self.isBehind { orderFrontRegardless() } else { super.makeKeyAndOrderFront(sender) }
    }

    /// A panel that doesn't activate its app can still take the keyboard, so in tests none asks: the owner may be typing.
    override func makeKey() {
      if !Self.isBehind { super.makeKey() }
    }
  #endif
}
