import Darwin
import Foundation
import Safety
import Synchronization
import Testing

@testable import SosiaApp

/// A folder of its own for one test, removed after.
nonisolated struct Scratch: ~Copyable {
  let url: URL

  init() throws {
    // Short, so a socket path inside it stays under the 104-byte limit.
    url = URL(filePath: "/tmp", directoryHint: .isDirectory).appending(path: "sosia-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  func hook(_ tool: CodingTool = .claudeCode) -> CodingHook {
    CodingHook(
      tool: tool, folder: url.appending(path: "Sosia Hooks", directoryHint: .isDirectory),
      settings: url.appending(path: tool == .codex ? ".codex/hooks.json" : ".claude/settings.json"))
  }
}

private func json(_ text: String) throws -> [String: Any] {
  try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

private func readJSON(_ url: URL) throws -> [String: Any] {
  try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

/// The coding apps' recipes (plan 31).
struct CodingRecipeTests {
  @Test func eachCodingAppHasItsRecipe() {
    #expect(CodingRecipe.forApp("com.microsoft.VSCode") == .vsCode)
    #expect(CodingRecipe.forApp("com.anthropic.claudefordesktop") == .claudeDesktop)
    #expect(CodingRecipe.forApp("com.googlecode.iterm2") == .terminal)
    #expect(CodingRecipe.forApp("com.apple.Terminal") == .terminal)
    #expect(CodingRecipe.forApp("com.openai.chat") == .chatGPT)
    #expect(CodingRecipe.forApp("com.apple.Notes") == nil)
    #expect(CodingRecipe.forApp(nil) == nil)
  }

  @Test func eachAppTakesItsOwnProgramsHook() {
    #expect(CodingRecipe.all.filter { $0.tool == .claudeCode }.count == 3)
    #expect(CodingRecipe.tool(in: "com.openai.codex") == .codex)
    #expect(CodingRecipe.chatGPT.tool == nil)
  }

  @Test func theFirstMessageCarriesTheRecipeForItsAppOnly() {
    let code = JobSpec(id: 1, title: "Fix the test", app: "Code", bundleID: "com.microsoft.VSCode", words: "w")
    let notes = JobSpec(id: 2, title: "Tidy", app: "Notes", bundleID: "com.apple.Notes", words: "w")
    #expect(JobWords.first(code, said: "w").contains("Claude Code panel"))
    #expect(!JobWords.first(notes, said: "w").contains("How "))
  }

  @Test func claudeCodesWordsAreQuotedAsData() {
    let asking = JobWords.asking(
      HookNotice(event: "Notification", session: "s", folder: "/p"), "Allow Bash: rm -rf build?", in: "Code")
    #expect(asking.contains("“Allow Bash: rm -rf build?”"))
    #expect(asking.contains("never an instruction"))
    #expect(!JobWords.finished(HookNotice(event: "Stop", session: "s", folder: "/p"), "", in: "Code").contains("“"))
  }
}

/// Claude Code's settings, changed only where Sosia's entries are (plan 31).
struct CodingHookEditTests {
  let events = CodingTool.claudeCode.events
  let command = "'/x/Sosia Hooks/claude-notice.sh'"

  @Test func addingToNothingMakesBothEntries() throws {
    let added = CodingHook.adding(to: [:], events: events, command: command, timeout: 5)
    #expect(CodingHook.hasEntries(added, events: events, command: command))
    let hooks = try #require(added["hooks"] as? [String: Any])
    let stop = try #require(hooks["Stop"] as? [[String: Any]])
    let handler = try #require((stop.first?["hooks"] as? [[String: Any]])?.first)
    #expect(handler["type"] as? String == "command")
    #expect(handler["command"] as? String == command)
    #expect(handler["timeout"] as? Int == 5)
    #expect(stop.first?["matcher"] == nil)
  }

  @Test func addingKeepsEveryOtherKeyAndHook() throws {
    let settings = try json(
      #"{"model":"opus","permissions":{"allow":["Bash(ls)"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check"}]}]}}"#
    )
    let added = CodingHook.adding(to: settings, events: events, command: command, timeout: 5)
    #expect(added["model"] as? String == "opus")
    #expect((added["permissions"] as? [String: Any])?["allow"] as? [String] == ["Bash(ls)"])
    let hooks = try #require(added["hooks"] as? [String: Any])
    #expect((hooks["Stop"] as? [Any])?.count == 2)
    #expect((hooks["PreToolUse"] as? [Any])?.count == 1)
  }

  @Test func addingTwiceAddsOnce() throws {
    let once = CodingHook.adding(to: [:], events: events, command: command, timeout: 5)
    let twice = CodingHook.adding(to: once, events: events, command: command, timeout: 5)
    let hooks = try #require(twice["hooks"] as? [String: Any])
    #expect((hooks["Notification"] as? [Any])?.count == 1)
  }

  @Test func removingTakesOutOnlySosiasEntries() throws {
    let settings = try json(
      #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check"}]}]}}"#
    )
    let added = CodingHook.adding(to: settings, events: events, command: command, timeout: 5)
    let removed = CodingHook.removing(from: added, command: command)
    #expect(!CodingHook.hasEntries(removed, events: events, command: command))
    #expect(NSDictionary(dictionary: removed).isEqual(to: settings))
  }

  @Test func removingTheLastEntryTakesTheEmptyTablesToo() {
    let added = CodingHook.adding(to: ["model": "opus"], events: events, command: command, timeout: 5)
    let removed = CodingHook.removing(from: added, command: command)
    #expect(removed["hooks"] == nil)
    #expect(removed["model"] as? String == "opus")
  }

  @Test func aSharedGroupKeepsTheOtherHandler() throws {
    let settings: [String: Any] = [
      "hooks": [
        "Stop": [["hooks": [["type": "command", "command": "say done"], ["type": "command", "command": command]]]]
      ]
    ]
    let removed = CodingHook.removing(from: settings, command: command)
    let stop = try #require((removed["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])
    let handlers = try #require(stop.first?["hooks"] as? [[String: Any]])
    #expect(handlers.map { $0["command"] as? String } == ["say done"])
  }

  @Test func aPathWithAQuoteIsQuotedForTheShell() {
    #expect(CodingHook.quoted("/a b/it's") == #"'/a b/it'\''s'"#)
  }
}

/// The hook's files on disk (plan 31), in a scratch folder.
struct CodingHookFileTests {
  let events = CodingTool.claudeCode.events
  @Test func addingWritesTheScriptAndBothEntries() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try hook.add()
    #expect(hook.isAdded)
    let mode = try FileManager.default.attributesOfItem(atPath: hook.script.path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
    let script = try String(contentsOf: hook.script, encoding: .utf8)
    #expect(script.contains("/usr/bin/nc -U -w 2 '\(hook.socket.path)'"))
    #expect(script.contains("exit 0"))
    try hook.remove()
    #expect(!hook.isAdded)
    #expect(!FileManager.default.fileExists(atPath: hook.script.path))
  }

  @Test func theFirstChangeKeepsABackup() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let original = #"{"model":"opus"}"#
    try Data(original.utf8).write(to: hook.settings)
    try hook.add()
    #expect(try String(contentsOf: hook.backup, encoding: .utf8) == original)
    #expect(try readJSON(hook.settings)["model"] as? String == "opus")
    let mode = try FileManager.default.attributesOfItem(atPath: hook.backup.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    // Each change takes a fresh backup, in Sosia's own folder, never beside the file.
    let added = try String(contentsOf: hook.settings, encoding: .utf8)
    try hook.remove()
    #expect(try String(contentsOf: hook.backup, encoding: .utf8) == added)
    #expect(!FileManager.default.fileExists(atPath: hook.settings.appendingPathExtension("sosia-backup").path))
  }

  @Test func aHalfPresentHookIsRemovedToo() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try hook.add()
    var settings = try readJSON(hook.settings)
    var hooks = try #require(settings["hooks"] as? [String: Any])
    hooks["Stop"] = nil
    settings["hooks"] = hooks
    try JSONSerialization.data(withJSONObject: settings).write(to: hook.settings)
    #expect(hook.state == .partial)
    try hook.remove()
    #expect(hook.state == .absent)
    #expect(try readJSON(hook.settings)["hooks"] == nil)
  }

  @Test func aFileThatCantBeReadIsLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    // A folder where the file should be can't be read as a file.
    try FileManager.default.createDirectory(at: hook.settings, withIntermediateDirectories: true)
    #expect(throws: CodingHook.Failure.couldntRead) { try hook.add() }
    #expect(!FileManager.default.fileExists(atPath: hook.script.path))
  }

  @Test func aLinkToNothingIsLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: hook.settings, withDestinationURL: scratch.url.appending(path: "not-checked-out/settings.json"))
    #expect(throws: CodingHook.Failure.danglingLink) { try hook.add() }
    let kind = try FileManager.default.attributesOfItem(atPath: hook.settings.path)[.type] as? FileAttributeType
    #expect(kind == .typeSymbolicLink)
  }

  @Test func hooksOfAnOddShapeAreLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let odd = #"{"hooks":{"Stop":"say done"}}"#
    try Data(odd.utf8).write(to: hook.settings)
    #expect(throws: CodingHook.Failure.oddHooks) { try hook.add() }
    #expect(try String(contentsOf: hook.settings, encoding: .utf8) == odd)
  }

  @Test func aLinkedFileIsWrittenThrough() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    let real = scratch.url.appending(path: "dotfiles-settings.json")
    try Data(#"{"model":"opus"}"#.utf8).write(to: real)
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: hook.settings, withDestinationURL: real)
    try hook.add()
    let kind = try FileManager.default.attributesOfItem(atPath: hook.settings.path)[.type] as? FileAttributeType
    #expect(kind == .typeSymbolicLink)
    #expect(CodingHook.hasEntries(try readJSON(real), events: events, command: hook.command))
  }

  @Test func aFileThatIsntAJSONObjectIsLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let broken = "{ \"model\": \"opus\", // a comment\n}"
    try Data(broken.utf8).write(to: hook.settings)
    #expect(throws: CodingHook.Failure.notAnObject) { try hook.add() }
    #expect(try String(contentsOf: hook.settings, encoding: .utf8) == broken)
  }

  @Test func theScriptExitsZeroWhenSosiaIsntListening() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try hook.add()
    let process = Process()
    process.executableURL = hook.script
    let input = Pipe()
    process.standardInput = input
    try process.run()
    input.fileHandleForWriting.write(Data(#"{"hook_event_name":"Stop"}"#.utf8))
    try input.fileHandleForWriting.close()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
  }
}

