import AXKit
import AppKit
import Brain
import Observation
import Overlay
import Safety
import Speaker
import SwiftUI

/// What the settings window edits (plans 09 and 10): which brain, model, effort, the Claude API key, fast mode,
/// voice and starting at login, with the permissions' state. Each change is saved at once. Brain changes apply
/// from the next wake, the voice from the next start of Sosia.
@Observable
final class SettingsModel {
  private let store: SettingsStore
  private let keys: APIKeyStore
  private let loginItem: any LoginItem
  private let checkPermission: (PermissionKind) -> PermissionState
  /// The wake shortcut that works now; nil when none is registered or the system takes it.
  private let shortcut: () -> KeyCombo?
  /// Whether the mute shortcut failed to register at the last wake (plan 44).
  private let muteFailed: () -> Bool
  /// Told after each saved change to the brain's settings, so the next wake makes the brain they choose.
  private let changed: () -> Void
  /// Shows or hides the transcript box and saves the choice.
  private let showTranscript: (Bool) -> Void
  /// Shows the orb in its new colour at once.
  private let showColour: (OrbColour) -> Void
  /// Hands the new approval choices to the tools at once.
  private let useApprovals: (Approvals) -> Void
  /// "Remember after sleep" or "Sleep when quiet" changed (plans 36 and 37): Talk applies them at once.
  private let useConversation: () -> Void
  /// Claude Code's hook (plan 31); nil hides its section.
  private let hookOffer: () -> HookOffer?
  /// Hands a new name or call by name to the talk loop at once (plan 35).
  private let useCalling: (Calling) -> Void
  /// The account's models on each path (plan 42).
  private let catalog: ModelCatalog
  /// Fetches Path B's model list; `true` fetches now, whenever it was last fetched.
  private let loadAPIModels: (_ force: Bool) -> Void

  // Each saves only a real change: a new brain means a cold start of Claude.
  var brain: BrainChoice {
    didSet {
      guard brain != oldValue else { return }
      saveBrain { $0.brain = brain }
      fetchAPIModels(force: true)
      fitEffort()
    }
  }

  var model: String {
    didSet {
      guard model != oldValue else { return }
      saveBrain { $0.model = model }
      fitEffort()
    }
  }

  /// A model that doesn't take the saved effort moves it to its nearest, so the window shows what is sent.
  private func fitEffort() {
    guard let known = catalog.entry(for: model, on: brain), let saved = ClaudeCli.Effort(rawValue: effort),
      let nearest = known.effort(nearest: saved), nearest != saved
    else { return }
    effort = nearest.rawValue
  }

  /// Path B's list is fetched only on Path B, with a key.
  private func fetchAPIModels(force: Bool) {
    if brain == .claudeAPI, hasKey { loadAPIModels(force) }
  }

  var effort: String {
    didSet { if effort != oldValue { saveBrain { $0.effort = effort } } }
  }

  var fast: Bool {
    didSet { if fast != oldValue { saveBrain { $0.fast = fast } } }
  }

  /// Saved now, used from the next start of Sosia: the talk loop holds its voice.
  var voice: VoiceChoice {
    didSet { if voice != oldValue { store.settings.voice = voice.rawValue } }
  }

  /// The pace at each wake; saved now, used from the next wake or sleep.
  var pace: Pace {
    didSet { if pace != oldValue { store.settings.pace = pace } }
  }

  /// How long the conversation lasts after Sosia sleeps (plan 36): saved now. Asleep, a shorter time or Off applies
  /// at once.
  var remember: RememberAfterSleep {
    didSet {
      guard remember != oldValue else { return }
      store.settings.remember = remember
      useConversation()
    }
  }

  /// How long a quiet spell lasts before Sosia sleeps by itself, or never (plan 37): saved now, and applies at once.
  var quietSleep: QuietSleep {
    didSet {
      guard quietSleep != oldValue else { return }
      store.settings.quietSleep = quietSleep
      useConversation()
    }
  }

