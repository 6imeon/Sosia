import Carbon.HIToolbox
import Foundation
import Overlay
import Safety
import Speaker
import Synchronization
import Testing

@testable import Brain
@testable import SosiaApp

struct DoubleTapTests {
  /// Feeds presses at `times` (seconds) and returns, per press, whether it completed a double tap.
  private func stops(_ times: [Double], window: Double = 1.0) -> [Bool] {
    var detector = DoubleTapDetector(window: window)
    return times.map { detector.press(at: $0) }
  }

  @Test func twoPressesInsideTheWindowStop() {
    #expect(stops([10.0, 10.9]) == [false, true])
  }

  @Test func twoPressesTooFarApartDoNot() {
    // The second press starts a new pair.
    #expect(stops([10.0, 11.2, 11.5]) == [false, false, true])
  }

  @Test func aThirdPressStartsAgain() {
    #expect(stops([0, 0.2, 0.4]) == [false, true, false])
  }

  @Test func resetForgetsThePress() {
    var detector = DoubleTapDetector()
    _ = detector.press(at: 0)
    detector.reset()
    let stopped = detector.press(at: 0.5)
    #expect(!stopped)
  }

  @Test func timeGoingBackwardsDoesNotStop() {
    #expect(stops([5, 4.5]) == [false, false])
  }
}

struct KeyComboTests {
  @Test func displaysControlSpace() {
    #expect(KeyCombo.controlSpace.display == "⌃Space")
    #expect(KeyCombo.escape.display == "Esc")
    #expect(KeyCombo.controlOptionM.display == "⌃⌥M")
    #expect(KeyCombo.controlOptionM.isAllowedAsHotKey)
  }

  @Test func namesOtherKeys() {
    #expect(KeyCombo(keyCode: UInt32(kVK_Return), modifiers: UInt32(cmdKey)).display == "⌘Return")
    #expect(KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: UInt32(optionKey | shiftKey)).display == "⌥⇧Tab")
    #expect(KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey)).display == "⌘A")
    #expect(KeyCombo(keyCode: UInt32(kVK_ANSI_Z), modifiers: 0).display == "Z")
    #expect(KeyCombo(keyCode: UInt32(kVK_F1), modifiers: 0).display == "Key \(kVK_F1)")
  }

  @Test func readsAKeyPressAsTheInputWatchSeesIt() {
    // Caps Lock and the keypad flag don't stop ⌃⌥M matching (plan 44).
    let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskAlphaShift, .maskNumericPad]
    #expect(KeyCombo(keyCode: Int64(kVK_ANSI_M), flags: flags) == .controlOptionM)
    #expect(KeyCombo(keyCode: Int64(kVK_ANSI_M), flags: [.maskControl]) != .controlOptionM)
    #expect(KeyCombo(keyCode: Int64(kVK_Space), flags: [.maskCommand, .maskShift]).display == "⇧⌘Space")
  }

  @Test func convertsModifiersToCocoaFlags() {
    #expect(KeyCombo.controlSpace.cocoaModifiers == 262_144)
    #expect(KeyCombo(keyCode: 49, modifiers: UInt32(cmdKey | shiftKey)).cocoaModifiers == (1 << 20 | 1 << 17))
  }

  @Test func refusesOptionOnlyShortcuts() {
    let space = UInt32(kVK_Space)
    #expect(!KeyCombo(keyCode: space, modifiers: UInt32(optionKey)).isAllowedAsHotKey)
    #expect(!KeyCombo(keyCode: space, modifiers: UInt32(optionKey | shiftKey)).isAllowedAsHotKey)
    #expect(KeyCombo(keyCode: space, modifiers: UInt32(optionKey | cmdKey)).isAllowedAsHotKey)
    #expect(KeyCombo.controlSpace.isAllowedAsHotKey)
  }

  /// A key Sosia presses matches its own shortcut by key and modifiers (plan 41).
  @Test func aKeySosiaPressesMatchesItsShortcut() {
    #expect(KeyCombo(KeyChord("space", [.ctrl])) == .controlSpace)
    #expect(KeyCombo(KeyChord("escape")) == .escape)
    #expect(KeyCombo(KeyChord("space")) != .controlSpace)
    #expect(KeyCombo(KeyChord("space", [.ctrl, .shift])) != .controlSpace)
    #expect(
      KeyCombo(KeyChord("tab", [.cmd, .alt]))
        == KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: UInt32(cmdKey | optionKey)))
    #expect(KeyCombo(KeyChord("nosuchkey")) == nil)
  }
}