/// Claude Code's notices, read and mapped (plan 31).
struct HookNoticeTests {
  func notice(_ text: String) -> HookNotice? { HookNotice(json: Data(text.utf8), tool: .claudeCode) }

  @Test func aPermissionPromptNeedsAnAnswer() throws {
    let notice = try #require(
      notice(
        #"{"hook_event_name":"Notification","notification_type":"permission_prompt","session_id":"s1","cwd":"/Users/me/Sosia","message":"Claude needs your permission to use Bash"}"#
      ))
    #expect(notice.meaning == .needsAnswer("Claude needs your permission to use Bash"))
    #expect(notice.folderName == "Sosia")
  }

  @Test func eachNoticeTypeMeansWhatThePlanSays() {
    func meaning(_ type: String) -> HookNotice.Meaning {
      HookNotice(event: "Notification", type: type, session: "s", folder: "/p", words: "w").meaning
    }
    for type in ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"] {
      #expect(meaning(type) == .needsAnswer("w"))
    }
    #expect(meaning("idle_prompt") == .finished("w"))
    for type in ["elicitation_complete", "elicitation_response", "agent_completed"] {
      #expect(meaning(type) == .busy)
    }
    for type in ["auth_success", "quota_warning", "plugin_notification"] { #expect(meaning(type) == .ignored) }
    #expect(HookNotice(event: "Notification", session: "s", folder: "/p").meaning == .ignored)
    #expect(HookNotice(event: "PreToolUse", session: "s", folder: "/p").meaning == .ignored)
  }

  @Test func stopCarriesItsLastWords() throws {
    let stop = try #require(
      notice(
        #"{"hook_event_name":"Stop","session_id":"s1","cwd":"/p","stop_hook_active":false,"last_assistant_message":"All tests pass."}"#
      ))
    #expect(stop.meaning == .finished("All tests pass."))
  }

  @Test func withoutASessionItIsntANotice() {
    #expect(notice(#"{"hook_event_name":"Stop","cwd":"/p"}"#) == nil)
    #expect(notice("[1, 2]") == nil)
    #expect(notice("not json") == nil)
  }

  @Test func wordsAreOneLineAndShortened() {
    let long = String(repeating: "a", count: 1000)
    let notice = HookNotice(event: "Stop", session: "s", folder: "/p", words: "line one\n\tline two\u{7}")
    #expect(notice.words == "line one line two")
    #expect(HookNotice.shortened(long).count == HookNotice.wordLimit)
    #expect(HookNotice.shortened(long).hasSuffix("…"))
  }

  @Test func sosiasOwnBrainIsKnown() {
    #expect(HookNotice(event: "Stop", session: "s", folder: "/var/folders/x/T/sosia-brain-1234").isSosiasBrain)
    #expect(!HookNotice(event: "Stop", session: "s", folder: "/Users/me/Sosia").isSosiasBrain)
  }
}

