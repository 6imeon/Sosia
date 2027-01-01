import AXKit
import AppKit
import Brain
import Hands
import Observation
import Overlay
import Safety
import Speaker
import WidgetFacts

/// What the settings window edits (plans 09, 10 and 46): how Sosia reaches its model, the model, effort, API
/// keys, fast mode, voice and starting at login, with the permissions' state. Each change is saved at once. Brain changes apply
/// from the next wake, the voice from the next reply.
@Observable
final class SettingsModel {
  private let store: SettingsStore
  private let keys: (ConnectionID) -> APIKeyStore
  private let loginItem: any LoginItem
  private let checkPermission: (PermissionKind) -> PermissionState
  /// The wake shortcut that works now; nil when none is registered or the system takes it.
  private let shortcut: () -> KeyCombo?
  /// Whether the mute shortcut failed to register at the last wake (plan 44).
  private let muteFailed: () -> Bool
  private let quietFailed: () -> Set<UInt32>
  /// Told after each saved change to the brain's settings, so the next wake makes the brain they choose.
  private let changed: () -> Void
  /// Shows or hides the transcript box and saves the choice.
  private let showTranscript: (Bool) -> Void
  private let showInRecordings: (Bool) -> Void
  /// Shows the orb in its new colour at once.
  private let showColour: (OrbColour) -> Void
  private let showCardSize: (CardSize) -> Void
  /// Hands the new approval choices to the tools at once.
  private let useApprovals: (Approvals) -> Void
  private let useHidden: ([HiddenApp]) -> Void
  private let useDoors: (Doors) -> Void
  /// "Remember after sleep" or "Sleep when quiet" changed (plans 36 and 37): Talk applies them at once.
  private let useConversation: () -> Void
  private let useCoding: () -> Void
  /// Another voice was chosen: the talk loop loads it.
  private let useVoice: (VoiceChoice) -> Void
  /// The coding programs' hooks (plan 31); none hides their section.
  private let hookOffers: () -> [HookOffer]
  /// Hands a new name or call by name to the talk loop at once (plan 35).
  private let useCalling: (Calling) -> Void
  /// Each connection's models, usage and state (plans 42 and 47).
  private let catalog: ModelCatalog
  /// Fetches a connection's model list; `true` fetches now, whenever it was last fetched.
  private let loadList: (_ connection: ConnectionID, _ force: Bool) -> Void
  /// Asks each plan's program how it stands.
  private let checkPlans: () -> Void

  /// The tab on show. A message is about the tab it came from, so it goes with it, and so does a voice's sample.
  var place = SettingsPlace.voice {
    didSet {
      guard place != oldValue else { return }
      message = nil
      sample.stop()
      sample.forget()
      askingWidget = nil
      widgetKey = ""
      unring()
    }
  }

  /// What "show me" puts a ring round, for some seconds (plan 95).
  private(set) var ringed: SettingSpot?
  @ObservationIgnored private var ringing: Task<Void, Never>?

  func point(at place: SettingsPlace, _ spot: SettingSpot?) {
    self.place = place
    unring()
    guard let spot else { return }
    // The preview shows the widget it is about.
    if place == .widgets, let kind = WidgetKind.allCases.first(where: { spot == .row($0.title) }) { shownWidget = kind }
    ringing = Task {
      // Asked again for the same one, it is brought into view again.
      try? await Task.sleep(for: .milliseconds(30))
      guard !Task.isCancelled else { return }
      ringed = spot
      try? await Task.sleep(for: .seconds(8))
      guard !Task.isCancelled else { return }
      ringed = nil
    }
  }

  private func unring() {
    ringing?.cancel()
    (ringing, ringed) = (nil, nil)
  }

  /// Plays a voice before it is chosen (plan 46).
  let sample: VoiceSample

  /// The kind of step the preview shows: the one last changed or clicked.
  var shownKind = ApprovalKind.messages

  /// The ways to reach a model that Sosia comes with, in the order they are listed (plan 47).
  private let own: [any Connection]
  /// The ones the owner added, as saved (plan 51).
  private var added: [AddedModel]
  private var connections: [any Connection] { own + added.map { AddedConnection($0) } }
  /// The connections with a key saved.
  private var keyed: Set<ConnectionID> = []
  /// Each connection's choices, as saved.
  private var picks: [ConnectionID: ModelPick]

  // Each saves only a real change: a new brain means a cold start.

  /// The connection in use. Its own model, effort and fast mode come with it.
  var connection: ConnectionID {
    didSet {
      guard connection != oldValue else { return }
      addForm?.takesUp = false
      saveBrain { $0.connection = connection }
      loadModels(force: true)
    }
  }

  var chosen: any Connection { Connections.with(connection, in: connections) }

