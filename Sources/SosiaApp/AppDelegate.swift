import AppKit
import Overlay

/// The menu-bar shell: status item, wake shortcut, stop keys and the overlay.
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let wakeHotKeyID: UInt32 = 1

  private let settingsStore = SettingsStore()
  private let session = Session()
  private let overlay = Overlay()
  private var statusItem: NSStatusItem?
  private var wakeItem: NSMenuItem?
  /// The wake shortcut as shown in the menu: nil when it is not registered or the system takes it first.
  private var workingShortcut: KeyCombo?
  private lazy var stopKeys = StopKeys { [weak self] in self?.session.sleep() }
  /// Debug builds only: wake at launch, so scripts can check the overlay without pressing keys.
  private let wakeOnLaunch: Bool

  init(wakeOnLaunch: Bool = false) {
    self.wakeOnLaunch = wakeOnLaunch
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    buildStatusItem()
    overlay.onStop = { [weak self] in self?.session.sleep() }
    session.onChange = { [weak self] state in self?.sessionChanged(state) }
    registerWakeShortcut()
    updateWakeTitle()
    let statusWindow = statusItem?.button?.window?.windowNumber ?? -1
    Log.app.info("ready; status item window \(statusWindow, privacy: .public)")
    if wakeOnLaunch { session.wake() }
  }

  private func buildStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Sosia")
    let menu = NSMenu()
    let wake = NSMenuItem(title: "Wake", action: #selector(toggleFromMenu), keyEquivalent: "")
    wake.target = self
    menu.addItem(wake)
    let settings = NSMenuItem(title: "Settings…", action: nil, keyEquivalent: ",")
    settings.isEnabled = false  // Plan 05 onwards.
    menu.addItem(settings)
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Sosia", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.menu = menu
    statusItem = item
    wakeItem = wake
  }

  /// ⌃Space toggles: it wakes Sosia, and pressed again while awake it sleeps, like Stop.
  private func registerWakeShortcut() {
    let combo = settingsStore.settings.wakeShortcut
    do {
      try HotKeyCenter.shared.register(combo, id: Self.wakeHotKeyID) { [weak self] in self?.session.toggle() }
    } catch {
      Log.keys.error("could not register the wake shortcut: \(String(describing: error), privacy: .public)")
      workingShortcut = nil
      return
    }
    switch SystemShortcuts.inputSourceShortcutClashes(with: combo) {
    case true?:
      Log.keys.warning("the system's input-source shortcut also uses the wake shortcut and takes it first")
      workingShortcut = nil
    case nil:
      Log.keys.info("the system's input-source shortcut is not recorded; it may take the wake shortcut")
      workingShortcut = combo
    case false?:
      workingShortcut = combo
    }
  }

  @objc private func toggleFromMenu() {
    session.toggle()
  }

  private func updateWakeTitle() {
    let verb = session.state == .awake ? "Sleep" : "Wake"
    wakeItem?.title = workingShortcut.map { "\(verb) (\($0.display))" } ?? verb
  }

  private func sessionChanged(_ state: SessionState) {
    switch state {
    case .awake:
      // No screen to show the island (and its Stop) on: don't stay awake without a visible Stop (SPEC §10).
      guard overlay.wake() else {
        session.sleep()
        return
      }
      stopKeys.arm()
    case .asleep:
      stopKeys.disarm()
      overlay.sleep()
    }
    updateWakeTitle()
    Log.app.info("session \(String(describing: state), privacy: .public)")
  }
}