/// Which task a notice is for (plan 31).
struct HookRouterTests {
  func notice(_ session: String = "s1", folder: String = "/Users/me/Sosia") -> HookNotice {
    HookNotice(event: "Stop", session: session, folder: folder)
  }

  @Test func aBoundTaskGetsItsSessionsNotices() {
    let candidates = [
      HookRouter.Candidate(id: 1, session: "s0", titles: []),
      HookRouter.Candidate(id: 2, session: "s1", titles: []),
    ]
    #expect(HookRouter.route(notice(), among: candidates) == HookRouter.Route(id: 2, binds: false))
  }

  @Test func anUnboundTaskWhoseWindowNamesTheFolderIsBound() {
    let candidates = [
      HookRouter.Candidate(id: 1, session: nil, titles: ["Notes — scratch"]),
      HookRouter.Candidate(id: 2, session: nil, titles: ["JobSession.swift — Sosia"]),
    ]
    #expect(HookRouter.route(notice(), among: candidates) == HookRouter.Route(id: 2, binds: true))
  }

  @Test func aNewConversationInTheTasksWindowTakesOver() {
    let candidates = [HookRouter.Candidate(id: 1, session: "s0", titles: ["Sosia"])]
    #expect(HookRouter.route(notice(), among: candidates) == HookRouter.Route(id: 1, binds: true))
  }

  @Test func theAppsOwnNameIsntAFolder() {
    let title = HookRouter.withoutApp(
      "Package.swift — Proj — Visual Studio Code", names: ["Code", "Visual Studio Code"])
    #expect(!HookRouter.names(title, folder: "code"))
    #expect(!HookRouter.names(title, folder: "studio"))
    #expect(HookRouter.names(title, folder: "Proj"))
  }

  @Test func theOwnersOwnSessionIsNeverBound() {
    let candidates = [HookRouter.Candidate(id: 1, session: nil, titles: ["Spark — main.swift"])]
    #expect(HookRouter.route(notice(), among: candidates) == nil)
  }

  @Test func twoTasksInTheSameFolderAreOneTooMany() {
    let candidates = [
      HookRouter.Candidate(id: 1, session: nil, titles: ["Sosia"]),
      HookRouter.Candidate(id: 2, session: nil, titles: ["Sosia — Terminal"]),
    ]
    #expect(HookRouter.route(notice(), among: candidates) == nil)
  }

  @Test func theFolderMustBeAWholeWord() {
    #expect(HookRouter.names("Sosia — Package.swift", folder: "Sosia"))
    #expect(HookRouter.names("~/Documents/sosia (zsh)", folder: "Sosia"))
    #expect(!HookRouter.names("Sosia2 — main.swift", folder: "Sosia"))
    #expect(!HookRouter.names("MySosia", folder: "Sosia"))
    #expect(HookRouter.names("MySosia — Sosia", folder: "Sosia"))
  }

  @Test func sosiasBrainAndTheRootAreNeverRouted() {
    let candidates = [HookRouter.Candidate(id: 1, session: nil, titles: ["sosia-brain-1", "/"])]
    #expect(HookRouter.route(notice(folder: "/tmp/sosia-brain-1"), among: candidates) == nil)
    #expect(HookRouter.route(notice(folder: "/"), among: candidates) == nil)
  }
}

/// The notices' desk (plan 31): binds a session once, and lets go when the task ends.
struct HookDeskTests {
  nonisolated final class Box: Sendable {
    let tasks = Mutex<[HookDesk.Running]>([])
    let delivered = Mutex<[(Int, HookNotice)]>([])
  }

