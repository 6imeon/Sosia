import Foundation
import Safety
import Testing

@testable import SosiaApp

/// The apps the owner told Sosia never to look at (plan 65).
@MainActor struct HiddenAppsTests {
  let notes = URL(filePath: "/System/Applications/Notes.app")

  @Test func theToolsAlwaysLeaveOutPasswordManagersToo() {
    let setting = HiddenAppsSetting([HiddenApp(id: "com.example.diary", name: "JobDiary")])
    #expect(setting.current == Exclusions.all(adding: ["com.example.diary"]))
    setting.set([])
    #expect(setting.current == Exclusions.all(adding: []))
    #expect(!setting.current.isEmpty)
  }

  @Test func addingAnAppSavesItAndTellsTheToolsAtOnce() throws {
    let store = SettingsStore(defaults: try #require(UserDefaults(suiteName: "app.sosia.tests.\(UUID().uuidString)")))
    var told: [[HiddenApp]] = []
    let model = SettingsModel(
      store: store, keys: { _ in APIKeyStore(service: "app.sosia.tests.\(UUID().uuidString)") },
      loginItem: FakeLoginItem(), checkPermission: { _ in .granted }, hidden: { told.append($0) })
    // Twice, with something that isn't an app: added once.
    model.hideApps(at: [notes, notes, URL(filePath: "/usr/bin/true")])
    let hidden = [HiddenApp(id: "com.apple.Notes", name: "Notes")]
    #expect(store.settings.hiddenApps == hidden)
    #expect(told == [hidden])
    model.showAgain(hidden[0])
    #expect(store.settings.hiddenApps.isEmpty)
    #expect(told.last == [])
  }

  @Test func oneUnreadableEntryDoesntUnhideTheOthers() throws {
    let saved = #"{"hiddenApps": [{"id": "com.example.diary", "name": "JobDiary"}, {"nonsense": 1}]}"#
    let settings = try JSONDecoder().decode(SosiaSettings.self, from: Data(saved.utf8))
    #expect(settings.hiddenApps == [HiddenApp(id: "com.example.diary", name: "JobDiary")])
  }
}
