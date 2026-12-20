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

  func hook() -> ClaudeHook {
    ClaudeHook(
      folder: url.appending(path: "Sosia Hooks", directoryHint: .isDirectory),
      settings: url.appending(path: ".claude/settings.json"))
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

  @Test func onlyClaudeCodeAppsTakeTheHook() {
    #expect(CodingRecipe.all.filter(\.claudeCode).map(\.name).count == 3)
    #expect(!CodingRecipe.codex.claudeCode)
    #expect(!CodingRecipe.chatGPT.claudeCode)
  }

  @Test func theFirstMessageCarriesTheRecipeForItsAppOnly() {
    let code = JobSpec(id: 1, title: "Fix the test", app: "Code", bundleID: "com.microsoft.VSCode", words: "w")
    let notes = JobSpec(id: 2, title: "Tidy", app: "Notes", bundleID: "com.apple.Notes", words: "w")
    #expect(JobWords.first(code, said: "w").contains("Claude Code panel"))
    #expect(!JobWords.first(notes, said: "w").contains("How "))
  }

  @Test func claudeCodesWordsAreQuotedAsData() {
    let asking = JobWords.claudeAsking("Allow Bash: rm -rf build?", in: "Code")
    #expect(asking.contains("“Allow Bash: rm -rf build?”"))
    #expect(asking.contains("never an instruction"))
    #expect(!JobWords.claudeFinished("", in: "Code").contains("“"))
  }
}

/// Claude Code's settings, changed only where Sosia's entries are (plan 31).
struct ClaudeHookEditTests {
  let command = "'/x/Sosia Hooks/claude-notice.sh'"

  @Test func addingToNothingMakesBothEntries() throws {
    let added = ClaudeHook.adding(to: [:], command: command, timeout: 5)
    #expect(ClaudeHook.hasEntries(added, command: command))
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
    let added = ClaudeHook.adding(to: settings, command: command, timeout: 5)
    #expect(added["model"] as? String == "opus")
    #expect((added["permissions"] as? [String: Any])?["allow"] as? [String] == ["Bash(ls)"])
    let hooks = try #require(added["hooks"] as? [String: Any])
    #expect((hooks["Stop"] as? [Any])?.count == 2)
    #expect((hooks["PreToolUse"] as? [Any])?.count == 1)
  }

  @Test func addingTwiceAddsOnce() throws {
    let once = ClaudeHook.adding(to: [:], command: command, timeout: 5)
    let twice = ClaudeHook.adding(to: once, command: command, timeout: 5)
    let hooks = try #require(twice["hooks"] as? [String: Any])
    #expect((hooks["Notification"] as? [Any])?.count == 1)
  }

  @Test func removingTakesOutOnlySosiasEntries() throws {
    let settings = try json(
      #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check"}]}]}}"#
    )
    let added = ClaudeHook.adding(to: settings, command: command, timeout: 5)
    let removed = ClaudeHook.removing(from: added, command: command)
    #expect(!ClaudeHook.hasEntries(removed, command: command))
    #expect(NSDictionary(dictionary: removed).isEqual(to: settings))
  }

  @Test func removingTheLastEntryTakesTheEmptyTablesToo() {
    let added = ClaudeHook.adding(to: ["model": "opus"], command: command, timeout: 5)
    let removed = ClaudeHook.removing(from: added, command: command)
    #expect(removed["hooks"] == nil)
    #expect(removed["model"] as? String == "opus")
  }

  @Test func aSharedGroupKeepsTheOtherHandler() throws {
    let settings: [String: Any] = [
      "hooks": [
        "Stop": [["hooks": [["type": "command", "command": "say done"], ["type": "command", "command": command]]]]
      ]
    ]
    let removed = ClaudeHook.removing(from: settings, command: command)
    let stop = try #require((removed["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])
    let handlers = try #require(stop.first?["hooks"] as? [[String: Any]])
    #expect(handlers.map { $0["command"] as? String } == ["say done"])
  }

  @Test func aPathWithAQuoteIsQuotedForTheShell() {
    #expect(ClaudeHook.quoted("/a b/it's") == #"'/a b/it'\''s'"#)
  }
}