  /// Spoken or on-screen replies at each wake. The model's `replies` tool saves it too, so `refresh` reads it again.
  var replies: ReplyMode {
    didSet { if replies != oldValue, store.settings.replies != replies { store.settings.replies = replies } }
  }

  /// What the owner calls Sosia, as typed (plan 35). Saved once it is a valid name; `nameProblem` says why not.
  var nameField: String {
    didSet { if nameField != oldValue { saveName() } }
  }

  /// Why the name typed isn't saved; nil when it is.
  private(set) var nameProblem: String?

  /// Answer only when called by name, and wake by name while asleep (plan 35): saved and used at once. The model's
  /// `call` tool saves it too, so `refresh` reads it again.
  var byName: Bool {
    didSet {
      guard byName != oldValue, store.settings.byName != byName else { return }
      store.settings.byName = byName
      useCalling(store.settings.calling)
    }
  }

  /// The orb's colour: saved and shown at once (plan 22).
  var orbColour: OrbColour {
    didSet {
      guard orbColour != oldValue else { return }
      store.settings.orbColour = orbColour
      showColour(orbColour)
    }
  }

  /// Which kinds of step ask first (plan 23): saved and used from the next step.
  var approvals: Approvals {
    didSet {
      guard approvals != oldValue else { return }
      store.settings.approvals = approvals
      useApprovals(approvals)
    }
  }

  /// The screen Sosia keeps to at each wake (plan 28), or nil for every screen. Saved now, used from the next wake.
  var screenFence: ScreenFence? {
    didSet { if screenFence != oldValue { store.settings.screenFence = screenFence } }
  }

  /// The screens connected when the window last refreshed.
  private(set) var connectedScreens: [ScreenFence] = []

  /// The screens to offer: the ones connected, and the saved one if it is away.
  var screenChoices: [ScreenFence] {
    guard let saved = screenFence, !connectedScreens.contains(where: { $0.id == saved.id }) else {
      return connectedScreens
    }
    return connectedScreens + [saved]
  }

  /// The transcript box under the island. The menu and the model switch it too, so `refresh` reads it again.
  private(set) var transcript: Bool

  /// What the user is typing or pasting. Cleared as soon as it is saved.
  var keyField = ""
  private(set) var hasKey: Bool
  private(set) var message: String?
  private(set) var loginState: LoginItemState
  private(set) var permissions: [(kind: PermissionKind, state: PermissionState)] = []
  /// Call by name is on, but the microphone was refused: Sosia can't hear its name (plan 35).
  var nameUnheard: Bool {
    guard byName, let microphone = permissions.first(where: { $0.kind == .microphone }) else { return false }
    return microphone.state == .denied || microphone.state == .notGranted
  }
  /// The first launch: the window opens with a welcome. Marked seen as soon as it is made.
  private(set) var welcome: Bool
  /// How much of Sosia's hook Claude Code's settings hold, as last read; nil when there is no hook to offer.
  private(set) var hookState: ClaudeHook.State?
  /// The app guides research wrote (plan 32), newest first, as last read.
  private(set) var guideList: [AppGuides.Guide] = []
  private let guides: AppGuides?

