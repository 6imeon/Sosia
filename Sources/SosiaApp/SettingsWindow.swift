import AppKit
import Observation
import SwiftUI

/// What the settings window edits (plan 09): which brain, the Claude API key and fast mode. Each change is saved at
/// once and applies from the next wake.
@Observable
final class SettingsModel {
  private let store: SettingsStore
  private let keys: APIKeyStore
  /// Told after each saved change, so the next wake makes the brain the settings now choose.
  private let changed: () -> Void

  var brain: BrainChoice {
    didSet {
      store.settings.brain = brain
      changed()
    }
  }

  var fast: Bool {
    didSet {
      store.settings.fast = fast
      changed()
    }
  }

  /// What the user is typing or pasting. Cleared as soon as it is saved.
  var keyField = ""
  private(set) var hasKey: Bool
  private(set) var message: String?

  init(store: SettingsStore, keys: APIKeyStore = .standard, changed: @escaping () -> Void = {}) {
    self.store = store
    self.keys = keys
    self.changed = changed
    let settings = store.settings
    brain = settings.brain
    fast = settings.fast
    hasKey = keys.hasKey
  }

  func saveKey() {
    defer { keyField = "" }
    guard APIKeyStore.cleaned(keyField) != nil else {
      message = "That doesn't look like an API key."
      return
    }
    do {
      try keys.save(keyField)
      hasKey = true
      message = "The key is saved in your Keychain."
    } catch {
      message = "The key couldn't be saved in the Keychain (error \(error.status))."
    }
  }

  func removeKey() {
    do {
      try keys.remove()
      hasKey = false
      message = "The key is removed."
    } catch {
      message = "The key couldn't be removed from the Keychain (error \(error.status))."
    }
  }
}

struct SettingsView: View {
  @Bindable var model: SettingsModel

  var body: some View {
    Form {
      Picker("Claude", selection: $model.brain) {
        Text("Claude Code, on your Max plan").tag(BrainChoice.claudeCode)
        Text("Claude API, with a key").tag(BrainChoice.claudeAPI)
      }
      .pickerStyle(.radioGroup)

      Section("Claude API") {
        if model.hasKey {
          HStack {
            Text("A key is saved.")
            Spacer()
            Button("Remove", role: .destructive) { model.removeKey() }
          }
        } else {
          SecureField("API key", text: $model.keyField)
            .onSubmit { model.saveKey() }
          Button("Save key") { model.saveKey() }
            .disabled(model.keyField.isEmpty)
        }
        Toggle("Fast mode: quicker replies at twice the price", isOn: $model.fast)
      }

      if let message = model.message {
        Text(message).foregroundStyle(.secondary)
      }
      Text("Changes apply from the next wake.")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .formStyle(.grouped)
    .frame(width: 440)
  }
}

/// The one settings window, made when first opened.
final class SettingsWindow {
  private let store: SettingsStore
  private let changed: () -> Void
  private var window: NSWindow?

  init(store: SettingsStore, changed: @escaping () -> Void) {
    self.store = store
    self.changed = changed
  }

  func show() {
    let window = self.window ?? make()
    self.window = window
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  private func make() -> NSWindow {
    let window = NSWindow(
      contentViewController: NSHostingController(
        rootView: SettingsView(model: SettingsModel(store: store, changed: changed))))
    window.title = "Sosia Settings"
    window.styleMask = [.titled, .closable]
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}
