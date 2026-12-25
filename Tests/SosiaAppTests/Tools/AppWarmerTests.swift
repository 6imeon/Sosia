import AXKit
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

struct AppWarmerTests {
  nonisolated static let apps = [
    AppInfo(pid: 1, bundleID: "com.google.Chrome", name: "Google Chrome"),
    AppInfo(pid: 2, bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
    AppInfo(pid: 3, bundleID: "com.microsoft.VSCode", name: "Code"),
    AppInfo(pid: 4, bundleID: "com.apple.Notes", name: "Notes"),
    AppInfo(pid: 5, bundleID: "com.example.tv", name: "TV"),
  ]

  static func named(_ words: String) -> [pid_t] { AppWarmer.named(in: words, among: apps).map(\.pid) }

  @Test func findsAppsNamedAsWholeWords() {
    #expect(Self.named("open slack and reply to Sam") == [2])
    #expect(Self.named("In Google Chrome, find the tab") == [1])
    // A vendor's app answers to its own name.
    #expect(Self.named("switch to chrome.") == [1])
    #expect(Self.named("what's in my notes, and in Slack?") == [2, 4])
  }

  @Test func ignoresPartsOfWordsAndShortNames() {
    #expect(Self.named("slacken the rope").isEmpty)
    #expect(Self.named("the decoder").isEmpty)
    // Two letters is too little to go on.
    #expect(Self.named("turn on the tv").isEmpty)
    #expect(AppWarmer.names(for: "Google Chrome") == ["google chrome", "chrome"])
    #expect(AppWarmer.names(for: "Microsoft Word") == ["microsoft word", "word"])
  }

  @Test func warmsEachAppOncePerSessionAndOnlyWhileAwake() async throws {
    let warmed = Mutex<[pid_t]>([])
    let stillAfter = Mutex<[Bool]>([])
    let warmer = AppWarmer(running: { Self.apps }) { app, still in
      warmed.withLock { $0.append(app.pid) }
      stillAfter.withLock { $0.append(still()) }
    }
    warmer.heard("open slack")
    try await Task.sleep(for: .milliseconds(30))
    #expect(warmed.withLock { $0 }.isEmpty)

    warmer.wake()
    warmer.heard("open slack")
    warmer.heard("open slack and chrome")
    try await Task.sleep(for: .milliseconds(30))
    #expect(warmed.withLock { $0 }.sorted() == [1, 2])
    #expect(stillAfter.withLock { $0 } == [true, true])

    // A new session warms again.
    warmer.sleep()
    warmer.wake()
    warmer.heard("slack")
    try await Task.sleep(for: .milliseconds(30))
    #expect(warmed.withLock { $0 }.filter { $0 == 2 }.count == 2)
  }

  @Test func aWarmThatLandsAfterSleepIsTold() async throws {
    let still = Mutex<(@Sendable () -> Bool)?>(nil)
    let warmer = AppWarmer(running: { Self.apps }) { _, check in still.withLock { $0 = check } }
    warmer.wake()
    warmer.heard("slack")
    try await Task.sleep(for: .milliseconds(30))
    let check = try #require(still.withLock { $0 })
    #expect(check())
    warmer.sleep()
    #expect(!check())
  }
}