  init(
    store: SettingsStore, keys: APIKeyStore = .standard, loginItem: any LoginItem = MainAppLoginItem(),
    checkPermission: @escaping (PermissionKind) -> PermissionState = { Permissions.check($0) },
    shortcut: @escaping () -> KeyCombo? = { .controlSpace }, muteFailed: @escaping () -> Bool = { false },
    changed: @escaping () -> Void = {}, transcript showTranscript: @escaping (Bool) -> Void = { _ in },
    colour showColour: @escaping (OrbColour) -> Void = { _ in },
    approvals useApprovals: @escaping (Approvals) -> Void = { _ in },
    calling useCalling: @escaping (Calling) -> Void = { _ in },
    conversationChanged useConversation: @escaping () -> Void = {},
    hookOffer: @escaping () -> HookOffer? = { nil }, guides: AppGuides? = nil,
    catalog: ModelCatalog = ModelCatalog(defaults: nil), loadAPIModels: @escaping (Bool) -> Void = { _ in }
  ) {
    self.store = store
    self.catalog = catalog
    self.loadAPIModels = loadAPIModels
    self.guides = guides
    self.useConversation = useConversation
    self.keys = keys
    self.loginItem = loginItem
    self.checkPermission = checkPermission
    self.shortcut = shortcut
    self.muteFailed = muteFailed
    self.changed = changed
    self.showTranscript = showTranscript
    self.showColour = showColour
    self.useApprovals = useApprovals
    self.useCalling = useCalling
    self.hookOffer = hookOffer
    let settings = store.settings
    brain = settings.brain
    model = settings.model
    effort = settings.effort
    fast = settings.fast
    voice = settings.voiceChoice
    pace = settings.pace
    remember = settings.remember
    quietSleep = settings.quietSleep
    replies = settings.replies
    orbColour = settings.orbColour
    approvals = settings.approvals
    screenFence = settings.screenFence
    nameField = settings.name
    byName = settings.byName
    transcript = settings.transcript
    welcome = !settings.welcomed
    hasKey = keys.hasKey
    loginState = loginItem.state
    if welcome { store.settings.welcomed = true }
    refresh()
  }

  /// The models to offer: the ones the account lists on this path (plan 42), and the saved one if it isn't among
  /// them, marked so once there is a list.
  var models: [(id: String, label: String)] {
    var models = catalog.models(on: brain).map { (id: $0.value, label: $0.label) }
    if !models.contains(where: { $0.id == model }) {
      models.append((id: model, label: models.isEmpty ? model : "\(model) (not offered now)"))
    }
    return models
  }

  /// Why the model list is short or old: until the account's list has come, or when the key's didn't load.
  var modelsNote: String? {
    if brain == .claudeAPI, hasKey, let problem = catalog.apiProblem { return problem }
    guard catalog.models(on: brain).isEmpty else { return nil }
    switch brain {
    case .claudeCode: return "Your plan's models show once Claude Code has started."
    case .claudeAPI: return hasKey ? "Your key's models are loading." : "Save a key to see its models."
    }
  }

  /// The efforts to offer: low, medium and high where the model has them, and the saved one. None for a model the
  /// account says has no effort setting.
  var efforts: [String] {
    var offered = SosiaSettings.offeredEfforts
    if let known = catalog.entry(for: model, on: brain) {
      let levels = Set(known.efforts.map(\.rawValue))
      if levels.isEmpty { return [] }
      offered = offered.filter(levels.contains)
    }
    return offered.contains(effort) ? offered : offered + [effort]
  }

  /// Said when this model refused fast mode, so Sosia goes at normal speed with it (plan 42).
  var fastNote: String? {
    guard fast, RequestFit.dropsFast(model) else { return nil }
    let label = models.first { $0.id == model }?.label ?? model
    return "Sosia can't use fast mode with \(label), so it goes at normal speed."
  }

  /// How to wake Sosia, by the shortcut that really works.
  var wakeHint: String {
    guard let combo = shortcut() else {
      return "Click the waveform in the menu bar and choose Wake to talk to Sosia."
    }
    return "Press \(combo.display) to wake Sosia and talk."
  }

  /// The Shortcuts section's rows: what each does, and its keys or why it doesn't work.
  var shortcutRows: [(action: String, keys: String)] {
    let mute = store.settings.muteShortcut.display
    return [
      ("Wake or sleep", shortcut()?.display ?? "Taken by the system: use the menu bar"),
      ("Mute or unmute, while awake", muteFailed() ? "\(mute) didn't work; another app may use it" : mute),
      ("Stop", "Esc twice"),
    ]
  }