  private var pick: ModelPick {
    get { picks[connection] ?? chosen.standard }
    set {
      // A model that doesn't take the effort moves it to its nearest, so the window shows what is sent.
      var new = newValue
      new.effort = fitted(new)
      guard new != pick else { return }
      picks[connection] = new
      saveBrain { $0.setPick(new, for: connection) }
    }
  }

  /// The effort that is sent for a pick: the model's nearest, once its list has come.
  private func fitted(_ pick: ModelPick) -> String {
    guard let known = catalog.entry(for: pick.model, on: connection), let saved = Effort(rawValue: pick.effort) else {
      return pick.effort
    }
    return known.effort(nearest: saved)?.rawValue ?? pick.effort
  }

  var model: String {
    get { pick.model }
    set { pick.model = newValue }
  }

  var effort: String {
    get { fitted(pick) }
    set { pick.effort = newValue }
  }

  var fast: Bool {
    get { pick.fast }
    set { pick.fast = newValue }
  }

  var rows: [ConnectionRow] {
    connections.map {
      ConnectionRow(
        $0, hasKey: keyed.contains($0.id), state: catalog.planState(on: $0.id), model: picks[$0.id]?.model)
    }
  }

  /// The plan's limits, for the connection in use.
  var usage: [UsageWindow] { catalog.usage(on: connection) }

  /// The connection in use has a key to list its models with, or needs none.
  private var canList: Bool { hasKey || chosen.payment == .nothing }

  /// Fetches the chosen connection's list, if it has a key to fetch with or needs none.
  private func loadModels(force: Bool) {
    if canList { loadList(connection, force) }
  }