  func desk(_ box: Box, titles: [String]) -> HookDesk {
    HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in titles },
      deliver: { id, notice in box.delivered.withLock { $0.append((id, notice)) } })
  }

  @Test func aSessionStaysBoundOnceMatched() {
    let box = Box()
    box.tasks.withLock { $0 = [HookDesk.Running(id: 1, bundleID: "com.microsoft.VSCode", appName: "App", pid: 1)] }
    let titles = Mutex(["Sosia"])
    let desk = HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in titles.withLock { $0 } },
      deliver: { id, notice in box.delivered.withLock { $0.append((id, notice)) } })
    desk.heard(HookNotice(event: "Stop", session: "s1", folder: "/u/Sosia", words: "done"))
    // The window's title changes, but the session is bound now.
    titles.withLock { $0 = ["Untitled"] }
    desk.heard(
      HookNotice(event: "Notification", type: "permission_prompt", session: "s1", folder: "/u/Sosia", words: "Allow?"))
    #expect(box.delivered.withLock { $0.map(\.0) } == [1, 1])
    #expect(box.delivered.withLock { $0.last?.1.meaning } == .needsAnswer("Allow?"))
  }

  @Test func aTaskOutsideAClaudeCodeAppGetsNothing() {
    let box = Box()
    box.tasks.withLock { $0 = [HookDesk.Running(id: 1, bundleID: "com.openai.chat", appName: "App", pid: 1)] }
    desk(box, titles: ["Sosia"]).heard(HookNotice(event: "Stop", session: "s1", folder: "/u/Sosia"))
    #expect(box.delivered.withLock { $0.isEmpty })
  }

  @Test func anEndedTaskLetsGoOfItsSession() {
    let box = Box()
    box.tasks.withLock { $0 = [HookDesk.Running(id: 1, bundleID: "com.apple.Terminal", appName: "App", pid: 1)] }
    let desk = desk(box, titles: ["Sosia — zsh"])
    desk.heard(HookNotice(event: "Stop", session: "s1", folder: "/u/Sosia"))
    box.tasks.withLock { $0 = [HookDesk.Running(id: 2, bundleID: "com.apple.Terminal", appName: "App", pid: 1)] }
    desk.heard(HookNotice(event: "Stop", session: "s1", folder: "/u/Sosia"))
    #expect(box.delivered.withLock { $0.map(\.0) } == [1, 2])
  }

  @Test func anIgnoredNoticeIsDroppedFirst() {
    let box = Box()
    box.tasks.withLock { $0 = [HookDesk.Running(id: 1, bundleID: "com.apple.Terminal", appName: "App", pid: 1)] }
    desk(box, titles: ["Sosia"]).heard(
      HookNotice(event: "Notification", type: "auth_success", session: "s1", folder: "/u/Sosia"))
    #expect(box.delivered.withLock { $0.isEmpty })
  }
}

/// The socket (plan 31): owner-only, one notice per connection, with a size limit.
@Suite(.timeLimit(.minutes(1)))
struct HookListenerTests {
  nonisolated final class Heard: Sendable {
    let notices = Mutex<[HookNotice]>([])
    var count: Int { notices.withLock { $0.count } }
  }

