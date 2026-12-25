import AppKit
import Overlay
import SwiftUI

/// The connectors' window (plan 85), made on first use and kept.
final class ConnectorsWindow {
  let model: ConnectorsModel
  private let colour: () -> OrbColour
  private var window: NSWindow?
  private var closing: NSObjectProtocol?

  init(model: ConnectorsModel, colour: @escaping () -> OrbColour) { (self.model, self.colour) = (model, colour) }

  /// Opens at a service by name, or where it was.
  func show(_ name: String? = nil) {
    model.show(named: name)
    model.refresh()
    let window = self.window ?? Self.window(ConnectorsView(model: model, colour: colour))
    self.window = window
    closing =
      closing
      ?? NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) {
        [weak model] _ in MainActor.assumeIsolated { model?.close() }
      }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    // Not in a field, which AppKit would pick: nothing is being typed yet.
    window.makeFirstResponder(nil)
  }

  /// Signs in to one asked for in a conversation. One that gives a code needs the window, to show it.
  func connect(_ id: String) async -> ConnectEnd {
    if ConnectorsModel.showsCode(id) { show(Service.with(id)?.name) }
    return await model.connect(id: id)
  }

  /// A window with no title bar of its own: the page's light runs to the top, under the window's buttons.
  static func window(_ view: ConnectorsView) -> NSWindow {
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.title = "Sosia Connectors"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = true
    window.contentMinSize = ConnectorsView.least
    window.setContentSize(
      SettingsWindow.size(
        on: NSScreen.main?.visibleFrame.size, least: ConnectorsView.least, ideal: ConnectorsView.ideal))
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}