/// Sosia's own shortcut is set aside while Sosia presses the same keys, then put back (plan 41). It uses
/// combinations nobody types (⌃⌥⇧⌘F19, F18) and its own id.
@Suite(.serialized)
struct OwnShortcutTests {
  static let combo = KeyCombo(keyCode: UInt32(kVK_F19), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
  static let other = KeyCombo(keyCode: UInt32(kVK_F18), modifiers: combo.modifiers)
  static let id: UInt32 = 900

  @Test func aShortcutIsSetAsideAndComesBack() throws {
    let center = HotKeyCenter.shared
    try center.register(Self.combo, id: Self.id) {}
    defer { center.unregister(id: Self.id) }
    #expect(HotKeyCenter.watch.isOwn(Self.combo))
    #expect(!HotKeyCenter.watch.isOwn(Self.other))
    // Another combination leaves it alone.
    #expect(center.setAside(Self.other).isEmpty)
    #expect(center.isRegistered(id: Self.id))
    let ids = center.setAside(Self.combo)
    #expect(ids == [Self.id])
    #expect(!center.isRegistered(id: Self.id))
    // Still Sosia's while aside, so a second press waits too.
    #expect(HotKeyCenter.watch.isOwn(Self.combo))
    center.restore(ids)
    #expect(center.isRegistered(id: Self.id))
  }

  /// Two presses close together: the shortcut comes back only when both are done.
  @Test func twoPressesHoldItOffUntilBothAreDone() throws {
    let center = HotKeyCenter.shared
    try center.register(Self.combo, id: Self.id) {}
    defer { center.unregister(id: Self.id) }
    let first = center.setAside(Self.combo)
    let second = center.setAside(Self.combo)
    #expect(second == [Self.id])
    center.restore(first)
    #expect(!center.isRegistered(id: Self.id))
    center.restore(second)
    #expect(center.isRegistered(id: Self.id))
  }

  @Test func aShortcutRemovedWhileAsideStaysRemoved() throws {
    let center = HotKeyCenter.shared
    try center.register(Self.combo, id: Self.id) {}
    let ids = center.setAside(Self.combo)
    center.unregister(id: Self.id)
    center.restore(ids)
    #expect(!center.isRegistered(id: Self.id))
    #expect(!HotKeyCenter.watch.isOwn(Self.combo))
  }

  /// Changed to another combination while aside: the new one works at once and the old one doesn't come back.
  /// Set again to the same one: it waits for the press, then comes back with the new action.
  @Test func aShortcutChangedWhileAsideKeepsTheChange() throws {
    let center = HotKeyCenter.shared
    try center.register(Self.combo, id: Self.id) {}
    defer { center.unregister(id: Self.id) }
    let ids = center.setAside(Self.combo)
    try center.register(Self.other, id: Self.id) {}
    #expect(center.isRegistered(id: Self.id))
    center.restore(ids)
    #expect(HotKeyCenter.watch.isOwn(Self.other))
    #expect(!HotKeyCenter.watch.isOwn(Self.combo))

    let again = center.setAside(Self.other)
    try center.register(Self.other, id: Self.id) {}
    #expect(!center.isRegistered(id: Self.id))
    center.restore(again)
    #expect(center.isRegistered(id: Self.id))
  }

  /// The wait ends when the press is seen, or at the cap; a cancelled caller doesn't cut it short.
  @Test func theWaitEndsOnArrivalOrTheCap() async {
    let watch = ShortcutWatch()
    watch.expect(80)
    let start = ContinuousClock.now
    Task {
      try? await Task.sleep(for: .milliseconds(30))
      watch.saw(80)
    }
    await watch.arrival(of: 80, cap: .seconds(2))
    #expect(ContinuousClock.now - start < .seconds(1))

    watch.expect(81)
    let capped = ContinuousClock.now
    let waiting = Task { await watch.arrival(of: 81, cap: .milliseconds(100)) }
    waiting.cancel()
    await waiting.value
    #expect(ContinuousClock.now - capped >= .milliseconds(100))
    #expect(!watch.isWaiting(for: 81))
  }
}

struct SettingsTests {
  private func freshDefaults() -> UserDefaults {
    let name = "app.sosia.tests.\(UUID().uuidString)"
    // The suite name is built from a UUID, so it is always valid.
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  @Test func defaultsMatchTheSpec() {
    let settings = SettingsStore(defaults: freshDefaults()).settings
    #expect(settings.wakeShortcut == .controlSpace)
    #expect(settings.muteShortcut == .controlOptionM)
    #expect(settings.pick(for: ClaudeCodeConnection()).model == "claude-opus-5-5")
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "low")
  }

  @Test func savesAndReads() {
    let defaults = freshDefaults()
    let store = SettingsStore(defaults: defaults)
    var settings = store.settings
    settings.setPick(ModelPick(model: "claude-a", effort: "medium"), for: .claudeCode)
    store.settings = settings
    #expect(SettingsStore(defaults: defaults).settings.pick(for: ClaudeCodeConnection()).effort == "medium")
  }