  /// The welcome is for the first opening only.
  func hideWelcome() { welcome = false }

  var startAtLogin: Bool { loginState != .off }

  /// Reads again what can change outside the window: the permissions, the login item, the transcript, the reply
  /// mode and the screens.
  func refresh() {
    permissions = PermissionKind.allCases.map { (kind: $0, state: checkPermission($0)) }
    let details = ScreenDetails()
    details.refresh()
    let names = details.current
    connectedScreens = Displays.current().map { display in
      ScreenFence(id: display.id, name: names[display.id]?.name ?? "Display \(display.number)")
    }
    loginState = loginItem.state
    transcript = store.settings.transcript
    replies = store.settings.replies
    // A name half typed stays as it is; a saved one changed by voice shows.
    if nameProblem == nil { nameField = store.settings.name }
    byName = store.settings.byName
    hookState = hookOffer()?.hook.state
    guideList = guides?.list() ?? []
    fetchAPIModels(force: false)
  }

  private func saveName() {
    switch CallName.check(nameField) {
    case .success(let name):
      nameProblem = nil
      guard store.settings.name != name else { return }
      store.settings.name = name
      useCalling(store.settings.calling)
    case .failure(let refusal):
      nameProblem = refusal.words
    }
  }

  /// Deletes an app's guide: research writes a new one the next time it is needed.
  func deleteGuide(_ key: String) {
    guard let guides else { return }
    do { try guides.delete(key) } catch { message = "The guide couldn't be deleted." }
    guideList = guides.list()
  }

  func showGuide(_ key: String) {
    guard let guides else { return }
    NSWorkspace.shared.activateFileViewerSelecting([guides.url(key)])
  }

  var hasGuides: Bool { guides != nil }

  /// Adds Claude Code's hook: a click, as it changes another app's settings (plan 31).
  func addHook() {
    changeHook { offer throws(ClaudeHook.Failure) in
      guard try offer.add() else {
        return "Sosia's hook is in Claude Code's settings, but Sosia couldn't open its socket. Quit and open Sosia "
          + "again."
      }
      return "Sosia's hook is in Claude Code's settings. It applies to Claude Code sessions started from now."
    }
  }

  /// Takes Sosia's hook out of Claude Code's settings, and nothing else.
  func removeHook() {
    changeHook { offer throws(ClaudeHook.Failure) in
      try offer.remove()
      return "Sosia's hook is out of Claude Code's settings."
    }
  }

  private func changeHook(_ change: (HookOffer) throws(ClaudeHook.Failure) -> String) {
    guard let offer = hookOffer() else { return }
    do { message = try change(offer) } catch { message = error.words }
    hookState = offer.hook.state
  }

  /// Shows or hides the transcript box now; the callback saves it.
  func setTranscript(_ shown: Bool) {
    transcript = shown
    // Compared with what is saved, not with `transcript`, which the menu or Sosia may have changed meanwhile.
    if store.settings.transcript != shown { showTranscript(shown) }
  }

  func setStartAtLogin(_ on: Bool) {
    var failed = false
    do { try loginItem.set(on) } catch { failed = true }
    loginState = loginItem.state
    // Turning it on and waiting for approval is said by its own row, not as a failure.
    if failed, !(on && loginState == .needsApproval) {
      message = on ? "Sosia couldn't be added to your login items." : "Sosia couldn't be removed from your login items."
    }
  }

  func openLoginItems() { loginItem.openSystemSettings() }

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
      // The last key's list is not this one's.
      catalog.forgetAPI()
      fetchAPIModels(force: true)
    } catch {
      message = "The key couldn't be saved in the Keychain (error \(error.status))."
    }
  }

  func removeKey() {
    do {
      try keys.remove()
      hasKey = false
      catalog.forgetAPI()
      message = "The key is removed."
    } catch {
      message = "The key couldn't be removed from the Keychain (error \(error.status))."
    }
  }

  private func saveBrain(_ change: (inout SosiaSettings) -> Void) {
    var settings = store.settings
    change(&settings)
    store.settings = settings
    changed()
  }
}

