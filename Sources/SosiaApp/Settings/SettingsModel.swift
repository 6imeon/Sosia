import AXKit
import AppKit
import Brain
import Observation
import Overlay
import Safety
import Speaker

/// What the settings window edits (plans 09, 10 and 46): which brain, model, effort, the Claude API key, fast mode,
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

  /// The tab on show. A message is about the tab it came from, so it goes with it, and so does a voice's sample.
  var place = SettingsPlace.voice {
    didSet {
      guard place != oldValue else { return }
      message = nil
      sample.stop()
      sample.forget()
    }
  }

  /// Plays a voice before it is chosen (plan 46).
  let sample: VoiceSample

  /// The kind of step the preview shows: the one last changed or clicked.
  var shownKind = ApprovalKind.messages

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
    didSet {
      guard voice != oldValue else { return }
      store.settings.voice = voice.rawValue
      sample.forget()
    }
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
    didSet {
      guard replies != oldValue else { return }
      if store.settings.replies != replies { store.settings.replies = replies }
      sample.forget()
    }
  }

  /// What the owner calls Sosia, as typed (plan 35). Saved once it is a valid name; `nameProblem` says why not.
  var nameField: String {
    didSet { if nameField != oldValue { saveName() } }
  }

  /// The name in use, whatever is half typed.
  var savedName: String {
    // Read for its changes: the store doesn't say when it changes, and each valid name typed is saved at once.
    _ = nameField
    return store.settings.name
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
      if let kind = ApprovalKind.allCases.first(where: { approvals[$0] != oldValue[$0] }) { shownKind = kind }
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
  /// The permissions Sosia doesn't have. A microphone never asked for isn't among them; for the others, macOS
  /// doesn't say whether they were asked.
  var missingPermissions: [PermissionKind] {
    permissions.filter { $0.state == .denied || $0.state == .notGranted }.map(\.kind)
  }

  /// Call by name is on, but the microphone was refused: Sosia can't hear its name (plan 35).
  var nameUnheard: Bool { byName && missingPermissions.contains(.microphone) }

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
    catalog: ModelCatalog = ModelCatalog(defaults: nil), loadAPIModels: @escaping (Bool) -> Void = { _ in },
    sample: VoiceSample = VoiceSample()
  ) {
    self.store = store
    self.sample = sample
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
    if welcome {
      store.settings.welcomed = true
      // How to wake and stop Sosia, and its permissions.
      place = .mac
    }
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
      return "Click the orb in the menu bar and choose Wake to talk to Sosia."
    }
    return "Press \(combo.display) to wake Sosia and talk."
  }

  /// The wake shortcut's keys, each on its own; nil when none works.
  var wakeCaps: [String]? { shortcut()?.caps }

  /// The shortcuts: what each does, its keys, and why it doesn't work if it doesn't.
  var shortcutRows: [(action: String, caps: [String], problem: String?)] {
    let mute = store.settings.muteShortcut
    return [
      ("Wake or sleep", wakeCaps ?? [], wakeCaps == nil ? "Taken by the system: use the menu bar" : nil),
      (
        "Mute or unmute, while awake", mute.caps,
        muteFailed() ? "\(mute.display) didn't work; another app may use it" : nil
      ),
      ("Stop at once", KeyCombo.escape.caps + KeyCombo.escape.caps, nil),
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
