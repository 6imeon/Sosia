import CoreGraphics
import Foundation
import Synchronization
import Testing

@testable import Safety

struct KeyChordTests {
  @Test func parsesShortcuts() throws {
    #expect(try KeyChord.parse("cmd+shift+d") == KeyChord("d", [.cmd, .shift]))
    #expect(try KeyChord.parse("Return") == KeyChord("return"))
    for name in ["pagedown", "Page_Down", "page down", "page-down", "PgDn"] {
      #expect(try KeyChord.parse(name) == KeyChord("pagedown"))
    }
    #expect(try KeyChord.parse("cmd+-") == KeyChord("-", [.cmd]))
    #expect(try KeyChord.parse("ctrl+alt+right") == KeyChord("right", [.ctrl, .alt]))
    #expect(try KeyChord.parse(" command + option + esc ") == KeyChord("escape", [.cmd, .alt]))
    #expect(try KeyChord.parse("enter") == KeyChord("return"))
    #expect(try KeyChord.parse("cmd++") == KeyChord("=", [.cmd]))
    #expect(try KeyChord.parse("F5") == KeyChord("f5"))
  }

  @Test func refusesWhatItCantType() {
    #expect(throws: KeyChord.ParseError.empty) { try KeyChord.parse("  ") }
    #expect(throws: KeyChord.ParseError.unknownModifier("hyper")) { try KeyChord.parse("hyper+a") }
    #expect(throws: KeyChord.ParseError.unknownKey("é")) { try KeyChord.parse("cmd+é") }
    #expect(throws: KeyChord.ParseError.unknownKey("launchrockets")) { try KeyChord.parse("launchrockets") }
  }

  @Test func describesInAFixedOrder() throws {
    #expect(try KeyChord.parse("shift+cmd+d").description == "cmd+shift+d")
  }

  @Test func everyKeyHasACode() {
    for key in KeyCodes.named.keys { #expect(KeyCodes.code(for: key) != nil) }
    #expect(KeyCodes.code(for: "return") == 36)
    #expect(KeyCodes.code(for: "a") == 0)
  }
}

struct ConfirmBrokerTests {
  /// Records what the overlay was asked to show.
  @MainActor final class Shown {
    var requests: [ConfirmRequest?] = []
  }

  private func broker(_ shown: Shown, timeout: Duration = .seconds(60)) -> ConfirmBroker {
    ConfirmBroker(timeout: timeout) { request in shown.requests.append(request) }
  }