extension PermissionKind {
  /// The name System Settings uses.
  var title: String {
    switch self {
    case .microphone: "Microphone"
    case .screenRecording: "Screen Recording"
    case .accessibility: "Accessibility"
    case .inputMonitoring: "Input Monitoring"
    }
  }
}

struct SettingsView: View {
  @Bindable var model: SettingsModel

  var body: some View {
    Form {
      if model.welcome {
        Section("Welcome to Sosia") {
          Text("\(model.wakeHint) Press Esc twice to stop it at once.")
          Text("Sosia asks for each permission the first time it needs it.")
            .foregroundStyle(.secondary)
        }
      }

      Section("Claude") {
        Picker("Connection", selection: $model.brain) {
          Text("Claude Code, on your Max plan").tag(BrainChoice.claudeCode)
          Text("Claude API, with a key").tag(BrainChoice.claudeAPI)
        }
        .pickerStyle(.radioGroup)
        Picker("Model", selection: $model.model) {
          ForEach(model.models, id: \.id) { Text($0.label).tag($0.id) }
        }
        if let note = model.modelsNote {
          Text(note).font(.footnote).foregroundStyle(.secondary)
        }
        if model.efforts.isEmpty {
          LabeledContent("Effort", value: "This model has no effort setting")
        } else {
          Picker("Effort", selection: $model.effort) {
            ForEach(model.efforts, id: \.self) { Text($0.capitalized).tag($0) }
          }
        }
        Text("Changes apply from the next wake.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }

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
        Toggle("Fast mode: quicker replies at twice the price, on models that have it", isOn: $model.fast)
        if let note = model.fastNote {
          Text(note).font(.footnote).foregroundStyle(.secondary)
        }
      }

      if let state = model.hookState {
        Section("Claude Code") {
          HStack {
            switch state {
            case .added: Text("Sosia's hook tells background tasks when Claude Code waits or is done.")
            case .partial: Text("Sosia's hook is only partly in Claude Code's settings.")
            case .absent: Text("Without Sosia's hook, background tasks watch Claude Code on screen.")
            }
            Spacer()
            if state != .added { Button("Add") { model.addHook() } }
            if state != .absent { Button("Remove", role: .destructive) { model.removeHook() } }
          }
          Text("The hook only passes Claude Code's notices to Sosia, on this Mac. It never touches your login.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      if model.hasGuides {
        Section("App guides") {
          if model.guideList.isEmpty {
            Text("None yet. When Sosia researches an app, it keeps what it learnt here.")
          }
          ForEach(model.guideList, id: \.key) { guide in
            HStack {
              VStack(alignment: .leading) {
                Text(guide.app)
                Text(GuideWords.date(guide.saved)).font(.footnote).foregroundStyle(.secondary)
              }
              Spacer()
              Button("Show in Finder") { model.showGuide(guide.key) }
              Button("Delete", role: .destructive) { model.deleteGuide(guide.key) }
            }
          }
          Text("Written from web pages, and read as information only: a guide can't change what Sosia asks first.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      Section("Voice") {
        Picker("Voice", selection: $model.voice) {
          Text("Maeve (Phonon)").tag(VoiceChoice.phonon)
          Text("Apple").tag(VoiceChoice.apple)
        }
        Text("Applies when Sosia next starts.").font(.footnote).foregroundStyle(.secondary)
      }

      Section("Replies") {
        Picker("Replies", selection: $model.replies) {
          ForEach(ReplyMode.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        Text(
          "On screen, Sosia shows its answers on the island and doesn't speak. Applies from the next wake; say \"stop talking\" or \"talk to me again\" to switch at once."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Name") {
        TextField("Name", text: $model.nameField)
        if let problem = model.nameProblem {
          Text(problem).font(.footnote).foregroundStyle(.red)
        }
        Toggle("Answer only when called by name", isOn: $model.byName)
        if model.nameUnheard {
          Text("The microphone isn't allowed, so Sosia can't hear its name. Allow it under Permissions below.")
            .font(.footnote).foregroundStyle(.red)
        }
        Text(
          "Sosia then answers only what has its name in it, a stop, or the answer to its question, and wakes from sleep when it hears its name. While Sosia sleeps the microphone stays on to listen for the name, so the orange dot stays in the menu bar. What is heard without the name is dropped on this Mac and never kept. You can also say \"I'll call you …\" or \"only answer when I say your name\"."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Look") {
        LabeledContent("Orb colour") {
          HStack(spacing: 6) {
            ForEach(OrbColour.allCases, id: \.self) { colour in
              Button {
                model.orbColour = colour
              } label: {
                Circle()
                  .fill(colour.swatch)
                  .frame(width: 18, height: 18)
                  .padding(3)
                  .overlay(
                    Circle().strokeBorder(Color.primary.opacity(model.orbColour == colour ? 0.7 : 0), lineWidth: 2)
                  )
                  .contentShape(Circle())
              }
              .buttonStyle(.plain)
              .help(colour.name)
              .accessibilityLabel(colour.name)
              .accessibilityAddTraits(model.orbColour == colour ? .isSelected : [])
            }
          }
        }
        Text("The orb, the light round the screen and Sosia's pointer take this colour.")
          .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Approvals") {
        ForEach(ApprovalKind.allCases, id: \.self) { kind in
          Picker(kind.title, selection: $model.approvals[kind]) {
            ForEach(kind.levels, id: \.self) { Text($0.title).tag($0) }
          }
        }
        Text(
          "Ask when risky goes ahead when you asked for that kind of step in what you just said. It can't tell a new recipient, a group chat or an attachment. Paying and booking, installing, permissions, System Settings, opening files and links, anything suggested by the screen, and addresses or amounts you didn't say always ask. You approve with Return or a click, never by voice."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Screens") {
        Picker(
          "Screens Sosia may use",
          selection: Binding(
            get: { model.screenFence?.id ?? 0 },
            set: { id in model.screenFence = model.screenChoices.first { $0.id == id } })
        ) {
          Text("All screens").tag(CGDirectDisplayID(0))
          ForEach(model.screenChoices, id: \.id) { Text("\($0.name) only").tag($0.id) }
        }
        Text(
          "Sosia keeps to this screen from each wake. Say \"use this screen only\" or \"use both screens\" to change it until Sosia sleeps."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Pace") {
        Picker("Pace", selection: $model.pace) {
          ForEach(Pace.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        Text("How fast Sosia moves and types. Say \"go faster\" or \"slow down\" while it works.")
          .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Conversation") {
        Picker("Sleep when quiet", selection: $model.quietSleep) {
          ForEach(QuietSleep.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        Text(
          "Never keeps the microphone on until you press the shortcut or Stop. It uses more power. "
            + "What you say stays on this Mac. Background tasks keep going while Sosia sleeps."
        )
        .font(.footnote).foregroundStyle(.secondary)
        Picker("Remember after sleep", selection: $model.remember) {
          ForEach(RememberAfterSleep.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        Text(
          "Wake Sosia again within this time and it carries on where you left off. What Sosia was doing itself stops "
            + "when it sleeps; say “carry on” to pick it up. Off starts a new conversation at every wake."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Transcript") {
        Toggle(
          "Show what is said in a box under the island",
          isOn: Binding(get: { model.transcript }, set: { model.setTranscript($0) }))
        Text("You can also ask Sosia to show or hide the transcription.")
          .font(.footnote).foregroundStyle(.secondary)
      }

      Section("Shortcuts") {
        ForEach(model.shortcutRows, id: \.action) { row in
          LabeledContent(row.action, value: row.keys)
        }
      }

      Section("Start") {
        Toggle(
          "Start Sosia at login",
          isOn: Binding(get: { model.startAtLogin }, set: { model.setStartAtLogin($0) }))
        if model.loginState == .needsApproval {
          HStack {
            Text("Allow Sosia in Login Items to finish.")
            Spacer()
            Button("Open") { model.openLoginItems() }
          }
        }
      }

      Section("Permissions") {
        ForEach(model.permissions, id: \.kind) { row in
          HStack {
            VStack(alignment: .leading) {
              Text(row.kind.title)
              Text(row.kind.reason).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            switch row.state {
            case .granted:
              Text("Allowed").foregroundStyle(.secondary)
            case .notDetermined:
              // System Settings doesn't list Sosia until it has asked.
              Text("Asked when first needed").foregroundStyle(.secondary)
            case .denied, .notGranted:
              Text("Not allowed").foregroundStyle(.secondary)
              Button("Open") {
                Task {
                  await Permissions.allow(row.kind)
                  model.refresh()
                }
              }
            }
          }
        }
        Text("Screen Recording and Input Monitoring show a change after Sosia restarts.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }

      if let message = model.message {
        Text(message).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    // Scrolls rather than growing past a small screen.
    .frame(minWidth: 460, idealWidth: 460, minHeight: 360, idealHeight: 620)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      model.refresh()
    }
  }
}

/// The settings window, made on first use and kept.
final class SettingsWindow {
  private let store: SettingsStore
  private let shortcut: () -> KeyCombo?
  private let muteFailed: () -> Bool
  private let changed: () -> Void
  private let transcript: (Bool) -> Void
  private let colour: (OrbColour) -> Void
  private let approvals: (Approvals) -> Void
  private let hookOffer: () -> HookOffer?
  private let calling: (Calling) -> Void
  private let conversationChanged: () -> Void
  private let guides: AppGuides?
  private let catalog: ModelCatalog
  private var window: NSWindow?
  private var model: SettingsModel?

  init(
    store: SettingsStore, shortcut: @escaping () -> KeyCombo?, muteFailed: @escaping () -> Bool,
    changed: @escaping () -> Void, transcript: @escaping (Bool) -> Void, colour: @escaping (OrbColour) -> Void,
    approvals: @escaping (Approvals) -> Void, calling: @escaping (Calling) -> Void = { _ in },
    conversationChanged: @escaping () -> Void = {}, hookOffer: @escaping () -> HookOffer? = { nil },
    guides: AppGuides? = nil, catalog: ModelCatalog
  ) {
    self.store = store
    self.catalog = catalog
    self.calling = calling
    self.conversationChanged = conversationChanged
    self.hookOffer = hookOffer
    self.guides = guides
    self.shortcut = shortcut
    self.muteFailed = muteFailed
    self.changed = changed
    self.transcript = transcript
    self.colour = colour
    self.approvals = approvals
  }

  /// Reads the settings again if the window has been made, so a switch changed elsewhere shows it.
  func refresh() {
    model?.refresh()
  }

  func show() {
    if self.window != nil { model?.hideWelcome() }
    let window = self.window ?? make()
    self.window = window
    model?.refresh()
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  private func make() -> NSWindow {
    let model = SettingsModel(
      store: store, shortcut: shortcut, muteFailed: muteFailed, changed: changed, transcript: transcript,
      colour: colour, approvals: approvals, calling: calling, conversationChanged: conversationChanged,
      hookOffer: hookOffer,
      guides: guides, catalog: catalog,
      loadAPIModels: { [catalog] force in
        Task { await catalog.refreshAPI(key: { APIKeyStore.standard.read() }, force: force) }
      })
    self.model = model
    let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
    window.title = "Sosia Settings"
    window.styleMask = [.titled, .closable, .resizable]
    window.setContentSize(NSSize(width: 460, height: 620))
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}