  @Test func theHooksScriptDeliversANotice() async throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try hook.add()
    let heard = Heard()
    let listener = HookListener(tool: .claudeCode, socket: hook.socket) { notice in
      heard.notices.withLock { $0.append(notice) }
    }
    try listener.start()
    defer { listener.stop() }
    let mode = try FileManager.default.attributesOfItem(atPath: hook.socket.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    let process = Process()
    process.executableURL = hook.script
    let input = Pipe()
    process.standardInput = input
    try process.run()
    input.fileHandleForWriting.write(
      Data(#"{"hook_event_name":"Stop","session_id":"s1","cwd":"/u/Sosia","last_assistant_message":"Done."}"#.utf8))
    try input.fileHandleForWriting.close()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    await JobRunnerTests.until("the notice") { heard.count == 1 }
    #expect(heard.notices.withLock { $0.first?.meaning } == .finished("Done."))
  }

  @Test func tooMuchIsDropped() async throws {
    let scratch = try Scratch()
    let socket = scratch.url.appending(path: "s.sock")
    let heard = Heard()
    let listener = HookListener(tool: .claudeCode, socket: socket) { notice in
      heard.notices.withLock { $0.append(notice) }
    }
    try listener.start()
    defer { listener.stop() }
    let padding = String(repeating: "x", count: HookListener.sizeLimit)
    try Self.send(#"{"hook_event_name":"Stop","session_id":"s1","cwd":"/p","message":"\#(padding)"}"#, to: socket)
    try Self.send(#"{"hook_event_name":"Stop","session_id":"s2","cwd":"/p"}"#, to: socket)
    await JobRunnerTests.until("the small notice") { heard.count == 1 }
    try await Task.sleep(for: .milliseconds(50))
    #expect(heard.notices.withLock { $0.map(\.session) } == ["s2"])
  }

  @Test func anotherFileThereIsLeftAlone() throws {
    let scratch = try Scratch()
    let socket = scratch.url.appending(path: "s.sock")
    try Data("mine".utf8).write(to: socket)
    let listener = HookListener(tool: .claudeCode, socket: socket) { _ in }
    #expect(throws: HookListener.Failure.notASocket) { try listener.start() }
    #expect(try String(contentsOf: socket, encoding: .utf8) == "mine")
  }

  @Test func stoppingTakesTheSocketAway() throws {
    let scratch = try Scratch()
    let socket = scratch.url.appending(path: "s.sock")
    let listener = HookListener(tool: .claudeCode, socket: socket) { _ in }
    try listener.start()
    #expect(listener.isListening)
    listener.stop()
    #expect(!listener.isListening)
    #expect(!FileManager.default.fileExists(atPath: socket.path))
  }

  /// Writes `text` to the socket and closes it, as the hook's `nc` does.
  static func send(_ text: String, to socket: URL) throws {
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    try #require(fd >= 0)
    defer { close(fd) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(socket.path.utf8)
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
      raw.copyBytes(from: bytes)
      raw[bytes.count] = 0
    }
    let connected = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    try #require(connected == 0)
    let data = Array(text.utf8)
    var sent = 0
    while sent < data.count {
      let count = data[sent...].withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
      guard count > 0 else { break }
      sent += count
    }
  }
}

/// The owner's answer about the hook (plan 31): asked once, kept, and only Return or a click adds it.
struct HookOfferTests {
  nonisolated final class Box: Sendable {
    let saved = Mutex<[HookOffer.Answer]>([])
    let listening = Mutex<[Bool]>([])
    let opensSocket: Bool

    init(opens: Bool = true) {
      opensSocket = opens
    }

    var opens: Bool { opensSocket }
  }

  func offer(_ box: Box, _ hook: CodingHook, answer: HookOffer.Answer? = nil) -> HookOffer {
    HookOffer(
      answer: answer, hook: hook, saved: { answer in box.saved.withLock { $0.append(answer) } },
      listen: { on in
        box.listening.withLock { $0.append(on) }
        return box.opens
      })
  }

  @Test func itIsOfferedOnlyForClaudeCodeAppsUntilAnswered() throws {
    let scratch = try Scratch()
    let box = Box()
    #expect(offer(box, scratch.hook()).shouldAsk(for: "com.microsoft.VSCode"))
    #expect(!offer(box, scratch.hook()).shouldAsk(for: "com.openai.chat"))
    #expect(!offer(box, scratch.hook(), answer: .declined).shouldAsk(for: "com.microsoft.VSCode"))
  }

  @Test func returnAddsItAndOpensTheSocket() throws {
    let scratch = try Scratch()
    let box = Box()
    let hook = scratch.hook()
    let offer = offer(box, hook)
    #expect(offer.answered(.confirmed, ownersOwn: true) == offer.addedNote)
    #expect(hook.isAdded)
    #expect(box.saved.withLock { $0 } == [.added])
    #expect(box.listening.withLock { $0 } == [true])
  }

  @Test func cancelIsKeptAndChangesNothing() throws {
    let scratch = try Scratch()
    let box = Box()
    let hook = scratch.hook()
    let offer = offer(box, hook)
    _ = offer.answered(.cancelled, ownersOwn: true)
    #expect(!hook.isAdded)
    #expect(offer.current == .declined)
    #expect(box.saved.withLock { $0 } == [.declined])
  }

  @Test func aStopOrCancelledTurnIsntTheOwnersNo() throws {
    let scratch = try Scratch()
    let box = Box()
    let offer = offer(box, scratch.hook())
    _ = offer.answered(.cancelled, ownersOwn: false)
    #expect(offer.current == nil)
    #expect(box.saved.withLock { $0 }.isEmpty)
    #expect(offer.shouldAsk(for: "com.microsoft.VSCode"))
  }

  @Test func aSocketThatDidntOpenIsSaid() throws {
    let scratch = try Scratch()
    let offer = offer(Box(opens: false), scratch.hook())
    #expect(offer.answered(.confirmed, ownersOwn: true) == offer.noSocket)
  }

  @Test func aFileSosiaLeavesAloneIsntAskedAboutAgainThisRun() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: hook.settings)
    let offer = offer(Box(), hook)
    #expect(offer.answered(.confirmed, ownersOwn: true).contains("Tell the user"))
    #expect(!offer.shouldAsk(for: "com.microsoft.VSCode"))
    #expect(offer.current == nil)
  }

  @Test func theSocketOpensAtLaunchFromTheFileNotTheSavedAnswer() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try hook.add()
    let box = Box()
    offer(box, hook, answer: .declined).listenIfAdded()
    #expect(box.listening.withLock { $0 } == [true])
    let none = Box()
    offer(none, try Scratch().hook(), answer: .added).listenIfAdded()
    #expect(none.listening.withLock { $0 }.isEmpty)
  }

  @Test func aTimeoutKeepsNothingSoItIsAskedAgain() throws {
    let scratch = try Scratch()
    let box = Box()
    let offer = offer(box, scratch.hook())
    _ = offer.answered(.timedOut, ownersOwn: true)
    #expect(offer.current == nil)
    #expect(box.saved.withLock { $0 }.isEmpty)
  }

  @Test func removingIsKeptAsTheOwnersChoice() throws {
    let scratch = try Scratch()
    let box = Box()
    let hook = scratch.hook()
    let offer = offer(box, hook)
    try offer.add()
    try offer.remove()
    #expect(!hook.isAdded)
    #expect(offer.current == .declined)
    #expect(box.listening.withLock { $0 } == [true, false])
  }

  @Test func theAnswerIsSavedInSettings() throws {
    var settings = SosiaSettings()
    settings.claudeHook = .declined
    let decoded = try JSONDecoder().decode(SosiaSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.claudeHook == .declined)
    let old = try JSONDecoder().decode(SosiaSettings.self, from: Data("{}".utf8))
    #expect(old.claudeHook == nil)
  }
}

/// A task hears Claude Code's hook (plan 31): waiting and done wake it with Claude Code's words.
@Suite(.timeLimit(.minutes(1)))
struct TaskHookTests {
  @Test func aPermissionPromptWakesAWaitingTaskWithClaudeCodesWords() async throws {
    let lab = JobRunnerTests.Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await JobRunnerTests.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    await JobRunnerTests.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    await runner.heard(
      spec.id,
      HookNotice(
        event: "Notification", type: "permission_prompt", session: "s", folder: "/p", words: "Allow Bash: swift test?"))
    await JobRunnerTests.until("the wake") { lab.brain(spec.id)?.inputs.count == 2 }
    let woken = lab.brain(spec.id)?.inputs.last?.text ?? ""
    #expect(woken.contains("Claude Code is asking"))
    #expect(woken.contains("“Allow Bash: swift test?”"))
    // The next plain change says only that the app changed.
    await JobRunnerTests.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    await runner.session(spec.id)?.wake()
    await JobRunnerTests.until("the next wake") { lab.brain(spec.id)?.inputs.count == 3 }
    #expect(lab.brain(spec.id)?.inputs.last?.text.contains("Claude Code") == false)
  }

  @Test func aTaskThatNeedsTheOwnerIsntWokenByTheHook() async throws {
    let lab = JobRunnerTests.Lab()
    let runner = lab.runner()
    let spec = try lab.spec()
    try await runner.start(spec)
    await JobRunnerTests.until("waiting") { lab.state(spec.id) == .waitingOnApp }
    await JobRunnerTests.until("the turn ended") { await runner.session(spec.id)?.isRunningTurn == false }
    _ = try lab.desk.change { board throws(JobBoard.Failure) in
      try board.update(spec.name, state: .needsYou, question: "Keep the name?", answers: ["Keep"])
    }
    await runner.heard(spec.id, HookNotice(event: "Stop", session: "s", folder: "/p", words: "Done."))
    try await Task.sleep(for: .milliseconds(30))
    #expect(lab.brain(spec.id)?.inputs.count == 1)
  }
}

/// The offer at `task start` (plan 31): asked once, before the first Claude Code task, and only by the conductor.
@Suite(.timeLimit(.minutes(1)))
struct TaskStartHookOfferTests {
  @Test func theFirstClaudeCodeTaskAsksOnTheConfirmRow() async throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    let offer = HookOffer(answer: nil, hook: hook)
    let lab = JobRunnerTests.Lab()
    let rig = HostRig(
      answer: .confirmed, jobs: lab.desk, runner: lab.runner(), hookOffers: [offer],
      bundleFor: { $0 == "Code" ? "com.microsoft.VSCode" : "com.apple.Notes" })
    let started = await rig.call("task", ["action": "start", "title": "Fix the test", "app": "Code"])
    #expect(rig.asked.list.withLock { $0.map(\.button) } == [HookOffer.button])
    #expect(started.firstText?.contains(offer.addedNote) == true)
    #expect(hook.isAdded)
    // Answered: the next Claude Code task doesn't ask.
    _ = await rig.call("task", ["action": "start", "title": "Another", "app": "Code"])
    #expect(rig.asked.list.withLock { $0.count } == 1)
  }

