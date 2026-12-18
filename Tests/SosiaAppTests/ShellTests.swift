import Brain
import Carbon.HIToolbox
import Foundation
import Testing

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
  }

  @Test func namesOtherKeys() {
    #expect(KeyCombo(keyCode: UInt32(kVK_Return), modifiers: UInt32(cmdKey)).display == "⌘Return")
    #expect(KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: UInt32(optionKey | shiftKey)).display == "⌥⇧Tab")
    #expect(KeyCombo(keyCode: 0, modifiers: 0).display == "Key 0")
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
    #expect(settings.model == "claude-opus-5-5")
    #expect(settings.effort == "low")
  }

  @Test func savesAndReads() {
    let defaults = freshDefaults()
    let store = SettingsStore(defaults: defaults)
    var settings = store.settings
    settings.effort = "medium"
    store.settings = settings
    #expect(SettingsStore(defaults: defaults).settings.effort == "medium")
  }

  @Test func missingKeysTakeDefaultsAndKeepTheRest() {
    let defaults = freshDefaults()
    defaults.set(Data(#"{"effort":"high"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.effort == "high")
    #expect(settings.wakeShortcut == .controlSpace)
    #expect(settings.model == "claude-opus-5-5")
  }

  @Test func claudeCodeStaysTheDefaultBrainAndFastModeIsOff() {
    let settings = SettingsStore(defaults: freshDefaults()).settings
    #expect(settings.brain == .claudeCode)
    #expect(!settings.fast)
  }

  @Test func theBrainChoiceSavesAndAnUnknownOneFallsBack() {
    let defaults = freshDefaults()
    let store = SettingsStore(defaults: defaults)
    store.settings.brain = .claudeAPI
    store.settings.fast = true
    #expect(SettingsStore(defaults: defaults).settings.brain == .claudeAPI)
    #expect(SettingsStore(defaults: defaults).settings.fast)
    defaults.set(Data(#"{"brain":"carrier-pigeon","effort":"high"}"#.utf8), forKey: SettingsStore.key)
    let settings = SettingsStore(defaults: defaults).settings
    #expect(settings.brain == .claudeCode)
    #expect(settings.effort == "high")
  }

  @Test func theSettingsWindowSavesAtOnceAndForgetsTheTypedKey() {
    let defaults = freshDefaults()
    let keys = APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)")
    defer { try? keys.remove() }
    var changes = 0
    let model = SettingsModel(store: SettingsStore(defaults: defaults), keys: keys) { changes += 1 }
    #expect(!model.hasKey)
    model.brain = .claudeAPI
    model.fast = true
    // Each saved change is passed on, so the next wake makes the brain they choose.
    #expect(changes == 2)
    #expect(SettingsStore(defaults: defaults).settings.brain == .claudeAPI)
    #expect(SettingsStore(defaults: defaults).settings.fast)
    model.keyField = "not a key"
    model.saveKey()
    #expect(!model.hasKey)
    #expect(model.keyField.isEmpty)
    model.keyField = "test-key"
    model.saveKey()
    #expect(model.hasKey)
    #expect(model.keyField.isEmpty)
    #expect(keys.read() == "test-key")
    model.removeKey()
    #expect(!model.hasKey)
    #expect(keys.read() == nil)
  }

  @Test func theAPIChoiceMakesThePathBBrain() async throws {
    var settings = SosiaSettings()
    settings.brain = .claudeAPI
    let brain = try await Talk.makeBrain(settings: settings, host: NoTools())
    #expect(brain is ClaudeAPIBrain)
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
nonisolated private final class NoTools: ToolHost {
  var tools: [ToolSpec] { [] }
  func call(_ call: ToolCall) async -> ToolResult { .error("none") }
}