  @Test func missingKeysTakeDefaultsAndKeepTheRest() {
    let defaults = freshDefaults()
    defaults.set(Data(#"{"effort":"high"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
    #expect(settings.wakeShortcut == .controlSpace)
    // Nor, before plan 44, `muteShortcut`: ⌃⌥M.
    #expect(settings.muteShortcut == .controlOptionM)
    #expect(settings.pick(for: ClaudeCodeConnection()).model == "claude-opus-5-5")
    // Settings saved before plan 10 have no `welcomed`: the welcome is still due.
    #expect(!settings.welcomed)
    // Nor, before plan 11, `transcript`: the box stays off.
    #expect(!settings.transcript)
    // Nor, before plan 19, `replies`: Sosia speaks.
    #expect(settings.replies == .spoken)
    // Nor, before plan 22, `orbColour`: the orb stays blue.
    #expect(settings.orbColour == .blue)
    // Nor, before plan 28, `screenFence`: every screen.
    #expect(settings.screenFence == nil)
  }

  @Test func theScreenLimitIsSavedByIDWithItsName() {
    let defaults = freshDefaults()
    let store = SettingsStore(defaults: defaults)
    store.settings.screenFence = ScreenFence(id: 7, name: "LG UltraFine")
    #expect(SettingsStore(defaults: defaults).settings.screenFence == ScreenFence(id: 7, name: "LG UltraFine"))
    // A limit that won't read means every screen, and the rest stays.
    defaults.set(Data(#"{"effort":"high","screenFence":"left"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.screenFence == nil)
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
  }

  @Test func anOrbColourThisBuildDoesntKnowFallsBackAndKeepsTheRest() {
    let defaults = freshDefaults()
    defaults.set(Data(#"{"effort":"high","orbColour":"ultraviolet"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.orbColour == .blue)
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
    defaults.set(Data(#"{"orbColour":"teal"}"#.utf8), forKey: SettingsStore.key)
    #expect(SettingsStore(defaults: defaults).settings.orbColour == .teal)
  }

  @Test func aReplyModeThisBuildDoesntKnowFallsBackAndKeepsTheRest() {
    let defaults = freshDefaults()
    defaults.set(Data(#"{"effort":"high","replies":"telepathy"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.replies == .spoken)
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
    defaults.set(Data(#"{"replies":"on_screen"}"#.utf8), forKey: SettingsStore.key)
    #expect(SettingsStore(defaults: defaults).settings.replies == .onScreen)
  }

  @Test func theTranscriptSwitchSavesOnceAndFollowsChangesMadeElsewhere() {
    let defaults = freshDefaults()
    var shown: [Bool] = []
    let model = SettingsModel(
      store: SettingsStore(defaults: defaults),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted },
      transcript: { on in
        shown.append(on)
        SettingsStore(defaults: defaults).settings.transcript = on
      })
    #expect(!model.transcript)
    model.setTranscript(true)
    model.setTranscript(true)
    #expect(shown == [true])
    #expect(model.transcript)
    // The menu turns it off while the window is open: the switch follows, and turning it on again counts.
    SettingsStore(defaults: defaults).settings.transcript = false
    model.refresh()
    #expect(!model.transcript)
    model.setTranscript(true)
    #expect(shown == [true, true])
  }

  /// Off until the owner's click, which is saved and counts at once (plan 101).
  @Test func showingSosiaInRecordingsIsOffUntilTurnedOn() {
    let defaults = freshDefaults()
    var shown: [Bool] = []
    let model = SettingsModel(
      store: SettingsStore(defaults: defaults),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, recordings: { shown.append($0) })
    #expect(!model.inRecordings)
    model.setInRecordings(true)
    #expect(shown == [true])
    #expect(SettingsStore(defaults: defaults).settings.inRecordings)
  }

  /// A swatch saves the colour and shows it at once; picking the same one again does nothing (plan 22).
  @Test func anOrbColourSavesOnceAndShowsAtOnce() {
    let defaults = freshDefaults()
    var shown: [OrbColour] = []
    let model = SettingsModel(
      store: SettingsStore(defaults: defaults),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, colour: { shown.append($0) })
    #expect(model.orbColour == .blue)
    model.orbColour = .teal
    model.orbColour = .teal
    #expect(shown == [.teal])
    #expect(SettingsStore(defaults: defaults).settings.orbColour == .teal)
  }

  /// Approvals save, reach the tools at once, and fall back to the defaults when missing or unreadable (plan 23).
  @Test func approvalsSaveAndFallBack() {
    let defaults = freshDefaults()
    #expect(SettingsStore(defaults: defaults).settings.approvals == .standard)
    var used: [Approvals] = []
    let model = SettingsModel(
      store: SettingsStore(defaults: defaults),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, approvals: { used.append($0) })
    model.approvals[.messages] = .justDoIt
    #expect(used.count == 1)
    #expect(SettingsStore(defaults: defaults).settings.approvals[.messages] == .justDoIt)
    defaults.set(Data(#"{"effort":"high","approvals":"everything"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
    #expect(settings.approvals == .standard)
  }

  /// Claude Code's hook is added and taken out with a click in Settings, which counts as the owner's answer (plan 31).
  @Test func claudeCodesHookIsAddedAndRemovedInSettings() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    let saved = Mutex<[HookOffer.Answer]>([])
    let offer = HookOffer(answer: nil, hook: hook, saved: { answer in saved.withLock { $0.append(answer) } })
    let model = SettingsModel(
      store: SettingsStore(defaults: freshDefaults()),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, hookOffers: { [offer] })
    #expect(model.hookRows.first?.state == .absent)
    model.addHook(.claudeCode)
    #expect(model.hookRows.first?.state == .added)
    #expect(model.message?.contains("sessions started from now") == true)
    model.removeHook(.claudeCode)
    #expect(model.hookRows.first?.state == .absent)
    #expect(model.message == "Sosia's hook is out of Claude Code's settings file.")
    #expect(saved.withLock { $0 } == [.added, .declined])
    // A socket that doesn't open is said, not hidden.
    let closed = HookOffer(answer: nil, hook: hook, listen: { _ in false })
    let other = SettingsModel(
      store: SettingsStore(defaults: freshDefaults()),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, hookOffers: { [closed] })
    other.addHook(.claudeCode)
    #expect(other.message?.contains("couldn't open its socket") == true)
  }

  /// Settings lists the app guides research wrote, and deletes one (plan 32).
  @Test func appGuidesAreListedAndDeleted() throws {
    let scratch = try GuideScratch()
    try scratch.guides.save(key: "com.image-line.flstudio", app: "FL Studio", text: "F9 opens the mixer.", sources: [])
    let model = SettingsModel(
      store: SettingsStore(defaults: freshDefaults()),
      keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, guides: scratch.guides)
    #expect(model.guideList.map(\.app) == ["FL Studio"])
    model.deleteGuide("com.image-line.flstudio")
    #expect(model.guideList.isEmpty)
    #expect(scratch.guides.read("com.image-line.flstudio") == nil)
  }

  /// Settings turns the notebook on and off, lists its lines and deletes them (plan 68).
  @Test func theNotebookIsSwitchedListedAndDeleted() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let notebook = NotebookSetting(on: false, book: Notebook(file: folder.appending(path: "Notebook.md")))
    try notebook.book.add(.init(kind: .fact, text: "One"))
    try notebook.book.add(.init(kind: .fact, text: "Two"))
    let store = SettingsStore(defaults: freshDefaults())
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, notebook: { notebook })
    #expect(!model.notebookOn)
    #expect(model.notebookLines.map(\.text) == ["One", "Two"])
    model.setNotebook(true)
    #expect(notebook.isOn && store.settings.notebook)
    model.forget(model.notebookLines[0])
    #expect(notebook.lines.map(\.text) == ["Two"])
    model.forgetEverything()
    #expect(model.notebookLines.isEmpty && !FileManager.default.fileExists(atPath: notebook.book.file.path))
  }

  @Test func claudeCodeStaysTheDefaultAndFastModeIsOff() {
    let settings = SettingsStore(defaults: freshDefaults()).settings
    #expect(settings.connection == .claudeCode)
    #expect(!settings.pick(for: ClaudeAPIConnection()).fast)
  }

  @Test func theConnectionSavesAndAnUnknownOneFallsBack() {
    let defaults = freshDefaults()
    let store = SettingsStore(defaults: defaults)
    store.settings.connection = .claudeAPI
    #expect(SettingsStore(defaults: defaults).settings.connection == .claudeAPI)
    defaults.set(Data(#"{"brain":"carrier-pigeon","effort":"high"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(Connections.with(settings.connection).id == .claudeCode)
    #expect(settings.pick(for: ClaudeCodeConnection()).effort == "high")
    #expect(settingsModel(defaults).connection == .claudeCode)
  }

  /// One model for both brains, as saved before plan 47: each keeps it.
  @Test func settingsSavedBeforeConnectionsCarryOver() {
    let defaults = freshDefaults()
    let old = #"{"brain":"claude-api","model":"claude-fable-5-1","effort":"medium","fast":true,"name":"Nova"}"#
    defaults.set(Data(old.utf8), forKey: SettingsStore.key)
    let store = SettingsStore(defaults: defaults)
    let pick = ModelPick(model: "claude-fable-5-1", effort: "medium", fast: true)
    #expect(store.settings.connection == .claudeAPI)
    #expect(store.settings.pick(for: ClaudeAPIConnection()) == pick)
    #expect(store.settings.pick(for: ClaudeCodeConnection()) == pick)
    // Saved again in the new form, it reads the same.
    store.settings.name = "Vega"
    let again = SettingsStore(defaults: defaults).settings
    #expect(again.connection == .claudeAPI)
    #expect(again.pick(for: ClaudeAPIConnection()) == pick)
  }

  @Test func eachConnectionRemembersItsOwnChoices() {
    let defaults = freshDefaults()
    let model = settingsModel(defaults, catalog: planCatalog())
    model.effort = "medium"
    model.connection = .claudeAPI
    #expect(model.effort == "low")
    model.model = "claude-other"
    model.connection = .claudeCode
    #expect(model.effort == "medium")
    #expect(model.model == "claude-opus-5-5")
    let saved = SettingsStore(defaults: defaults).settings
    #expect(saved.pick(for: ClaudeAPIConnection()).model == "claude-other")
  }

  /// A settings model on throwaway defaults, a fake login item and every permission granted, unless given.
  private func settingsModel(
    _ defaults: UserDefaults, keys: APIKeyStore = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)"),
    loginItem: FakeLoginItem = FakeLoginItem(),
    checkPermission: @escaping (PermissionKind) -> PermissionState = { _ in .granted },
    shortcut: @escaping () -> KeyCombo? = { .controlSpace }, muteFailed: @escaping () -> Bool = { false },
    quietFailed: @escaping () -> Set<UInt32> = { [] }, changed: @escaping () -> Void = {},
    catalog: ModelCatalog = ModelCatalog(defaults: nil),
    loadList: @escaping (ConnectionID, Bool) -> Void = { _, _ in }
  ) -> SettingsModel {
    SettingsModel(
      store: SettingsStore(defaults: defaults), keys: { _ in keys }, loginItem: loginItem,
      checkPermission: checkPermission,
      shortcut: shortcut, muteFailed: muteFailed, quietFailed: quietFailed, changed: changed, catalog: catalog,
      loadList: loadList)
  }

  /// Claude Code's list as the CLI gives it, cut short (research model-list.md §1).
  private func planCatalog() -> ModelCatalog {
    let catalog = ModelCatalog(defaults: nil)
    let models = [
      ModelInfo(value: "claude-opus-5-5", label: "Opus 5.5", efforts: Effort.allCases),
      ModelInfo(value: "claude-fable-5-1", label: "Fable 5.1", efforts: Effort.allCases),
      ModelInfo(value: "claude-haiku-4-5-20251001", label: "Haiku 4.5"),
      ModelInfo(value: "claude-opus-4-6", label: "Opus 4.6", efforts: [.low, .high, .max]),
    ]
    catalog.set(models, on: .claudeCode)
    return catalog
  }

  @Test func theSettingsWindowSavesAtOnceAndForgetsTheTypedKey() {
    let defaults = freshDefaults()
    let keys = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")
    defer { try? keys.remove() }
    var changes = 0
    let model = settingsModel(defaults, keys: keys, changed: { changes += 1 })
    #expect(!model.hasKey)
    model.connection = .claudeAPI
    model.fast = true
    // Each saved change is passed on, so the next wake makes the brain they choose.
    #expect(changes == 2)
    #expect(SettingsStore(defaults: defaults).settings.connection == .claudeAPI)
    #expect(SettingsStore(defaults: defaults).settings.pick(for: ClaudeAPIConnection()).fast)
    model.typeKey(for: .claudeAPI)
    model.keyField = "not a key"
    model.saveKey()
    #expect(!model.hasKey)
    #expect(model.keyField.isEmpty)
    model.typeKey(for: .claudeAPI)
    model.keyField = "test-key"
    model.saveKey()
    #expect(model.hasKey)
    #expect(model.keyField.isEmpty)
    #expect(keys.read() == "test-key")
    model.removeKey()
    #expect(!model.hasKey)
    #expect(keys.read() == nil)
  }

  @Test func modelEffortAndVoiceSaveAndOnlyTheBrainOnesAreTold() {
    let defaults = freshDefaults()
    var changes = 0
    let model = settingsModel(defaults, changed: { changes += 1 }, catalog: planCatalog())
    #expect(
      model.models.map(\.id) == ["claude-opus-5-5", "claude-fable-5-1", "claude-haiku-4-5-20251001", "claude-opus-4-6"])
    #expect(model.models.first?.label == "Opus 5.5")
    #expect(model.modelsNote == nil)
    #expect(model.efforts == ["low", "medium", "high"])
    model.model = "claude-fable-5-1"
    model.effort = "medium"
    model.voice = .apple
    #expect(changes == 2)
    // The same value again is no change: the brain isn't made again for nothing.
    model.model = "claude-fable-5-1"
    model.effort = "medium"
    #expect(changes == 2)
    let saved = SettingsStore(defaults: defaults).settings
    #expect(saved.pick(for: ClaudeCodeConnection()) == ModelPick(model: "claude-fable-5-1", effort: "medium"))
    #expect(saved.voice == "apple")
    #expect(saved.voiceChoice == .apple)
  }

  /// "phonon" was Maeve, saved with every setting before plan 45; the owner wants the new voice in its place.
  @Test(arguments: [
    (#"{}"#, VoiceChoice.deepCalmMan), (#"{"voice":"phonon"}"#, .deepCalmMan), (#"{"voice":"maeve"}"#, .maeve),
    (#"{"voice":"lowCalmWoman"}"#, .lowCalmWoman), (#"{"voice":"apple"}"#, .apple),
  ])
  func aSavedVoiceIsKeptAndTheOldPhononOneMovesToTheStandard(json: String, choice: VoiceChoice) throws {
    #expect(try JSONDecoder().decode(SosiaSettings.self, from: Data(json.utf8)).voiceChoice == choice)
  }

  @Test func aSavedModelOutsideTheListIsStillShownAndMarked() {
    let defaults = freshDefaults()
    SettingsStore(defaults: defaults).settings.setPick(ModelPick(model: "claude-haiku-5-5"), for: .claudeCode)
    let listed = settingsModel(defaults, catalog: planCatalog())
    #expect(listed.models.last?.id == "claude-haiku-5-5")
    #expect(listed.models.last?.label == "claude-haiku-5-5 (not offered now)")
    // Before any list has come, it is just shown, with a note.
    let unlisted = settingsModel(defaults)
    #expect(unlisted.models.map(\.label) == ["claude-haiku-5-5"])
    #expect(unlisted.modelsNote != nil)
  }

  @Test func theEffortsFollowTheModel() {
    let defaults = freshDefaults()
    let model = settingsModel(defaults, catalog: planCatalog())
    model.model = "claude-opus-4-6"
    #expect(model.efforts == ["low", "high"])
    model.model = "claude-haiku-4-5-20251001"
    #expect(model.efforts.isEmpty)
    // A model the account doesn't list gets the usual three.
    model.model = "claude-new-model"
    #expect(model.efforts == ["low", "medium", "high"])
    // A model without the saved effort moves it to its nearest, so the window shows what is sent.
    model.model = "claude-opus-5-5"
    model.effort = "medium"
    model.model = "claude-opus-4-6"
    #expect(model.effort == "low")
    #expect(SettingsStore(defaults: defaults).settings.pick(for: ClaudeCodeConnection()).effort == "low")
  }

  @Test func theAPIPathOffersTheKeysModelsAndFetchesThem() throws {
    let defaults = freshDefaults()
    let keys = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")
    var loads: [Bool] = []
    let model = settingsModel(defaults, keys: keys, catalog: planCatalog(), loadList: { loads.append($1) })
    model.connection = .claudeAPI
    // No key yet: nothing to fetch with.
    #expect(loads.isEmpty)
    #expect(model.modelsNote == "Save a key to see its models.")
    model.typeKey(for: .claudeAPI)
    model.keyField = "test-key"
    model.saveKey()
    #expect(loads == [true])
    model.refresh()
    #expect(loads == [true, false])
    #expect(model.modelsNote == "Your key's models are loading.")
    model.removeKey()
  }

  /// A catalogue whose key's list comes from `get`.
  private func keyCatalog(_ get: @escaping APIGet) -> ModelCatalog {
    ModelCatalog(defaults: nil, connections: [ClaudeCodeConnection(), ClaudeAPIConnection(get: get)])
  }

  @Test func aNewOrRemovedKeyClearsTheOldKeysList() async {
    let keys = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")
    let catalog = keyCatalog { _, _ in (200, Data(Self.onePage.utf8)) }
    await catalog.refresh(.claudeAPI, key: { "old" })
    #expect(!catalog.models(on: .claudeAPI).isEmpty)
    let model = settingsModel(freshDefaults(), keys: keys, catalog: catalog)
    model.typeKey(for: .claudeAPI)
    model.keyField = "new-key"
    model.saveKey()
    // Saving a key takes up its connection.
    #expect(model.connection == .claudeAPI)
    #expect(catalog.models(on: .claudeAPI).isEmpty)
    await catalog.refresh(.claudeAPI, key: { "new" })
    #expect(!catalog.models(on: .claudeAPI).isEmpty)
    model.removeKey()
    #expect(catalog.models(on: .claudeAPI).isEmpty)
    // Without its key it can't be used, so the first that is ready takes over.
    #expect(model.connection == .claudeCode)
  }

  @Test func aFailedFetchSaysWhyAndIsTriedAgain() async {
    let keys = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")
    let status = Mutex(401)
    let fetched = Mutex(0)
    let catalog = keyCatalog { _, _ in
      fetched.withLock { $0 += 1 }
      return (status.withLock { $0 }, Data(Self.onePage.utf8))
    }
    let model = settingsModel(freshDefaults(), keys: keys, catalog: catalog)
    model.typeKey(for: .claudeAPI)
    model.keyField = "test-key"
    model.saveKey()
    await catalog.refresh(.claudeAPI, key: { "k" }, force: true)
    #expect(model.modelsNote == "The API refused the key, so its models can't be listed.")
    // Within the minute, a normal refresh waits; a forced one goes, and success clears the note.
    status.withLock { $0 = 200 }
    await catalog.refresh(.claudeAPI, key: { "k" })
    #expect(fetched.withLock { $0 } == 1)
    await catalog.refresh(.claudeAPI, key: { "k" }, force: true)
    #expect(model.modelsNote == nil)
    #expect(ModelCatalog.problem(status: 500).contains("500"))
    model.removeKey()
  }

  @Test func aFetchForARemovedKeySaysNothing() async {
    let started = Mutex(false)
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let catalog = keyCatalog { _, _ in
      started.withLock { $0 = true }
      for await _ in gate { break }
      return (200, Data(Self.onePage.utf8))
    }
    let fetch = Task { await catalog.refresh(.claudeAPI, key: { "old" }) }
    while !started.withLock({ $0 }) { await Task.yield() }
    catalog.forget(.claudeAPI)
    open.yield()
    await fetch.value
    #expect(catalog.models(on: .claudeAPI).isEmpty)
  }

  @Test func aForcedFetchAskedForMeanwhileRunsAfter() async {
    let fetches = Mutex(0)
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let catalog = keyCatalog { _, _ in
      let count = fetches.withLock { fetches in
        fetches += 1
        return fetches
      }
      if count == 1 { for await _ in gate { break } }
      return (200, Data(Self.onePage.utf8))
    }
    let first = Task { await catalog.refresh(.claudeAPI, key: { "k" }) }
    while fetches.withLock({ $0 }) == 0 { await Task.yield() }
    await catalog.refresh(.claudeAPI, key: { "k" }, force: true)
    open.yield()
    await first.value
    #expect(fetches.withLock { $0 } == 2)
  }

  private nonisolated static let onePage =
    #"{"data":[{"id":"claude-a","display_name":"A","capabilities":{"image_input":{"supported":true},"thinking":{"types":{"adaptive":{"supported":true}}}}}],"has_more":false}"#

  @Test func fastModeIsOfferedOnAnyModel() {
    let model = settingsModel(freshDefaults(), catalog: planCatalog())
    model.model = "claude-fable-5-1"
    model.fast = true
    // Only a model that refused it gets the note, and none has here.
    #expect(model.fastNote == nil)
    #expect(!SosiaSettings().pick(for: ClaudeAPIConnection()).fast)
  }

  @Test func theEffortSentFollowsWhatTheAccountSays() {
    func effort(_ known: ModelInfo?) -> Effort? {
      BrainRequest(pick: ModelPick(model: "claude-x", effort: "medium"), known: known).effort
    }
    #expect(effort(nil) == .medium)
    #expect(effort(ModelInfo(value: "claude-x", label: "X")) == nil)
    #expect(effort(ModelInfo(value: "claude-x", label: "X", efforts: [.low])) == .low)
    #expect(effort(ModelInfo(value: "claude-x", label: "X", efforts: [.low, .medium])) == .medium)
  }

  @Test func theModelListsAndUsageAreKeptBetweenLaunches() {
    let defaults = freshDefaults()
    let models = [ModelInfo(value: "claude-opus-5-5", label: "Opus 5.5", efforts: [.low])]
    let week = UsageWindow(minutes: 10_080, used: 0.34, resetsAt: Date(timeIntervalSinceNow: 3600))
    let past = UsageWindow(minutes: 300, used: 0.9, resetsAt: Date(timeIntervalSinceNow: -60))
    let first = ModelCatalog(defaults: defaults)
    first.set(models, on: .claudeCode)
    first.set(PlanUsage(status: .allowed, windows: [past, week]), on: .claudeCode)
    let again = ModelCatalog(defaults: defaults)
    #expect(again.models(on: .claudeCode) == models)
    #expect(again.entry(for: "claude-opus-5-5", on: .claudeCode)?.label == "Opus 5.5")
    #expect(again.entry(for: "claude-opus-5-5", on: .claudeAPI) == nil)
    // A limit that has started afresh since says nothing now.
    #expect(again.usage(on: .claudeCode).map(\.minutes) == [10_080])
    #expect(again.usage(on: .claudeAPI).isEmpty)
    // An empty list never replaces one.
    again.set([], on: .claudeCode)
    #expect(again.models(on: .claudeCode) == models)
  }

  /// The two lists as saved before plan 47.
  @Test func listsSavedBeforeConnectionsCarryOver() {
    let defaults = freshDefaults()
    let old =
      #"{"claudeCode":[{"value":"claude-a","label":"A","description":"","efforts":["low"]}],"claudeAPI":[{"value":"claude-b","label":"B","description":"","efforts":[]}]}"#
    defaults.set(Data(old.utf8), forKey: ModelCatalog.key)
    let catalog = ModelCatalog(defaults: defaults)
    #expect(catalog.models(on: .claudeCode).map(\.value) == ["claude-a"])
    #expect(catalog.models(on: .claudeAPI).map(\.value) == ["claude-b"])
  }

  @Test func aKeysListIsFetchedAtMostEveryTenMinutesUnlessForced() async {
    let fetches = Mutex(0)
    let catalog = keyCatalog { _, _ in
      fetches.withLock { $0 += 1 }
      return (200, Data(Self.onePage.utf8))
    }
    await catalog.refresh(.claudeAPI, key: { "k" })
    #expect(catalog.models(on: .claudeAPI).map(\.value) == ["claude-a"])
    #expect(catalog.models(on: .claudeAPI).first?.efforts == [])
    await catalog.refresh(.claudeAPI, key: { "k" })
    #expect(fetches.withLock { $0 } == 1)
    await catalog.refresh(.claudeAPI, key: { "k" }, force: true)
    #expect(fetches.withLock { $0 } == 2)
    // Without a key nothing is fetched, and nor is a plan's list.
    await catalog.refresh(.claudeAPI, key: { nil }, force: true)
    await catalog.refresh(.claudeCode, key: { "k" }, force: true)
    #expect(fetches.withLock { $0 } == 2)
  }

  @Test func startAtLoginShowsWhatTheSystemSays() {
    let item = FakeLoginItem()
    let model = settingsModel(freshDefaults(), loginItem: item)
    #expect(!model.startAtLogin)
    item.next = .needsApproval
    model.setStartAtLogin(true)
    #expect(model.loginState == .needsApproval)
    #expect(model.startAtLogin)
    item.fails = true
    model.setStartAtLogin(false)
    #expect(model.message != nil)
    #expect(model.loginState == .needsApproval)
  }

  @Test func aFailedRegisterThatNeedsApprovalIsNotAnError() {
    let item = FakeLoginItem()
    item.fails = true
    item.state = .needsApproval
    let model = settingsModel(freshDefaults(), loginItem: item)
    model.setStartAtLogin(true)
    #expect(model.message == nil)
    #expect(model.loginState == .needsApproval)
  }

  @Test func thePermissionsAreListedWithTheirState() {
    var state = PermissionState.notDetermined
    let model = settingsModel(freshDefaults(), checkPermission: { $0 == .microphone ? state : .granted })
    // Input Monitoring only when macOS wants it (plan 79).
    #expect(model.permissions.map(\.kind) == [.microphone, .accessibility, .screenRecording])
    #expect(model.permissions.first?.state == .notDetermined)
    state = .granted
    model.refresh()
    #expect(model.permissions.allSatisfy { $0.state == .granted })
  }

  @Test func theWelcomeShowsOnceAndIsMarkedSeen() {
    let defaults = freshDefaults()
    #expect(!SettingsStore(defaults: defaults).settings.welcomed)
    let first = settingsModel(defaults)
    #expect(first.welcome)
    #expect(SettingsStore(defaults: defaults).settings.welcomed)
    first.hideWelcome()
    #expect(!first.welcome)
    #expect(!settingsModel(defaults).welcome)
  }

  @Test func theShortcutsSectionListsEachShortcutOrWhyItDoesNotWork() {
    let rows = settingsModel(freshDefaults()).shortcutRows
    #expect(
      rows.map(\.action)
        == ["Wake or sleep", "Mute or unmute, while awake", "Type to Sosia", "Hold to talk", "Stop at once"])
    #expect(
      rows.map(\.caps) == [["⌃", "Space"], ["⌃", "⌥", "M"], ["⌃", "⌥", "W"], ["⌃", "⌥", "H"], ["Esc", "Esc"]])
    #expect(rows.allSatisfy { $0.problem == nil })
    let taken = settingsModel(
      freshDefaults(), shortcut: { nil }, muteFailed: { true }, quietFailed: { [HotKeyCenter.ID.hold] }
    )
    .shortcutRows
    #expect(taken[0].problem?.contains("menu bar") == true)
    #expect(taken[1].problem == "⌃⌥M didn't work; another app may use it")
    #expect(taken[2].problem == nil)
    #expect(taken[3].problem == "⌃⌥H didn't work; another app may use it")
  }

  @Test func theWakeHintNamesTheShortcutThatWorks() {
    #expect(settingsModel(freshDefaults()).wakeHint.contains(KeyCombo.controlSpace.display))
    #expect(settingsModel(freshDefaults(), shortcut: { nil }).wakeHint.contains("menu bar"))
  }

  @Test func theAPIChoiceMakesThePathBBrain() async throws {
    let store = SettingsStore(defaults: freshDefaults())
    store.settings.connection = .claudeAPI
    let brain = try await Talk.makeBrain(store, ModelCatalog(defaults: nil), host: NoTools())
    #expect(brain is ClaudeAPIBrain)
  }

  @Test func everyConductorToolButALookOrTheWaitMayEndATurnSilently() {
    let names = ["click", "ui_snapshot", "type", "screenshot", "wait_for_user", "reply"]
    #expect(SosiaToolHost.terminalTools(names) == ["click", "type", "reply"])
    func configuration(_ purpose: BrainPurpose) -> ClaudeCodeBrain.Configuration {
      let recipe = Talk.recipe(
        SettingsStore(defaults: freshDefaults()), ModelCatalog(defaults: nil), purpose: purpose, tools: names)
      return ClaudeCodeConnection.configuration(recipe.request)
    }
    #expect(configuration(.talk).terminalTools.count == 3)
    #expect(configuration(.task).terminalTools.isEmpty)
    #expect(configuration(.research).terminalTools.isEmpty)
    #expect(configuration(.research).webTools == .searchAndFetch)
    #expect(configuration(.fares).webTools == .search && configuration(.fares).maxTurns == BrainPurpose.fareTurns)
  }

  @Test func badDataFallsBackToDefaults() {
    let defaults = freshDefaults()
    defaults.set(Data("not json".utf8), forKey: SettingsStore.key)
    #expect(SettingsStore(defaults: defaults).settings == SosiaSettings())
  }
}

@MainActor
struct SessionTests {
  @Test func togglesAndReportsChanges() {
    let session = Session()
    var seen: [SessionState] = []
    session.onChange = { seen.append($0) }
    session.toggle()
    session.wake()  // Already awake: no change reported.
    session.toggle()
    #expect(seen == [.awake, .asleep])
    #expect(session.state == .asleep)
  }
}

@Test func readsFlagValues() {
  #expect(SosiaApp.value(after: "--diagnose-out", in: ["Sosia", "--diagnose", "--diagnose-out", "/x"]) == "/x")
  #expect(SosiaApp.value(after: "--diagnose-out", in: ["Sosia", "--diagnose-out"]) == nil)
}

struct SystemShortcutTests {
  private func entry(enabled: Bool, parameters: [Int]? = [32, 49, 262_144]) -> [String: Any] {
    var entry: [String: Any] = ["enabled": enabled]
    if let parameters { entry["value"] = ["parameters": parameters, "type": "standard"] }
    return entry
  }

  @Test func clashesWhenOnAndBoundToControlSpace() {
    #expect(SystemShortcuts.clash(entry: entry(enabled: true), combo: .controlSpace) == true)
  }

  @Test func noClashWhenOffOrRebound() {
    #expect(SystemShortcuts.clash(entry: entry(enabled: false), combo: .controlSpace) == false)
    let rebound = entry(enabled: true, parameters: [32, 49, 1_048_576])  // ⌘Space
    #expect(SystemShortcuts.clash(entry: rebound, combo: .controlSpace) == false)
  }

  @Test func unknownWhenNotRecorded() {
    #expect(SystemShortcuts.clash(entry: nil, combo: .controlSpace) == nil)
  }

  @Test func enabledButUnreadableCountsAsAClash() {
    #expect(SystemShortcuts.clash(entry: entry(enabled: true, parameters: nil), combo: .controlSpace) == true)
  }
}

struct PermissionsTests {
  @Test func everyPermissionOpensItsPrivacyPane() {
    let anchors: [PermissionKind: String] = [
      .microphone: "Privacy_Microphone", .screenRecording: "Privacy_ScreenCapture",
      .accessibility: "Privacy_Accessibility", .inputMonitoring: "Privacy_ListenEvent",
    ]
    for kind in PermissionKind.allCases {
      let url = kind.settingsURL?.absoluteString ?? ""
      #expect(url.hasPrefix("x-apple.systempreferences:com.apple.preference.security?"))
      #expect(url.hasSuffix(anchors[kind] ?? "missing"))
    }
  }
}

@MainActor
@Test func diagnoseReportRoundTrips() throws {
  let report = DiagnoseReport(
    bundleID: "app.sosia.Sosia", version: "0.1.0", build: "abc", permissions: ["microphone": "granted"],
    settings: SosiaSettings(), inputSourceShortcutClash: nil, signingRequirement: nil,
    screens: [.init(frame: [0, 0, 10, 10], visibleFrame: [0, 0, 10, 9], safeAreaTop: 0, scale: 2)])
  let decoded = try JSONDecoder().decode(DiagnoseReport.self, from: try report.json())
  #expect(decoded.bundleID == "app.sosia.Sosia")
  #expect(decoded.permissions == ["microphone": "granted"])
  #expect(decoded.screens.first?.scale == 2)
}

/// A host with no tools, for making a brain without running one.
nonisolated final class NoTools: ToolHost {
  var tools: [ToolSpec] { [] }
  func call(_ call: ToolCall) async -> ToolResult { .error("none") }
}

/// Stands in for the system's login items.
final class FakeLoginItem: LoginItem {
  var state: LoginItemState = .off
  /// The state after the next successful change; by default, what was asked for.
  var next: LoginItemState?
  var fails = false

  func set(_ on: Bool) throws {
    struct Refused: Error {}
    if fails { throw Refused() }
    state = next ?? (on ? .on : .off)
    next = nil
  }

  func openSystemSettings() {}
}