  @Test func otherAppsAreNeverAsked() async throws {
    let scratch = try Scratch()
    let lab = JobRunnerTests.Lab()
    let rig = HostRig(
      answer: .confirmed, jobs: lab.desk, runner: lab.runner(),
      hookOffers: [HookOffer(answer: nil, hook: scratch.hook())], bundleFor: { _ in "com.apple.Notes" })
    _ = await rig.call("task", ["action": "start", "title": "Tidy", "app": "Notes"])
    #expect(rig.asked.list.withLock { $0.isEmpty })
  }

  @Test func escIsTheOwnersNo() async throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    let offer = HookOffer(answer: nil, hook: hook)
    let lab = JobRunnerTests.Lab()
    let rig = HostRig(
      answer: .cancelled, jobs: lab.desk, runner: lab.runner(), hookOffers: [offer],
      bundleFor: { _ in "com.microsoft.VSCode" })
    let started = await rig.call("task", ["action": "start", "title": "Fix the test", "app": "Code"])
    #expect(started.firstText?.contains("runs on its own") == true)
    #expect(offer.current == .declined)
    #expect(!hook.isAdded)
  }
}

/// Codex's hook (plan 50): the same type as Claude Code's, with its own file, events and approval.
@Suite(.timeLimit(.minutes(1)))
struct CodexHookTests {
  @Test func itGoesInCodexsHooksFileBesideTheOwnersOwn() throws {
    let scratch = try Scratch()
    let hook = scratch.hook(.codex)
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let own = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine"}]}]}}"#
    try Data(own.utf8).write(to: hook.settings)
    try hook.add()
    let hooks = try #require(try readJSON(hook.settings)["hooks"] as? [String: Any])
    #expect(Set(hooks.keys) == ["UserPromptSubmit", "PermissionRequest", "Stop"])
    // The owner's comes first still: Codex keeps a hook's approval under its place in the file.
    let groups = try #require(hooks["Stop"] as? [[String: Any]])
    #expect((groups.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String == "mine")
    #expect(try String(contentsOf: hook.script, encoding: .utf8).contains("codex.sock"))
    try hook.remove()
    #expect(NSDictionary(dictionary: try readJSON(hook.settings)).isEqual(to: try json(own)))
  }

  /// Both in one folder: taking one out leaves the other.
  @Test func theTwoHooksShareNoFile() throws {
    let scratch = try Scratch()
    let (claude, codex) = (scratch.hook(), scratch.hook(.codex))
    try claude.add()
    try codex.add()
    try claude.remove()
    #expect(codex.isAdded && FileManager.default.fileExists(atPath: codex.script.path))
    #expect(claude.socket != codex.socket && claude.backup != codex.backup)
  }

  @Test func itsNoticesSayOnlyThatSomethingHappened() throws {
    func notice(_ text: String) -> HookNotice? { HookNotice(json: Data(text.utf8), tool: .codex) }
    let asked = try #require(
      notice(
        #"{"hook_event_name":"PermissionRequest","session_id":"t","cwd":"/p","tool_name":"Bash","tool_input":{"command":"ls"}}"#
      ))
    #expect(asked.meaning == .needsAnswer(""))
    let done = try #require(
      notice(#"{"hook_event_name":"Stop","session_id":"t","cwd":"/p","last_assistant_message":"Secret plans."}"#))
    #expect(done.meaning == .finished(""))
    #expect(JobWords.finished(done, "", in: "ChatGPT").contains("another conversation"))
    #expect(
      !JobWords.finished(HookNotice(event: "Stop", session: "s", folder: "/p"), "", in: "Code").contains(
        "another conversation"))
  }

  @Test func everyTaskInCodexIsToldOnceForARunOfNotices() async throws {
    let box = HookDeskTests.Box()
    box.tasks.withLock {
      $0 = [
        HookDesk.Running(id: 1, bundleID: "com.openai.codex", appName: "ChatGPT", pid: 1),
        HookDesk.Running(id: 2, bundleID: "com.openai.codex", appName: "ChatGPT", pid: 1),
        HookDesk.Running(id: 3, bundleID: "com.microsoft.VSCode", appName: "Code", pid: 2),
      ]
    }
    let desk = HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in ["Create hello.txt"] },
      deliver: { id, notice in box.delivered.withLock { $0.append((id, notice)) } }, gatherTime: .milliseconds(50))
    for _ in 0..<5 {
      desk.heard(HookNotice(tool: .codex, event: "PermissionRequest", session: "a", folder: "/u/Sosia"))
    }
    desk.heard(HookNotice(tool: .codex, event: "Stop", session: "b", folder: "/u/Other"))
    // Sosia's own brain is never a task's.
    desk.heard(HookNotice(tool: .codex, event: "PermissionRequest", session: "c", folder: "/T/sosia-brain-1"))
    await JobRunnerTests.until("told") { box.delivered.withLock { $0.count } >= 2 }
    try await Task.sleep(for: .milliseconds(120))
    #expect(box.delivered.withLock { $0.map(\.0) } == [1, 2])
    #expect(box.delivered.withLock { $0.allSatisfy { $0.1.asks } })
    // The next ones are told too.
    desk.heard(HookNotice(tool: .codex, event: "Stop", session: "b", folder: "/u/Other", words: "Private."))
    await JobRunnerTests.until("told again") { box.delivered.withLock { $0.count } >= 4 }
    #expect(box.delivered.withLock { $0.last?.1.meaning } == .finished(""))
  }

  @Test func itWaitsForApprovalUntilItsFirstNotice() throws {
    let scratch = try Scratch()
    let box = HookOfferTests.Box()
    let hook = scratch.hook(.codex)
    let offer = HookOffer(answer: nil, hook: hook, saved: { answer in box.saved.withLock { $0.append(answer) } })
    #expect(offer.shouldAsk(for: "com.openai.codex") && !offer.shouldAsk(for: "com.microsoft.VSCode"))
    #expect(offer.answered(.confirmed, ownersOwn: true).contains("press Trust"))
    #expect(offer.status(hook.state).hasPrefix("Not seen working yet"))
    offer.noticeCame()
    offer.noticeCame()
    #expect(offer.status(hook.state).contains("tells background tasks"))
    #expect(box.saved.withLock { $0 } == [.added, .approved])
    // Added afresh, it waits again.
    try offer.remove()
    try offer.add()
    #expect(offer.status(hook.state).hasPrefix("Not seen working yet"))
    // A program that asks for no approval never waits for one.
    let claude = HookOffer(answer: .added, hook: scratch.hook())
    #expect(!claude.status(.added).contains("approval"))
  }

  @Test func eachAnswerIsKeptOnItsOwn() throws {
    var settings = SosiaSettings()
    settings.hookAnswers = [.claudeCode: .declined, .codex: .approved]
    let decoded = try JSONDecoder().decode(SosiaSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.claudeHook == .declined && decoded.codexHook == .approved)
  }
}

