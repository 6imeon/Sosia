import Foundation
import Synchronization
import Testing

@testable import Hands

/// Doing things without clicking (plan 73).
@Suite(.timeLimit(.minutes(1)))
struct DoorTests {
  @Test func aCommandRunsWithoutAShellAndGivesWhatItPrints() async throws {
    let said = try await ChildRun.run("/bin/echo", ["$HOME; ls", "two"], limit: .seconds(5), isStopped: { false })
    #expect(said == .init(status: 0, text: "$HOME; ls two", error: ""))
    // More than a pipe holds.
    let long = try await ChildRun.run("/usr/bin/seq", ["1", "60000"], limit: .seconds(10), isStopped: { false })
    #expect(long.text.count == ChildRun.outputLimit)
  }

  @Test func stopAndTheTimeLimitEndIt() async {
    let start = ContinuousClock.now
    await #expect(throws: HandsError.halted(.stopped)) {
      try await ChildRun.run(
        "/bin/sleep", ["20"], limit: .seconds(20), isStopped: { ContinuousClock.now - start > .milliseconds(80) })
    }
    await #expect(throws: HandsError.self) {
      try await ChildRun.run("/bin/sleep", ["20"], limit: .milliseconds(80), isStopped: { false })
    }
    await #expect(throws: HandsError.self) {
      try await ChildRun.run("/nowhere/at-all", [], limit: .seconds(1), isStopped: { false })
    }
  }

  /// A script's own commands end with it.
  @Test func whatItStartedEndsToo() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "child-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    await #expect(throws: HandsError.halted(.stopped)) {
      try await ChildRun.run(
        "/bin/sh", ["-c", "sleep 30 & echo $! > '\(file.path)'; wait"], limit: .seconds(20),
        isStopped: { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").hasSuffix("\n") })
    }
    let id = try #require(
      pid_t(try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
    for _ in 0..<100 where kill(id, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(kill(id, 0) == -1)
  }

  @Test func theListOfShortcutsIsRead() {
    let text = """
      Log water (0A1B2C3D-0000-4000-8000-0123456789AB)
      Odd (one) (1A1B2C3D-0000-4000-8000-0123456789AB)
      not one of them
      """
    #expect(
      Shortcuts.items(in: text) == [
        .init(id: "0A1B2C3D-0000-4000-8000-0123456789AB", name: "Log water"),
        .init(id: "1A1B2C3D-0000-4000-8000-0123456789AB", name: "Odd (one)"),
      ])
  }

  @Test func wordsAreOnlyTextInASpotlightQuery() {
    #expect(
      FileFinder.query("tax \"2026\" || *", kind: .pdf, byName: true)
        == "kMDItemFSName == \"*tax*\"cd && kMDItemFSName == \"*2026*\"cd && kMDItemFSName == \"*||*\"cd && "
        + "(kMDItemContentTypeTree == \"com.adobe.pdf\")")
    // A plain text file is a document too.
    #expect(FileFinder.query("three", kind: .document, byName: true).contains("\"public.composite-content\" || "))
    #expect(FileFinder.query("three", kind: .document, byName: true).contains("\"public.text\""))
    let files = ["/a/threefold.pdf", "/a/three.js", "/a/Three.txt"].enumerated().map {
      FileFinder.Found(path: $1, changed: Date(timeIntervalSince1970: Double(-$0)))
    }
    #expect(
      FileFinder.ordered(files, "three").map(\.path) == ["/a/three.js", "/a/Three.txt", "/a/threefold.pdf"])
    #expect(!FileFinder.isShown("/Users/me/Library/Mail/x", home: "/Users/me"))
    #expect(!FileFinder.isShown("/Users/me/.ssh/x", home: "/Users/me"))
    #expect(FileFinder.isShown("/Users/me/Documents/x.pdf", home: "/Users/me"))
  }

  @Test func daysAndTimesAreRead() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
    let day = try #require(Planner.time("2026-12-25", calendar: calendar))
    #expect(day.isDay && calendar.component(.day, from: day.date) == 25)
    let time = try #require(Planner.time("2026-12-25T09:30", calendar: calendar))
    #expect(!time.isDay && calendar.component(.hour, from: time.date) == 9)
    for bad in ["2026-02-30", "Friday", "2026-12-25T25:00", ""] {
      #expect(Planner.time(bad, calendar: calendar) == nil)
    }
  }

  /// Keys a script presses carry no mark of Sosia's: they could pass for the owner's own (SPEC §11).
  @Test(arguments: [
    #"tell application "System Events" to keystroke return"#, "tell application \"System Events\" to KEY  CODE 36",
    #"tell process "X" to click button "Allow""#, "tell x to «event prcskprs» \"a\"", "key ¬\ncode 36",
    #"run script "key" & "stroke""#, "tell application \"System Events\" to perform a",
    "tell application \"System Events\" to set value of text field 1 of w to \"x\"", "say \"hi\u{202E}\"",
  ]) func aScriptCantPressKeysOrHide(source: String) {
    #expect(Scripts.refusal(source) != nil)
  }

  @Test func aPlainScriptMayBeAskedAbout() async throws {
    let source = "tell application \"Notes\" to make new note with properties {name:\"Shopping\"}"
    #expect(Scripts.refusal(source) == nil && !Scripts.runsCommands(source))
    #expect(Scripts.runsCommands("do   shell script \"ls\""))
    #expect(try await Scripts.run("return 6 * 7", isStopped: { false }) == "42")
    await #expect(throws: HandsError.self) { try await Scripts.run("this isn't one", isStopped: { false }) }
  }
}