  /// Saved now, and used from the next reply once it has loaded.
  var voice: VoiceChoice {
    didSet {
      guard voice != oldValue else { return }
      // Changed by voice, it is saved and in use already: `refresh` only shows it.
      if store.settings.voiceChoice != voice {
        store.settings.voice = voice.rawValue
        useVoice(voice)
      }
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

  /// How big the cards are (plan 115). Those on screen change at once.
  var cardSize: CardSize {
    didSet {
      guard cardSize != oldValue else { return }
      store.settings.cardSize = cardSize
      showCardSize(cardSize)
    }
  }

  /// Which kinds of widget are on (plan 57). A change is used from the next one asked for.
  private(set) var widgets: WidgetChoices {
    didSet { if widgets != oldValue { store.settings.widgets = widgets } }
  }
  /// Whose headlines may be asked for (plan 114): chosen in the Connectors window.
  private(set) var news: NewsSetting
  /// The kind the preview shows: the one last changed or clicked.
  var shownWidget = WidgetKind.weather
  /// The kind whose warning is open.
  private(set) var askingWidget: WidgetKind?

  /// The owner used a kind's switch. One that sends data says what first, and stays off until they agree.
  func switchWidget(_ kind: WidgetKind, on: Bool) {
    shownWidget = kind
    if on, kind.disclosure != nil {
      askingWidget = askingWidget == kind ? nil : kind
      widgetKey = ""
    } else {
      askingWidget = nil
      widgets.set(kind, on: on)
      if on { askMac(kind) }
    }
  }

  /// Has macOS ask the owner, for a kind that needs its leave (plans 58 and 59).
  var askMac: (WidgetKind) -> Void = { _ in }

  /// The owner's own key for a kind, as typed (plan 59).
  var widgetKey = ""
  /// Counts saves and removals, as the Keychain can't be watched.
  private var widgetKeyChanges = 0

  func hasWidgetKey(_ kind: WidgetKind) -> Bool {
    _ = widgetKeyChanges
    return APIKeyStore.widget(kind).hasKey
  }

  func removeWidgetKey(_ kind: WidgetKind) {
    // Off first, so nothing is asked with it even if it can't be removed.
    widgets.set(kind, on: false)
    do { try APIKeyStore.widget(kind).remove() } catch { message = "That key couldn’t be removed." }
    widgetKeyChanges += 1
  }

  /// "Turn on", under what the kind sends.
  func allowWidget(_ kind: WidgetKind) {
    if kind.needsKey, !widgetKey.isEmpty {
      do { try APIKeyStore.widget(kind).save(widgetKey) } catch {
        message = "That key couldn’t be saved."
        return
      }
      widgetKey = ""
      widgetKeyChanges += 1
    }
    guard !kind.needsKey || hasWidgetKey(kind) else { return }
    askingWidget = nil
    widgets.set(kind, on: true)
    askMac(kind)
  }

  /// "Keep off": a choice too, so Sosia stops offering it.
  func keepWidgetOff(_ kind: WidgetKind) {
    widgetKey = ""
    askingWidget = nil
    widgets.set(kind, on: false)
  }

  /// The screen Sosia keeps to at each wake (plan 28), or nil for every screen. Saved now, used from the next wake.
  var screenFence: ScreenFence? {
    didSet { if screenFence != oldValue { store.settings.screenFence = screenFence } }
  }

  /// The apps Sosia never looks at, besides password managers, in the order added (plan 65). Used at once.
  private(set) var hiddenApps: [HiddenApp] {
    didSet {
      guard hiddenApps != oldValue else { return }
      store.settings.hiddenApps = hiddenApps
      useHidden(hiddenApps)
    }
  }

  /// Ways to do things without clicking (plan 73). Shut or opened, it counts from the next thing the owner says.
  var doors = Doors() {
    didSet {
      guard doors != oldValue, doors != store.settings.doors else { return }
      store.settings.doors = doors
      useDoors(doors)
      if doors.planner, !oldValue.planner { Task { await Planner.ask() } }
      if doors.useShortcuts, !oldValue.useShortcuts { readShortcuts() }
    }
  }

  /// Opens the window with the connectors (plan 85).
  let showConnectors: (String?) -> Void

  /// The owner's Shortcuts that Sosia may not run yet.
  private(set) var otherShortcuts: [Shortcuts.Item] = []

  private func readShortcuts() {
    Task {
      let all = await Shortcuts.list()
      otherShortcuts = all.filter { item in !doors.shortcuts.contains { $0.id == item.id } }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
  }

  func allow(_ item: Shortcuts.Item) {
    otherShortcuts.removeAll { $0.id == item.id }
    doors.shortcuts.append(item)
  }

  func disallow(_ item: Shortcuts.Item) {
    doors.shortcuts.removeAll { $0.id == item.id }
    readShortcuts()
  }

  /// Hides the apps at `urls`. One hidden already, or something that isn't an app, changes nothing.
  func hideApps(at urls: [URL]) {
    for app in urls.compactMap(HiddenApp.init(at:)) where !hiddenApps.contains(where: { $0.id == app.id }) {
      hiddenApps.append(app)
    }
  }

  func showAgain(_ app: HiddenApp) { hiddenApps.removeAll { $0.id == app.id } }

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
  /// The connection whose key is being typed: its row shows the field.
  private(set) var addingKey: ConnectionID?
  /// The connection in use has a key saved.
  var hasKey: Bool { keyed.contains(connection) }
  private(set) var message: String?
  private(set) var loginState: LoginItemState
  private(set) var permissions: [(kind: PermissionKind, state: PermissionState)] = []
  /// The permissions Sosia doesn't have. A microphone never asked for isn't among them; for the others, macOS
  /// doesn't say whether they were asked.
  var missingPermissions: [PermissionKind] {
    permissions.filter { $0.state == .denied || $0.state == .notGranted }.map(\.kind)
  }

  /// Something is still to be allowed, asked for or not: Settings offers to do it all in one go (plan 79).
  var canAllowAll: Bool { permissions.contains { $0.state != .granted } }
  /// What hearing and the voice still need (plan 78), and whether Sosia is somewhere it can stay.
  let speech: SpeechSetup?
  let isAtHome: Bool
  /// The chosen way to reach a model, and how it stands.
  var chosenRow: ConnectionRow? { rows.first { $0.id == connection } }
  /// Something is left to do before Sosia can hear, speak and think.
  var needsSetup: Bool {
    guard let speech else { return false }
    return !isAtHome || [.needed, .fetching].contains(speech.stage) || chosenRow?.isReady == false
  }
  /// Starts the walk through what is missing.
  let allowAll: () -> Void

  /// Call by name is on, but the microphone was refused: Sosia can't hear its name (plan 35).
  var nameUnheard: Bool { byName && missingPermissions.contains(.microphone) }

  /// The first launch: the window opens with a welcome. Marked seen as soon as it is made.
  private(set) var welcome: Bool
  /// The few lines in the first days (plan 96).
  private(set) var hints = true
  private(set) var inRecordings = false
  /// Each coding program's hook as it last stood (plans 31 and 50).
  private(set) var hookRows: [HookRow] = []
  /// A card says when a session of the owner's waits for them, and where new projects go (plan 87).
  private(set) var agentWaits = false
  private(set) var projects = ProjectHome.standard
  private(set) var jobsAtOnce = JobsAtOnce.standard

  /// It hears of a wait from the app's own notices.
  var canHearWaits: Bool { hookRows.contains { $0.tool == CodeAgent.waiting.tool && $0.state == .added } }

  func setAgentWaits(_ on: Bool) {
    store.settings.agentWaits = on
    codingChanged()
  }

  func setProjects(_ folder: URL) {
    store.settings.projects = folder == ProjectHome.standard ? nil : folder.path
    codingChanged()
  }

  func setJobsAtOnce(_ most: Int) {
    store.settings.jobsAtOnce = JobsAtOnce.kept(most)
    codingChanged()
  }

  private func codingChanged() {
    readCoding()
    useCoding()
  }

  private func readCoding() {
    agentWaits = store.settings.agentWaits
    projects = ProjectHome.url(store.settings.projects)
    jobsAtOnce = store.settings.jobsAtOnce
  }

  struct HookRow: Identifiable, Equatable {
    var tool: CodingTool
    var state: CodingHook.State
    var status: String
    var id: CodingTool { tool }
  }
  /// The app guides research wrote (plan 32), newest first, as last read.
  private(set) var guideList: [AppGuides.Guide] = []
  private let guides: AppGuides?
  /// What the owner asked Sosia to remember (plan 68), as last read, and whether it is on.
  private(set) var notebookLines: [Notebook.Line] = []
  private(set) var notebookOn = false
  private(set) var notebookUnreadable = false
  private let notebook: () -> NotebookSetting?
  /// Whether each job gets a line in the diary (plan 70), and whether there is a file of them.
  private(set) var diaryOn = false
  private(set) var diaryWritten = false
  private let diary: () -> JobDiary?
  /// The owner's routines (plan 71).
  private(set) var routinesOn = false
  private(set) var routineList: [Routine] = []
  private let routines: () -> RoutineBook?
  /// Their standing orders (plan 75).
  private(set) var ordersOn = false
  private(set) var orderList: [StandingOrder] = []
  private let orders: () -> OrderBook?
  /// The owner's voice, for "Only my voice" (plan 83).
  let ownVoice: OwnVoice?

  init(
    store: SettingsStore, keys: @escaping (ConnectionID) -> APIKeyStore = APIKeyStore.store(for:),
    connections: [any Connection] = Connections.all, loginItem: any LoginItem = MainAppLoginItem(),
    checkPermission: @escaping (PermissionKind) -> PermissionState = { Permissions.check($0) },
    shortcut: @escaping () -> KeyCombo? = { .controlSpace }, muteFailed: @escaping () -> Bool = { false },
    quietFailed: @escaping () -> Set<UInt32> = { [] },
    changed: @escaping () -> Void = {}, transcript showTranscript: @escaping (Bool) -> Void = { _ in },
    recordings showInRecordings: @escaping (Bool) -> Void = { _ in },
    colour showColour: @escaping (OrbColour) -> Void = { _ in },
    cardSize showCardSize: @escaping (CardSize) -> Void = { _ in },
    voice useVoice: @escaping (VoiceChoice) -> Void = { _ in },
    approvals useApprovals: @escaping (Approvals) -> Void = { _ in },
    hidden useHidden: @escaping ([HiddenApp]) -> Void = { _ in },
    doors useDoors: @escaping (Doors) -> Void = { _ in },
    calling useCalling: @escaping (Calling) -> Void = { _ in },
    conversationChanged useConversation: @escaping () -> Void = {},
    codingChanged useCoding: @escaping () -> Void = {},
    hookOffers: @escaping () -> [HookOffer] = { [] }, guides: AppGuides? = nil,
    notebook: @escaping () -> NotebookSetting? = { nil }, diary: @escaping () -> JobDiary? = { nil },
    routines: @escaping () -> RoutineBook? = { nil }, orders: @escaping () -> OrderBook? = { nil },
    showConnectors: @escaping (String?) -> Void = { _ in }, ownVoice: OwnVoice? = nil,
    catalog: ModelCatalog = ModelCatalog(defaults: nil),
    loadList: @escaping (ConnectionID, Bool) -> Void = { _, _ in }, checkPlans: @escaping () -> Void = {},
    checkModel: @escaping AddModelForm.Check = ModelCheck.run,
    listModels: @escaping AddModelForm.List = ModelCheck.models,
    sample: VoiceSample = VoiceSample(),
    openPage: @escaping @MainActor @Sendable (URL) -> Void = { NSWorkspace.shared.open($0) },
    allowAll: @escaping () -> Void = {}, speech: SpeechSetup? = nil, isAtHome: Bool = HomeFolder.isLasting
  ) {
    self.speech = speech
    self.isAtHome = isAtHome
    self.allowAll = allowAll
    self.openPage = openPage
    self.store = store
    self.sample = sample
    self.catalog = catalog
    self.loadList = loadList
    self.checkPlans = checkPlans
    own = connections
    self.checkModel = checkModel
    self.listModels = listModels
    self.guides = guides
    self.notebook = notebook
    self.diary = diary
    self.routines = routines
    self.orders = orders
    self.showConnectors = showConnectors
    self.ownVoice = ownVoice
    self.useConversation = useConversation
    self.useCoding = useCoding
    self.keys = keys
    self.loginItem = loginItem
    self.checkPermission = checkPermission
    self.shortcut = shortcut
    self.muteFailed = muteFailed
    self.quietFailed = quietFailed
    self.changed = changed
    self.showTranscript = showTranscript
    self.showInRecordings = showInRecordings
    self.showColour = showColour
    self.showCardSize = showCardSize
    self.useVoice = useVoice
    self.useApprovals = useApprovals
    self.useHidden = useHidden
    self.useDoors = useDoors
    doors = store.settings.doors
    self.useCalling = useCalling
    self.hookOffers = hookOffers
    let settings = store.settings
    let connections = settings.connections(after: connections)
    added = settings.added
    connection = Connections.with(settings.connection, in: connections).id
    picks = Dictionary(uniqueKeysWithValues: connections.map { ($0.id, settings.pick(for: $0)) })
    voice = settings.voiceChoice
    pace = settings.pace
    remember = settings.remember
    quietSleep = settings.quietSleep
    replies = settings.replies
    orbColour = settings.orbColour
    approvals = settings.approvals
    widgets = settings.widgets
    cardSize = settings.cardSize
    news = settings.news
    screenFence = settings.screenFence
    hiddenApps = settings.hiddenApps
    doors = settings.doors
    nameField = settings.name
    byName = settings.byName
    transcript = settings.transcript
    welcome = !settings.welcomed
    loginState = loginItem.state
    keyed = Set(connections.filter { $0.payment == .key && keys($0.id).hasKey }.map(\.id))
    if welcome {
      store.settings.welcomed = true
      // How to wake and stop Sosia, and its permissions.
      place = .mac
    }
    refresh()
  }

  /// The models to offer: the ones the account lists on this connection (plan 42), and the saved one if it isn't among
  /// them, marked so once there is a list.
  var models: [(id: String, label: String)] {
    var models = catalog.models(on: connection).map { (id: $0.value, label: $0.label) }
    if !models.contains(where: { $0.id == model }) {
      models.append((id: model, label: models.isEmpty ? model : "\(model) (not offered now)"))
    }
    return models
  }

  /// Why the model list is short or old: until the account's list has come, or when the key's didn't load.
  var modelsNote: String? {
    if canList, let problem = catalog.problem(on: connection) { return problem }
    guard catalog.models(on: connection).isEmpty else { return nil }
    // A server may list none, or leave its models out for what it says they can't do.
    if chosen.added != nil { return nil }
    switch chosen.payment {
    case .plan: return "Your plan's models show once \(chosen.program ?? chosen.name) has started."
    case .key: return hasKey ? "Your key's models are loading." : "Save a key to see its models."
    case .nothing: return nil
    }
  }

  /// The efforts to offer: low, medium and high where the model has them, and the saved one. None for a model the
  /// account says has no effort setting.
  var efforts: [String] {
    var offered = SosiaSettings.offeredEfforts
    if let known = catalog.entry(for: model, on: connection) {
      if known.efforts.isEmpty { return [] }
      offered = offered.filter(known.efforts.contains)
    } else if chosen.added != nil {
      // None is sent to a model that isn't known to take one.
      return []
    }
    let names = offered.map(\.rawValue)
    return names.contains(effort) ? names : names + [effort]
  }

  /// Said when this model refused fast mode, so Sosia goes at normal speed with it (plan 42).
  var fastNote: String? {
    guard fast, chosen.fastRefused(model) else { return nil }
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
      quiet("Type to Sosia", .controlOptionW, HotKeyCenter.ID.type),
      quiet("Hold to talk", .controlOptionH, HotKeyCenter.ID.hold),
      ("Stop at once", KeyCombo.escape.caps + KeyCombo.escape.caps, nil),
    ]
  }

  private func quiet(_ action: String, _ combo: KeyCombo, _ id: UInt32) -> (String, [String], String?) {
    let failed = quietFailed().contains(id)
    return (action, combo.caps, failed ? "\(combo.display) didn't work; another app may use it" : nil)
  }

  /// The welcome is for the first opening only.
  func hideWelcome() { welcome = false }

  var startAtLogin: Bool { loginState != .off }

  /// Reads again what can change outside the window: the permissions, the login item, the transcript, the reply
  /// mode, the voice and the screens.
  func refresh() {
    if let speech { Task { await speech.look() } }
    permissions = PermissionKind.allCases.map { (kind: $0, state: checkPermission($0)) }
      .filter { $0.kind != .inputMonitoring || $0.state != .granted }
    let details = ScreenDetails()
    details.refresh()
    let names = details.current
    connectedScreens = Displays.current().map { display in
      ScreenFence(id: display.id, name: names[display.id]?.name ?? "Display \(display.number)")
    }
    loginState = loginItem.state
    hints = store.settings.firstDays.isOn
    inRecordings = store.settings.inRecordings
    transcript = store.settings.transcript
    replies = store.settings.replies
    voice = store.settings.voiceChoice
    // The card that offers a widget saves the owner's choice too.
    widgets = store.settings.widgets
    // And so does “make the cards bigger from now on”.
    cardSize = store.settings.cardSize
    news = store.settings.news
    // A name half typed stays as it is; a saved one changed by voice shows.
    if nameProblem == nil { nameField = store.settings.name }
    byName = store.settings.byName
    readHooks()
    guideList = guides?.list() ?? []
    doors = store.settings.doors
    if doors.useShortcuts { readShortcuts() }
    readNotebook()
    loadModels(force: false)
    checkPlans()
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

  private func readNotebook() {
    readCoding()
    routinesOn = store.settings.routines
    routineList = routines()?.written ?? []
    ordersOn = store.settings.orders
    orderList = orders()?.written ?? []
    diaryOn = store.settings.diary
    diaryWritten = diary()?.isWritten ?? false
    notebookOn = store.settings.notebook
    notebookLines = notebook()?.written ?? []
    notebookUnreadable = notebook()?.isUnreadable ?? false
  }

  /// Used from the next turn on. Off, its lines stay in the file and nothing reads them.
  func setNotebook(_ on: Bool) {
    store.settings.notebook = on
    notebook()?.set(on)
    readNotebook()
  }

  func setRoutines(_ on: Bool) {
    store.settings.routines = on
    routines()?.set(on)
    readNotebook()
  }

  func setOrders(_ on: Bool) {
    store.settings.orders = on
    orders()?.set(on)
    readNotebook()
  }

  func pause(_ order: StandingOrder) {
    do { try orders()?.pause(order.id, !order.isPaused) } catch { message = "The file couldn't be changed." }
    readNotebook()
  }

  func delete(_ order: StandingOrder) {
    do { try orders()?.remove(order.id) } catch { message = "The file couldn't be changed." }
    readNotebook()
  }

  func delete(_ routine: Routine) {
    do { try routines()?.delete(routine) } catch { message = "The routine couldn't be deleted." }
    readNotebook()
  }

  func showRoutines() {
    guard let folder = routines()?.folder else { return }
    NSWorkspace.shared.activateFileViewerSelecting([folder])
  }

  /// From the next job on. Off, the file stays, but Sosia no longer reads it.
  func setDiary(_ on: Bool) {
    store.settings.diary = on
    diary()?.keep(on)
    readNotebook()
  }

  func showDiary() {
    guard let file = diary()?.file else { return }
    NSWorkspace.shared.activateFileViewerSelecting([file])
  }

  func deleteDiary() {
    do { try diary()?.deleteAll() } catch { message = "The diary couldn't be deleted." }
    readNotebook()
  }

  func forget(_ line: Notebook.Line) {
    do { try notebook()?.remove(line) } catch { message = "The line couldn't be deleted." }
    readNotebook()
  }

  func forgetEverything() {
    do { try notebook()?.deleteAll() } catch { message = "The notebook couldn't be deleted." }
    readNotebook()
  }

  func showNotebook() {
    guard let file = notebook()?.book.file else { return }
    NSWorkspace.shared.activateFileViewerSelecting([file])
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

  private func readHooks() {
    hookRows = hookOffers().map { offer in
      let state = offer.hook.state
      return HookRow(tool: offer.tool, state: state, status: offer.status(state))
    }
  }

  /// Adds a coding program's hook: a click, as it changes another app's settings (plan 31).
  func addHook(_ tool: CodingTool) {
    changeHook(tool) { offer throws(CodingHook.Failure) in
      guard try offer.add() else {
        return "Sosia's hook is in \(tool.file), but Sosia couldn't open its socket. Quit and open Sosia again."
      }
      if let approval = tool.approval {
        return "Sosia's hook is in \(tool.file). Now approve it in \(tool.name). \(approval)"
      }
      return "Sosia's hook is in \(tool.file). It applies to \(tool.name) sessions started from now."
    }
  }

  /// Takes Sosia's hook out of the program's file, and nothing else.
  func removeHook(_ tool: CodingTool) {
    changeHook(tool) { offer throws(CodingHook.Failure) in
      try offer.remove()
      return "Sosia's hook is out of \(tool.file)."
    }
  }

  private func changeHook(
    _ tool: CodingTool, _ change: (HookOffer) throws(CodingHook.Failure) -> String
  ) {
    guard let offer = hookOffers().first(where: { $0.tool == tool }) else { return }
    do { message = try change(offer) } catch { message = error.words(tool) }
    readHooks()
  }

  /// Shows or hides the transcript box now; the callback saves it.
  func setTranscript(_ shown: Bool) {
    transcript = shown
    // Compared with what is saved, not with `transcript`, which the menu or Sosia may have changed meanwhile.
    if store.settings.transcript != shown { showTranscript(shown) }
  }

  func setHints(_ on: Bool) {
    hints = on
    store.settings.firstDays.isOn = on
  }

  func setInRecordings(_ on: Bool) {
    inRecordings = on
    store.settings.inRecordings = on
    showInRecordings(on)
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

  /// Opens a row's key field, or closes it.
  func typeKey(for id: ConnectionID?) {
    keyField = ""
    addingKey = id
  }

  /// Saves the typed key, and chooses its connection: adding a key is how a key's connection is taken up.
  func saveKey() {
    guard let id = addingKey else { return }
    defer { keyField = "" }
    guard APIKeyStore.cleaned(keyField) != nil else {
      message = "That doesn't look like an API key."
      return
    }
    do {
      try keys(id).labelled(Connections.with(id, in: connections).name).save(keyField)
    } catch {
      message = "The key couldn't be saved in the Keychain (error \(error.status))."
      return
    }
    addingKey = nil
    keyed.insert(id)
    message = "The key is saved in your Keychain."
    // The last key's list is not this one's.
    catalog.forget(id)
    if connection == id { loadModels(force: true) } else { connection = id }
  }

  /// Removes the key of the connection in use, which moves to the first that is ready.
  func removeKey() {
    let id = connection
    do {
      try keys(id).remove()
    } catch {
      message = "The key couldn't be removed from the Keychain (error \(error.status))."
      return
    }
    keyed.remove(id)
    catalog.forget(id)
    if let ready = rows.first(where: \.isReady) { connection = ready.id }
    message = "The key is removed."
  }

  // MARK: - Models the owner adds (plan 51)

  private let checkModel: AddModelForm.Check
  private let listModels: AddModelForm.List
  /// "Add another model", while it is open.
  private(set) var addForm: AddModelForm?
  /// The added model being checked again, after another was chosen on it.
  private(set) var rechecking: ConnectionID?
  private var recheckTask: Task<Void, Never>?

  func openAddForm() {
    message = nil
    addForm = AddModelForm(list: listModels, check: checkModel) { [weak self] added, key, models in
      self?.add(added, key: key, models: models)
    }
  }

  func closeAddForm() {
    addForm?.cancel()
    addForm = nil
  }

  /// Keeps a model that passed its check, and takes it up. Returns why it couldn't.
  private func add(_ new: AddedModel, key: String?, models: [ModelInfo]) -> String? {
    var new = new
    // Two rows with one name couldn't be told apart.
    let names = Set(connections.map(\.name))
    var number = 2
    let name = new.name
    while names.contains(new.name) {
      new.name = "\(name) \(number)"
      number += 1
    }
    if let key {
      do { try keys(new.id).labelled(new.name).save(key) } catch {
        return "The key couldn't be saved in the Keychain (error \(error.status))."
      }
      keyed.insert(new.id)
    }
    added.append(new)
    saveBrain { $0.keep(new) }
    catalog.set(models, on: new.id)
    let takesUp = addForm?.takesUp == true
    closeAddForm()
    if takesUp { connection = new.id }
    message = "\(new.name) is added."
    return nil
  }

  /// Takes an added model out, with its key.
  func removeAdded(_ id: ConnectionID) {
    guard let old = added.first(where: { $0.id == id }) else { return }
    if old.takesKey {
      do { try keys(id).remove() } catch {
        message = "The key couldn't be removed from the Keychain (error \(error.status))."
        return
      }
    }
    // At once, even for a conversation or task that still has it.
    AddedConnection.stop(id)
    if rechecking == id { cancelRecheck() }
    if addingKey == id { typeKey(for: nil) }
    keyed.remove(id)
    let wasChosen = connection == id
    added.removeAll { $0.id == id }
    picks[id] = nil
    saveBrain { $0.removeAdded(id) }
    catalog.forget(id)
    if wasChosen { connection = (rows.first(where: \.isReady) ?? rows[0]).id }
    message = "\(old.name) is removed."
  }

  /// The model's name as the owner types it on an added connection; used on Return or a click in the list.
  var modelTyped: String {
    get { typed.flatMap { $0.connection == connection ? $0.text : nil } ?? model }
    set { typed = (connection, newValue) }
  }
  private var typed: (connection: ConnectionID, text: String)?

  var modelMatches: [ModelInfo] { ModelSearch.matches(modelTyped, in: catalog.models(on: connection)) }

  func useTypedModel() {
    let name = modelTyped.trimmingCharacters(in: .whitespacesAndNewlines)
    typed = nil
    if !name.isEmpty { model = name }
  }

  /// The chosen model isn't the one its added connection was checked with.
  var isUnchecked: Bool { chosen.added.map { $0.model != model } ?? false }

  /// Why the model chosen on an added connection failed its check. It may still be used: that is the owner's choice.
  var checkProblem: String? {
    failedCheck.flatMap { $0.connection == connection && $0.model == model ? $0.words : nil }
  }
  private var failedCheck: (connection: ConnectionID, model: String, words: String)?

  /// The window closes: nothing it started may change a choice now.
  func close() {
    unring()
    sample.close()
    ownVoice?.cancel()
    closeAddForm()
    cancelRecheck()
    cancelPlanWork()
    typeKey(for: nil)
  }

  /// Checks the model chosen on an added connection, as when it was added.
  func recheck() {
    guard var changed = chosen.added, rechecking == nil else { return }
    let store = keys(changed.id)
    changed.model = model
    rechecking = changed.id
    message = nil
    failedCheck = nil
    recheckTask = Task { [checkModel, changed] in
      let key = changed.takesKey ? await Task.detached { store.read() }.value : nil
      let outcome = await checkModel(changed, key)
      guard !Task.isCancelled else { return }
      rechecking = nil
      guard case .works(let pictures) = outcome else {
        if let words = outcome.words { failedCheck = (changed.id, changed.model, words) }
        return
      }
      guard let place = added.firstIndex(where: { $0.id == changed.id }) else { return }
      added[place].model = changed.model
      added[place].pictures = pictures
      let checked = added[place]
      saveBrain { $0.keep(checked) }
      message = "\(changed.model) works."
    }
  }

  func cancelRecheck() {
    recheckTask?.cancel()
    rechecking = nil
  }

  /// The connection being signed in to in the browser.
  private(set) var signingIn: ConnectionID?
  /// The plan whose program is being installed (plan 124), and how many bytes have come.
  private(set) var installing: ConnectionID?
  private(set) var arrived: Int64 = 0
  private var failedInstalls: Set<ConnectionID> = []
  private let openPage: @MainActor @Sendable (URL) -> Void
  private var planTask: Task<Void, Never>?

  /// How a plan stands, or what is being done about it.
  func detail(of row: ConnectionRow) -> String {
    if installing == row.id {
      return arrived > 0
        ? "Installing. \(arrived.formatted(.byteCount(style: .file))) is here. Keep this window open."
        : "Installing. This can take a few minutes. Keep this window open."
    }
    if signingIn == row.id { return "Finish signing in on the page in your browser. Sosia never sees it." }
    return hasFailed(row) ? "That didn't work. Try again, or get it from its maker's page." : row.detail
  }

  /// One plan is seen to at a time.
  var isSeeingToAPlan: Bool { installing != nil || signingIn != nil }

  /// Its program couldn't be installed, and still isn't there.
  func hasFailed(_ row: ConnectionRow) -> Bool {
    guard case .install = row.need else { return false }
    return failedInstalls.contains(row.id)
  }

  /// Has a plan's maker put its program on this Mac, or bring the newest, and goes on to signing in.
  func install(_ id: ConnectionID) {
    cancelPlanWork()
    let plan = Connections.with(id, in: connections)
    let before = connection
    (installing, arrived, message) = (id, 0, nil)
    failedInstalls.remove(id)
    planTask = Task {
      let isDone = await plan.install { bytes in
        Task { @MainActor in if self.installing == id { self.arrived = bytes } }
      }
      var state: PlanState?
      // Its first start can be slow: macOS looks the new program over.
      for _ in 0..<3 where isDone && state == nil && !Task.isCancelled { state = await plan.planState() }
      guard !Task.isCancelled else { return }
      (installing, planTask) = (nil, nil)
      // It is there, though it doesn't answer yet: signing in is next either way.
      if isDone, state == nil { state = .signedOut }
      if let state { catalog.set(state, on: id) }
      switch state {
      case .signedOut: signIn(to: id, insteadOf: before)
      case .ready:
        if connection == before { connection = id }
        message = "\(plan.program ?? plan.name) is ready."
      default: failedInstalls.insert(id)
      }
    }
  }

  /// Has a plan's program sign in, on a page in the browser. Once it is signed in, the connection is taken up, as a saved
  /// key's is, unless the one in use when the owner clicked, `insteadOf`, has changed.
  func signIn(to id: ConnectionID, insteadOf inUse: ConnectionID? = nil) {
    cancelPlanWork()
    let plan = Connections.with(id, in: connections)
    let (before, openPage) = (inUse ?? connection, openPage)
    signingIn = id
    message = "Finish signing in to \(plan.maker) in your browser."
    planTask = Task {
      let signedIn = await plan.signIn { page in Task { @MainActor in openPage(page) } }
      guard !Task.isCancelled else { return }
      signingIn = nil
      planTask = nil
      guard signedIn else {
        message = "\(plan.maker) didn't sign in. Try again."
        return
      }
      catalog.set(.ready(plan: nil), on: id)
      // The browser may have taken minutes: a choice made meanwhile stands.
      if connection == before { connection = id }
      message = "You're signed in to \(plan.maker)."
      checkPlans()
    }
  }

  /// Stops an install or a sign-in, with the program that was doing it.
  func cancelPlanWork() {
    guard let planTask else { return }
    planTask.cancel()
    message = nil
    // It may have come just before.
    checkPlans()
    (self.planTask, signingIn, installing) = (nil, nil, nil)
  }

  private func saveBrain(_ change: (inout SosiaSettings) -> Void) {
    var settings = store.settings
    change(&settings)
    store.settings = settings
    changed()
  }
}

nonisolated extension PermissionKind {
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