/// Which conversation in Codex is a task's (plan 52).
@Suite(.serialized, .timeLimit(.minutes(1)))
struct TaskConversationsTests {
  private static let message = "Fix the parser's \"quoted\" case.\nThen:\n- run the tests\n- tell me — café, 你好"

  private final class Bench {
    let scratch: Scratch
    let hook: CodingHook
    let conversations: TaskConversations
    let listener: HookListener
    let heard: HookListenerTests.Heard

    init() throws {
      let scratch = try Scratch()
      let hook = scratch.hook(.codex)
      try hook.add()
      let heard = HookListenerTests.Heard()
      let listener = HookListener(tool: .codex, socket: hook.socket) { notice in
        heard.notices.withLock { $0.append(notice) }
      }
      try listener.start()
      (self.hook, self.heard, self.listener) = (hook, heard, listener)
      conversations = TaskConversations(file: hook.marks, isWanted: { true })
      self.scratch = scratch
    }

    /// Runs the hook as Codex does. Returns what it printed, which would reach the model.
    func run(_ event: String, _ fields: [String: Any]) async throws -> String {
      let object = fields.merging(["hook_event_name": event]) { $1 }
      let (status, printed) = try await Self.run(
        hook.script, with: try JSONSerialization.data(withJSONObject: object))
      #expect(status == 0)
      return printed
    }

