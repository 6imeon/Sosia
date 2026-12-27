import AppKit

extension NSWindow {
  /// Puts one of Sosia's own windows in front of whatever the owner is in, on the desktop they are on, even over a full-screen
  /// app. Sosia has no Dock icon and mostly works behind another app, and macOS ignores `activate()` from an app that isn't in
  /// use, so the window would open behind.
  func comeForward() {
    collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
    if isMiniaturized { deminiaturize(nil) }
    NSApp.activate()
    makeKeyAndOrderFront(nil)
    // Not in a field, which AppKit would pick: nothing is being typed yet.
    makeFirstResponder(nil)
    // This needs no leave: in front, if not yet with the keyboard.
    orderFrontRegardless()
    let app = Bundle.main.bundleURL
    guard app.pathExtension == "app" else { return }
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(120))
      guard !NSApp.isActive, self?.isVisible == true else { return }
      // Launch Services isn't held back as `activate()` is (`AppLauncher`).
      _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
  }
}