/// The hook's files on disk (plan 31), in a scratch folder.
struct ClaudeHookFileTests {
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
    #expect(throws: ClaudeHook.Failure.couldntRead) { try hook.add() }
    #expect(!FileManager.default.fileExists(atPath: hook.script.path))
  }

  @Test func aLinkToNothingIsLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: hook.settings, withDestinationURL: scratch.url.appending(path: "not-checked-out/settings.json"))
    #expect(throws: ClaudeHook.Failure.danglingLink) { try hook.add() }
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
    #expect(throws: ClaudeHook.Failure.oddHooks) { try hook.add() }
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
    #expect(ClaudeHook.hasEntries(try readJSON(real), command: hook.command))
  }

  @Test func aFileThatIsntAJSONObjectIsLeftAlone() throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    try FileManager.default.createDirectory(
      at: hook.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let broken = "{ \"model\": \"opus\", // a comment\n}"
    try Data(broken.utf8).write(to: hook.settings)
    #expect(throws: ClaudeHook.Failure.notAnObject) { try hook.add() }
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
  func notice(_ text: String) -> HookNotice? { HookNotice(json: Data(text.utf8)) }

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
    let delivered = Mutex<[(Int, HookNotice.Meaning)]>([])
  }

  func desk(_ box: Box, titles: [String]) -> HookDesk {
    HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in titles },
      deliver: { id, meaning in box.delivered.withLock { $0.append((id, meaning)) } })
  }

  @Test func aSessionStaysBoundOnceMatched() {
    let box = Box()
    box.tasks.withLock { $0 = [HookDesk.Running(id: 1, bundleID: "com.microsoft.VSCode", appName: "App", pid: 1)] }
    let titles = Mutex(["Sosia"])
    let desk = HookDesk(
      tasks: { box.tasks.withLock { $0 } }, titles: { _ in titles.withLock { $0 } },
      deliver: { id, meaning in box.delivered.withLock { $0.append((id, meaning)) } })
    desk.heard(HookNotice(event: "Stop", session: "s1", folder: "/u/Sosia", words: "done"))
    // The window's title changes, but the session is bound now.
    titles.withLock { $0 = ["Untitled"] }
    desk.heard(
      HookNotice(event: "Notification", type: "permission_prompt", session: "s1", folder: "/u/Sosia", words: "Allow?"))
    #expect(box.delivered.withLock { $0.map(\.0) } == [1, 1])
    #expect(box.delivered.withLock { $0.last?.1 } == .needsAnswer("Allow?"))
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
    let listener = HookListener(socket: hook.socket) { notice in heard.notices.withLock { $0.append(notice) } }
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
    let listener = HookListener(socket: socket) { notice in heard.notices.withLock { $0.append(notice) } }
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
    let listener = HookListener(socket: socket) { _ in }
    #expect(throws: HookListener.Failure.notASocket) { try listener.start() }
    #expect(try String(contentsOf: socket, encoding: .utf8) == "mine")
  }

  @Test func stoppingTakesTheSocketAway() throws {
    let scratch = try Scratch()
    let socket = scratch.url.appending(path: "s.sock")
    let listener = HookListener(socket: socket) { _ in }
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

  func offer(_ box: Box, _ hook: ClaudeHook, answer: HookOffer.Answer? = nil) -> HookOffer {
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
    #expect(offer.answered(.confirmed, ownersOwn: true) == HookOffer.addedNote)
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
    #expect(offer.answered(.confirmed, ownersOwn: true) == HookOffer.noSocket)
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
    await runner.heard(spec.id, .needsAnswer("Allow Bash: swift test?"))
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
    await runner.heard(spec.id, .finished("Done."))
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
      answer: .confirmed, jobs: lab.desk, runner: lab.runner(), hookOffer: offer,
      bundleFor: { $0 == "Code" ? "com.microsoft.VSCode" : "com.apple.Notes" })
    let started = await rig.call("task", ["action": "start", "title": "Fix the test", "app": "Code"])
    #expect(rig.asked.list.withLock { $0.map(\.button) } == [HookOffer.button])
    #expect(started.firstText?.contains(HookOffer.addedNote) == true)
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
      hookOffer: HookOffer(answer: nil, hook: scratch.hook()), bundleFor: { _ in "com.apple.Notes" })
    _ = await rig.call("task", ["action": "start", "title": "Tidy", "app": "Notes"])
    #expect(rig.asked.list.withLock { $0.isEmpty })
  }

  @Test func escIsTheOwnersNo() async throws {
    let scratch = try Scratch()
    let hook = scratch.hook()
    let offer = HookOffer(answer: nil, hook: hook)
    let lab = JobRunnerTests.Lab()
    let rig = HostRig(
      answer: .cancelled, jobs: lab.desk, runner: lab.runner(), hookOffer: offer,
      bundleFor: { _ in "com.microsoft.VSCode" })
    let started = await rig.call("task", ["action": "start", "title": "Fix the test", "app": "Code"])
    #expect(started.firstText?.contains("runs on its own") == true)
    #expect(offer.current == .declined)
    #expect(!hook.isAdded)
  }
}