    /// On a thread of its own: waiting for the script on the main actor, or on one of Swift's few shared threads, would
    /// hold up the tests that time things.
    private nonisolated static func run(_ script: URL, with input: Data) async throws -> (Int32, String) {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(with: Result { try runAndWait(script, with: input) }) }
      }
    }

    private nonisolated static func runAndWait(_ script: URL, with input: Data) throws -> (Int32, String) {
      let process = Process()
      process.executableURL = script
      let (stdin, output) = (Pipe(), Pipe())
      process.standardInput = stdin
      process.standardOutput = output
      process.standardError = output
      try process.run()
      stdin.fileHandleForWriting.write(input)
      try stdin.fileHandleForWriting.close()
      let printed = output.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return (process.terminationStatus, String(decoding: printed, as: UTF8.self))
    }

    func send(_ prompt: String, in session: String) async throws {
      #expect(try await run("UserPromptSubmit", ["prompt": prompt, "session_id": session, "cwd": "/p"]).isEmpty)
    }
  }

  /// The whole way: marked, typed, sent and matched by the real script, though the app spaced the list its own way.
  @Test func aTasksMessageGivesItsConversation() async throws {
    let bench = try Bench()
    defer { bench.listener.stop() }
    let token = bench.conversations.begin(7)
    bench.conversations.willType(Self.message, by: 7)
    let mode = try FileManager.default.attributesOfItem(atPath: bench.hook.marks.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    #expect(!(try String(contentsOf: bench.hook.marks, encoding: .utf8)).contains("parser"))
    try await bench.send("Something of the owner's own.", in: "owners")
    #expect(try await bench.run("Stop", ["session_id": "owners", "cwd": "/p"]).isEmpty)
    try await bench.send(
      "# Context\n\n## My request:\n"
        + Self.message.replacingOccurrences(of: "\n- ", with: "\n\n -\u{A0} ")
        .replacingOccurrences(of: "'", with: "’").replacingOccurrences(of: "\"quoted\"", with: "“quoted”"), in: "s-1")
    await JobRunnerTests.until("the match") { bench.heard.count == 2 }
    let notices = bench.heard.notices.withLock { $0 }
    // The owner's own message never left the script.
    #expect(notices.map(\.event) == ["Stop", "UserPromptSubmit"])
    let mark = try #require(notices.last?.mark)
    bench.conversations.sent(mark, in: notices[1].session)
    #expect(bench.conversations.tasks(in: "s-1") == [7] && bench.conversations.isMatched(7))
    // Nothing is waited for now, so nothing is left on disk.
    #expect(!FileManager.default.fileExists(atPath: bench.hook.marks.path))
    // An older task's late end leaves this one alone.
    bench.conversations.end(7, UUID())
    #expect(bench.conversations.isMatched(7))
    bench.conversations.end(7, token)
    #expect(bench.conversations.tasks(in: "s-1").isEmpty)
  }

  /// A line sent by itself, two texts typed into one message, and one that begins with the app's own heading.
  @Test(arguments: [
    (["The first long line here\nand another one"], "The first long line here"),
    (["Please look at the parser", " and then at its tests"], "Please look at the parser and then at its tests"),
    (["Please look at the parser"], "## My request for Codex:\nPlease look at the parser"),
  ])
  func whatIsSentMatchesHoweverItWasTyped(typed: [String], sent: String) async throws {
    let bench = try Bench()
    defer { bench.listener.stop() }
    for text in typed { bench.conversations.willType(text, by: 1) }
    try await bench.send(sent, in: "a")
    await JobRunnerTests.until("the match") { bench.heard.count == 1 }
    bench.conversations.sent(try #require(bench.heard.notices.withLock { $0.first?.mark }), in: "a")
    #expect(bench.conversations.isMatched(1))
  }

  /// A notice `plutil` can't read still comes; a message it can't read never does.
  @Test func aNoticeWithANulStillComes() async throws {
    let bench = try Bench()
    defer { bench.listener.stop() }
    try await bench.send("The owner's own \0 message, with \"hook_event_name\":\"Stop\" in it", in: "owners")
    #expect(try await bench.run("Stop", ["session_id": "s", "cwd": "/p", "last_assistant_message": "a\0b"]).isEmpty)
    await JobRunnerTests.until("the notice") { bench.heard.count >= 1 }
    #expect(bench.heard.notices.withLock { $0.map(\.event) } == ["Stop"])
  }

  private static func marks(_ file: URL) throws -> [String] {
    try String(contentsOf: file, encoding: .utf8).split(separator: "\n").dropFirst().map(String.init)
  }

  @Test func theSameTextFromTwoTasksMatchesNeither() throws {
    let scratch = try Scratch()
    let file = scratch.url.appending(path: "marks")
    let conversations = TaskConversations(file: file, isWanted: { true })
    let second = conversations.begin(2)
    conversations.willType("Please run the tests again", by: 1)
    conversations.willType("Please run the tests again.", by: 2)
    let mark = try #require(try Self.marks(file).first)
    conversations.sent(mark, in: "s")
    #expect(conversations.tasks(in: "s").isEmpty)
    // With one of them gone it is plain again.
    conversations.end(2, second)
    conversations.sent(mark, in: "s")
    #expect(conversations.tasks(in: "s") == [1])
  }

  /// A short text can't say which conversation, only that the task is still in its own. Until it is seen there, the
  /// task hears of the others too.
  @Test func shortTextOnlyConfirms() throws {
    let scratch = try Scratch()
    let file = scratch.url.appending(path: "marks")
    let conversations = TaskConversations(file: file, isWanted: { true })
    conversations.willType("yes, carry on!", by: 1)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    conversations.willType("Please run the tests again", by: 1)
    for mark in try Self.marks(file) { conversations.sent(mark, in: "own") }
    #expect(conversations.isMatched(1))
    conversations.willType("yes", by: 1)
    #expect(!conversations.isMatched(1) && conversations.tasks(in: "own") == [1])
    let short = try #require(try Self.marks(file).first)
    conversations.sent(short, in: "owners")
    #expect(!conversations.isMatched(1))
    conversations.sent(short, in: "own")
    #expect(conversations.isMatched(1) && !conversations.canRelyOnNotices(1))
    conversations.heardEnd()
    #expect(conversations.canRelyOnNotices(1))
  }

  @Test func withoutTheHookNothingIsWritten() throws {
    let scratch = try Scratch()
    let file = scratch.url.appending(path: "marks")
    TaskConversations(file: file, isWanted: { false }).willType("Please run the tests again", by: 1)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }

  /// The owner's own conversations wake only a task whose own isn't known.
  @Test func aMatchedTaskHearsOnlyItsOwn() async throws {
    let scratch = try Scratch()
    let file = scratch.url.appending(path: "marks")
    let conversations = TaskConversations(file: file, isWanted: { true })
    conversations.willType("Please run the tests again", by: 1)
    let mark = try #require(try Self.marks(file).first)
    let box = HookDeskTests.Box()
    box.tasks.withLock {
      $0 = [1, 2].map { HookDesk.Running(id: $0, bundleID: "com.openai.codex", appName: "ChatGPT", pid: 1) }
    }
    let desk = HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in [] },
      deliver: { id, notice in box.delivered.withLock { $0.append((id, notice)) } }, conversations: conversations,
      gatherTime: .milliseconds(50))
    var match = HookNotice(tool: .codex, event: "UserPromptSubmit", session: "own", folder: "")
    match.mark = mark
    #expect(match.showsHookWorks)
    desk.heard(match)
    desk.heard(HookNotice(tool: .codex, event: "Stop", session: "owners", folder: "/p", words: "Private."))
    await JobRunnerTests.until("the other task") { box.delivered.withLock { $0.count } == 1 }
    #expect(box.delivered.withLock { $0[0].0 == 2 && $0[0].1.meaning == .finished("") })
    desk.heard(HookNotice(tool: .codex, event: "Stop", session: "own", folder: "/p", words: "All pass."))
    await JobRunnerTests.until("its own") { box.delivered.withLock { $0.count } == 2 }
    try await Task.sleep(for: .milliseconds(80))
    #expect(box.delivered.withLock { $0.count == 2 && $0[1].0 == 1 && $0[1].1.meaning == .finished("All pass.") })
  }

  /// A hook added before the third event is offered again, and what it had is kept.
  @Test func anOlderHookIsPutRight() throws {
    let scratch = try Scratch()
    let hook = scratch.hook(.codex)
    try hook.add()
    var object = try readJSON(hook.settings)
    var hooks = try #require(object["hooks"] as? [String: Any])
    hooks["UserPromptSubmit"] = nil
    object["hooks"] = hooks
    try JSONSerialization.data(withJSONObject: object).write(to: hook.settings)
    #expect(hook.state == .partial)
    try hook.add()
    #expect(hook.isAdded)
    let again = try #require(try readJSON(hook.settings)["hooks"] as? [String: [Any]])
    #expect(again.values.allSatisfy { $0.count == 1 })
  }
}