  /// Waits until the broker has a question up.
  private func pending(_ broker: ConfirmBroker) async -> ConfirmRequest? {
    for _ in 0..<200 {
      if let request = broker.pending { return request }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return nil
  }

  @Test func returnConfirmsTheQuestionOnScreen() async throws {
    let shown = Shown()
    let broker = broker(shown)
    let answer = Task { await broker.ask(summary: "Press Send", button: "Send", reason: "r", actionHash: "h1") }
    let request = try #require(await pending(broker))
    #expect(request.actionHash == "h1")
    broker.answer(.confirmed, to: request.id)
    #expect(await answer.value == .confirmed)
    #expect(broker.pending == nil)
    let requests = await shown.requests
    #expect(requests.first??.summary == "Press Send")
    #expect(requests.last! == nil)
  }

  @Test func anAnswerToAnotherQuestionIsIgnored() async throws {
    let broker = broker(Shown())
    let answer = Task { await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h") }
    let request = try #require(await pending(broker))
    broker.answer(.confirmed, to: request.id + 1)
    #expect(broker.pending == request)
    broker.answer(.cancelled, to: request.id)
    #expect(await answer.value == .cancelled)
  }

  @Test func stopCancels() async throws {
    let broker = broker(Shown())
    let answer = Task { await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h") }
    _ = try #require(await pending(broker))
    broker.cancelAll()
    #expect(await answer.value == .cancelled)
  }

  @Test func cancellingTheToolCallCancels() async throws {
    let broker = broker(Shown())
    let answer = Task { await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h") }
    _ = try #require(await pending(broker))
    answer.cancel()
    #expect(await answer.value == .cancelled)
    #expect(broker.pending == nil)
  }

  @Test func noAnswerTimesOut() async {
    let broker = broker(Shown(), timeout: .milliseconds(50))
    let answer = await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h")
    #expect(answer == .timedOut)
  }

  @MainActor final class Holder {
    var broker: ConfirmBroker?
  }

  @Test func stopWhileTheQuestionIsBeingShownIsKept() async {
    let holder = Holder()
    // Stop lands while the overlay is still putting the question up, before the wait begins.
    let broker = ConfirmBroker { request in if request != nil { holder.broker?.cancelAll() } }
    await MainActor.run { holder.broker = broker }
    #expect(await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h") == .cancelled)
    #expect(broker.pending == nil)
  }

  @Test func theUserIsAnsweringWhileAQuestionIsUpAndJustAfter() async throws {
    let broker = broker(Shown())
    #expect(!broker.isAnswering)
    let answer = Task { await broker.ask(summary: "s", button: "Send", reason: "r", actionHash: "h") }
    let request = try #require(await pending(broker))
    #expect(broker.isAnswering)
    broker.answer(.confirmed, to: request.id)
    _ = await answer.value
    #expect(broker.isAnswering)
    // Only the first answer counts.
    broker.answer(.cancelled, to: request.id)
    #expect(await answer.value == .confirmed)
  }

  @Test func aNewerQuestionCancelsTheOlder() async throws {
    let broker = broker(Shown())
    let first = Task { await broker.ask(summary: "one", button: "Send", reason: "r", actionHash: "h1") }
    let one = try #require(await pending(broker))
    let second = Task { await broker.ask(summary: "two", button: "Send", reason: "r", actionHash: "h2") }
    #expect(await first.value == .cancelled)
    let two = try #require(await pending(broker))
    #expect(two.id != one.id)
    broker.answer(.confirmed, to: two.id)
    #expect(await second.value == .confirmed)
  }

  @Test func theHashBindsToTheExactAction() {
    let send = ActionHash.of(["ui_act", "e4", "press", ""])
    #expect(send == ActionHash.of(["ui_act", "e4", "press", ""]))
    #expect(send != ActionHash.of(["ui_act", "e5", "press", ""]))
    #expect(send != ActionHash.of(["ui_act", "e4", "set_value", ""]))
    #expect(ActionHash.of(["a", "bc"]) != ActionHash.of(["ab", "c"]))
  }
}

struct StopControllerTests {
  @Test func stopHaltsEveryRunAndLatchesUntilResumed() {
    let stop = StopController()
    let ticket = stop.begin()
    #expect(throws: Never.self) { try stop.check(ticket) }
    stop.stop()
    #expect(throws: StopController.Halt.stopped) { try stop.check(ticket) }
    stop.end(ticket)
    // Latched: the next step can't start either.
    let next = stop.begin()
    #expect(throws: StopController.Halt.stopped) { try stop.check(next) }
    #expect(stop.halted == .stopped)
    stop.end(next)
    stop.resume()
    let after = stop.begin()
    #expect(throws: Never.self) { try stop.check(after) }
  }

  @Test func theUsersInputHaltsARunAndLatchesOnce() {
    let stop = StopController()
    // Nothing done this turn: the user's own work is none of Sosia's business.
    #expect(!stop.userInput())
    #expect(stop.halted == nil)
    let ticket = stop.begin()
    #expect(stop.userInput())
    #expect(!stop.userInput())
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(ticket) }
    stop.end(ticket)
    #expect(!stop.isActing)
    #expect(stop.halted == .userTookOver)
  }

  @Test func inputBetweenStepsLatchesOnceSosiaHasActed() {
    let stop = StopController()
    let ticket = stop.begin()
    stop.end(ticket)
    // Between steps of the same turn: the user took over.
    #expect(stop.userInput())
    let next = stop.begin()
    #expect(throws: StopController.Halt.userTookOver) { try stop.check(next) }
    stop.end(next)
    // Their next turn starts afresh.
    stop.resume()
    #expect(!stop.userInput())
    #expect(stop.halted == nil)
  }
}

struct InputWatcherTests {
  @Test func ourOwnEventsAreNeverTheUsers() {
    let types: [CGEventType] = [.keyDown, .leftMouseDown, .scrollWheel, .mouseMoved, .leftMouseDragged]
    for type in types {
      #expect(InputWatcher.classify(type, userData: SyntheticMarker.value, sourcePID: 0, ownPID: 42) == nil)
      #expect(InputWatcher.classify(type, userData: 0, sourcePID: 42, ownPID: 42) == nil)
    }
  }

  @Test func realInputIsTheUsers() {
    #expect(InputWatcher.classify(.keyDown, userData: 0, sourcePID: 0, ownPID: 42) == .key)
    #expect(InputWatcher.classify(.rightMouseDown, userData: 0, sourcePID: 0, ownPID: 42) == .click)
    #expect(InputWatcher.classify(.scrollWheel, userData: 0, sourcePID: 0, ownPID: 42) == .scroll)
    #expect(InputWatcher.classify(.mouseMoved, userData: 0, sourcePID: 0, ownPID: 42) == .move)
    // Another tool acting for the user counts as the user.
    #expect(InputWatcher.classify(.keyDown, userData: 7, sourcePID: 99, ownPID: 42) == .key)
  }

  @Test func releasesDontCount() {
    // The Return that approved an action must not pause it.
    #expect(InputWatcher.classify(.keyUp, userData: 0, sourcePID: 0, ownPID: 42) == nil)
    #expect(InputWatcher.classify(.leftMouseUp, userData: 0, sourcePID: 0, ownPID: 42) == nil)
    #expect(InputWatcher.classify(.flagsChanged, userData: 0, sourcePID: 0, ownPID: 42) == nil)
  }
}

struct ActionLogTests {
  private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "sosia-actionlog-\(UUID().uuidString)")
  }

  @Test func typedTextIsKeptAsALengthOnly() throws {
    let entry = ActionLogEntry(tool: "type", app: "com.apple.mail", typed: "Hi Sam, thanks", result: "ok")
    let json = String(decoding: try ActionLog.encode(entry), as: UTF8.self)
    #expect(json.contains(#""text":{"len":14}"#))
    #expect(!json.contains("Sam"))
  }

  @Test func aControlIsKeptByRoleIdAndFrame() throws {
    let target = ActionLogEntry.Target(role: "AXSecureTextField", id: "e3", secure: true)
    let json = String(
      decoding: try ActionLog.encode(ActionLogEntry(tool: "type", target: target, result: "blocked")), as: UTF8.self)
    #expect(json.contains(#""secure":true"#))
    #expect(json.contains(#""role":"AXSecureTextField""#))
  }

  @Test func writesOneLinePerActionToTodaysFile() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let date = Date(timeIntervalSince1970: 1_797_000_000)
    let log = ActionLog(folder: folder, now: { date })
    await log.write(ActionLogEntry(tool: "ui_act", action: "press", result: "ok"))
    await log.write(ActionLogEntry(kind: "stop", result: "ok"))
    let file = folder.appending(path: "actions-\(ActionLog.day(date)).jsonl")
    let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 2)
    #expect(lines[0].contains(#""seq":1"#))
    #expect(lines[1].contains(#""kind":"stop""#))
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    #expect((attributes[.posixPermissions] as? Int) == 0o600)
  }

  @Test func timestampsAreISO8601InUTC() {
    let text = ActionLog.timestamp(Date(timeIntervalSince1970: 0.5))
    #expect(text == "1970-01-01T00:00:00.500Z")
  }

  @Test func oldLogsAreDeleted() async throws {
    let folder = folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let date = Date(timeIntervalSince1970: 1_797_000_000)
    let old = folder.appending(path: "actions-\(ActionLog.day(date.addingTimeInterval(-20 * 86_400))).jsonl")
    let recent = folder.appending(path: "actions-\(ActionLog.day(date.addingTimeInterval(-3 * 86_400))).jsonl")
    let other = folder.appending(path: "notes.txt")
    for url in [old, recent, other] { try Data().write(to: url) }
    let log = ActionLog(folder: folder, now: { date })
    await log.write(ActionLogEntry(tool: "ui_act", result: "ok"))
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: recent.path))
    #expect(FileManager.default.fileExists(atPath: other.path))
  }
}
