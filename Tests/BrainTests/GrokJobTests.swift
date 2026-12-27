import Foundation
import Synchronization
import Testing

@testable import Brain

/// A scripted stand-in for `grok agent stdio` 1.0.116. It answers the opening as the real one did on 26 December 2026.
final class FakeGrok: LineTransport {
  let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let signIn: JSONValue
  private let isGrok: Bool?
  private let isGone: Bool
  /// How many pages of nothing new its list has before the last.
  private let pages: Int
  private let state = Mutex((written: [JSONValue](), killed: false))

  init(signIn: JSONValue = "cached_token", isGrok: Bool? = true, isGone: Bool = false, pages: Int = 0) {
    (lines, output) = AsyncStream.makeStream()
    (self.signIn, self.isGrok, self.isGone, self.pages) = (signIn, isGrok, isGone, pages)
  }

  var written: [JSONValue] { state.withLock { $0.written } }
  func sent(_ method: String) -> [JSONValue] {
    written.filter { $0["method"]?.string == method }.compactMap { $0["params"] }
  }
  func answer(to id: Int) -> JSONValue? { written.first { $0["method"] == nil && $0["id"]?.whole == id } }

  func writeLine(_ text: String) -> Bool {
    guard let message = JSONValue.parse(text) else { return false }
    let isOpen = state.withLock { state in
      if !state.killed { state.written.append(message) }
      return !state.killed
    }
    guard isOpen else { return false }
    let reply = { (result: JSONValue) in self.emit(["id": message["id"] ?? .null, "result": result]) }
    switch message["method"]?.string {
    case "initialize":
      reply([
        "protocolVersion": 1, "agentCapabilities": ["sessionCapabilities": ["list": [:], "resume": [:]]],
        "_meta": ["grokShell": isGrok.map(JSONValue.bool) ?? .null, "defaultAuthMethodId": signIn],
      ])
    case "authenticate", "_x.ai/session/rename", "_x.ai/interject": reply([:])
    case "session/new": reply(["sessionId": .string(GrokJobTests.number.uuidString.lowercased())])
    case "session/resume" where isGone:
      emit([
        "id": message["id"] ?? .null,
        "error": ["code": -32603, "message": "Path not found.", "data": ["code": "FS_NOT_FOUND"]],
      ])
    case "session/resume": reply(["models": [:]])
    case "session/list":
      let page = message["params"]?["cursor"]?.string.flatMap { Int($0) } ?? 0
      if page < pages {
        reply([
          "sessions": [["sessionId": .string("p\(page)"), "cwd": "/w", "updatedAt": "2026-12-26T12:30:00+00:00"]],
          "nextCursor": .string("\(page + 1)"),
        ])
        return true
      }
      reply([
        "sessions": [
          ["sessionId": "a", "cwd": "/w/Tide", "title": "Old", "updatedAt": "2026-12-26T10:00:00.149512+00:00"],
          ["sessionId": "b", "cwd": "/w/Pebble", "title": "New", "updatedAt": "2026-12-26T12:00:00+00:00"],
          ["sessionId": "c", "cwd": "/w/Reef", "title": "Open", "updatedAt": "2026-12-25T12:00:00+00:00"],
        ]
      ])
    default: break
    }
    return true
  }

  func closeInput() {}
  func kill() {
    state.withLock { $0.killed = true }
    output.finish()
  }
  func emit(_ value: JSONValue) { output.yield(value.line) }

  func update(_ kind: String, _ more: [String: JSONValue] = [:], isOwn: Bool = false, session: UUID? = nil) {
    emit([
      "method": isOwn ? "_x.ai/session_notification" : "session/update",
      "params": [
        "sessionId": .string((session ?? GrokJobTests.number).uuidString.lowercased()),
        "update": .object(more.merging(["sessionUpdate": .string(kind)]) { $1 }),
      ],
    ])
  }

  func says(_ words: String) {
    update("agent_message_chunk", ["content": ["type": "text", "text": .string(words)]])
    update(
      "response_completed",
      ["usage": ["input_tokens": 400, "output_tokens": 50, "cache_read_input_tokens": 600]], isOwn: true)
  }

  func writesBack(_ words: String) {
    emit([
      "method": "_x.ai/session/interjection",
      "params": ["sessionId": .string(GrokJobTests.number.uuidString.lowercased()), "text": .string(words)],
    ])
  }

  /// Answers the words the job began with.
  func ends(_ reason: String = "end_turn", code: Int? = nil) {
    let id = written.first { $0["method"]?.string == "session/prompt" }?["id"] ?? .null
    if let code {
      emit(["id": id, "error": ["code": .number(Double(code)), "message": "Something private."]])
    } else {
      emit(["id": id, "result": ["stopReason": .string(reason)]])
    }
  }
}

/// Jobs handed over to Grok Build (plan 91).
@Suite(.timeLimit(.minutes(1)))
struct GrokJobTests {
  static let number = UUID(uuidString: "01A2B30D-E83A-77F0-9343-E4A58641DD3C") ?? UUID()

  static let id = number.uuidString.lowercased()

  private final class Lab: Sendable {
    let fake: FakeGrok
    let ends = Mutex(0)
    let events = Mutex<[AgentWorkEvent]>([])
    init(_ fake: FakeGrok = FakeGrok()) { self.fake = fake }

    func start(_ session: UUID? = nil, tokens: Int? = 0) async throws -> GrokJob {
      let job = try await GrokJob.open(
        fake, session: session, name: "Tide", words: "Show the tides", folder: URL(filePath: "/tmp/Tide"),
        tokens: tokens
      ) { [self] in
        ends.withLock { $0 += 1 }
        fake.kill()
      }
      Task { for await event in job.events { events.withLock { $0.append(event) } } }
      return job
    }

    func heard(_ event: AgentWorkEvent) async -> Bool { await until { events.withLock { $0.contains(event) } } }
    func until(_ isSo: () -> Bool) async -> Bool {
      for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
      return isSo()
    }
  }

  @Test func itStartsInItsAutoModeWithOnlyWhatItBuildsWith() async throws {
    let lab = Lab()
    let job = try await lab.start()
    let start = try #require(lab.fake.sent("session/new").first)
    #expect(start["cwd"]?.string == "/tmp/Tide" && start["mcpServers"] == [])
    #expect(start["_meta"]?["autoMode"]?.bool == true && start["_meta"]?["yoloMode"]?.bool == false)
    let off = start["_meta"]?["agentProfile"]?["disallowedTools"]?.array?.compactMap(\.string) ?? []
    #expect(Set(["search_tool", "use_tool", "spawn_subagent", "send_feedback"]).isSubset(of: off))
    // The model is the owner's own choice in Grok Build.
    #expect(start["model"] == nil && lab.fake.written.allSatisfy { $0["jsonrpc"]?.string == "2.0" })
    #expect(lab.fake.sent("_x.ai/session/rename").first?["title"]?.string == "Tide")
    #expect(lab.fake.sent("session/prompt").first?["prompt"]?.array?.first?["text"]?.string == "Show the tides")
    #expect(await lab.heard(.began(ConversationNumber(Self.number))))
    job.stop()
  }

  @Test func carryingOnKeepsTheConversationAndItsCount() async throws {
    let lab = Lab()
    let job = try await lab.start(Self.number, tokens: 1_000)
    #expect(lab.fake.sent("session/resume").first?["sessionId"]?.string == Self.number.uuidString.lowercased())
    #expect(lab.fake.sent("session/new").isEmpty && lab.fake.sent("_x.ai/session/rename").isEmpty)
    lab.fake.says("On it.")
    #expect(await lab.heard(.tokens(1_450)))
    job.stop()
    // A count Sosia has lost isn't begun again from nothing.
    let blind = Lab()
    let other = try await blind.start(Self.number, tokens: nil)
    blind.fake.says("On it.")
    blind.fake.ends()
    #expect(await blind.heard(.ended(.finished("On it."))))
    #expect(blind.events.withLock { !$0.contains { if case .tokens = $0 { true } else { false } } })
    other.stop()
    let gone = Lab(FakeGrok(isGone: true))
    await #expect(throws: ConversationGone()) { try await gone.start(Self.number) }
    #expect(gone.ends.withLock { $0 } == 1)
  }

  /// A key's sign-in would bill the key.
  @Test(arguments: ["xai.api_key", .null] as [JSONValue])
  func onlyAPlansSignInWillDo(_ signIn: JSONValue) async {
    let lab = Lab(FakeGrok(signIn: signIn))
    await #expect(throws: BrainFailure(GrokWords.signedOut)) { try await lab.start() }
    #expect(lab.fake.sent("session/new").isEmpty && lab.ends.withLock { $0 } == 1)
  }

  @Test func anotherProgramOfThatNameIsNotUsed() async {
    let lab = Lab(FakeGrok(isGrok: nil))
    await #expect(throws: BrainFailure(GrokWords.tooOld)) { try await lab.start() }
  }

  /// The unified build, 2.0: its own names for the tools, its tokens only at a turn's end, and no word of a whole reply.
  @Test func theUnifiedBuildWillDoToo() async throws {
    let lab = Lab(FakeGrok(isGrok: false))
    let job = try await lab.start()
    let rules = try #require(lab.fake.sent("session/new").first?["_meta"]?["rules"]?.string)
    #expect(rules.contains("TodoWrite") && rules.contains("AskQuestion") && !rules.contains("todo_write"))
    #expect(GrokCli.arguments.starts(with: ["--deny", "MCPTool(*)", "agent"]))
    let say = { (words: String) in lab.fake.update("agent_message_chunk", ["content": ["text": .string(words)]]) }
    let done = {
      lab.fake.update(
        "turn_completed",
        ["stop_reason": "end_turn", "usage": ["inputTokens": 1_000, "cachedReadTokens": 600, "outputTokens": 50]],
        isOwn: true)
    }
    job.say("Use green")
    lab.fake.writesBack("Use green")
    say("One.")
    lab.fake.emit([
      "method": "_x.ai/session/steer_settled", "params": ["sessionId": .string(Self.id), "state": "delivered"],
    ])
    say("Two.")
    done()
    #expect(await lab.heard(.tokens(450)))
    lab.fake.ends()
    #expect(await lab.heard(.ended(.finished("Two."))))
  }

  @Test func itInheritsNoKeyAndRunsNoOtherToolsHooks() {
    let given = ["HOME": "/h", "XAI_API_KEY": "x", "GROK_CLI_CHAT_PROXY_BASE_URL": "x", "GROK_HOME": "/g"]
    let environment = GrokCli.environment(parent: given, cli: "/a/grok", path: "/opt/bin")
    #expect(environment["XAI_API_KEY"] == nil && environment["GROK_CLI_CHAT_PROXY_BASE_URL"] == nil)
    #expect(environment["GROK_HOME"] == "/g" && environment["PATH"] == "/opt/bin")
    #expect(environment["GROK_CLAUDE_HOOKS_ENABLED"] == "0" && environment["GROK_TELEMETRY_ENABLED"] == "0")
  }

  @Test func itsStepsItsTokensAndItsLastWordsAreTold() async throws {
    let lab = Lab()
    _ = try await lab.start()
    lab.fake.update(
      "plan",
      ["entries": [["content": "Look", "status": "completed"], ["content": "Build", "status": "in_progress"]]])
    #expect(
      await lab.heard(
        .steps([.init(id: "0", name: "Look", state: .done), .init(id: "1", name: "Build", state: .doing)])))
    lab.fake.says("I'll look first.")
    // What was new and what was written, without what was read again.
    #expect(await lab.heard(.tokens(450)))
    lab.fake.update("tool_call", ["title": "write"])
    lab.fake.says("Another's words.")
    lab.fake.update("tool_call", ["title": "write"])
    // Another conversation's aren't the job's.
    lab.fake.update("agent_message_chunk", ["content": ["text": "Not mine."]], session: UUID())
    lab.fake.update("agent_message_chunk", ["content": ["text": "It "]])
    lab.fake.says("works.")
    lab.fake.ends()
    #expect(await lab.heard(.ended(.finished("It works."))))
    #expect(await lab.until { lab.ends.withLock { $0 } > 0 })
  }

  /// As the real 1.0 and 2.0 tell them.
  @Test func whatItDoesIsTold() async throws {
    let lab = Lab()
    _ = try await lab.start()
    let tell = { (id: String, more: [String: JSONValue]) in
      lab.fake.update("tool_call_update", more.merging(["toolCallId": .string(id)]) { $1 })
    }
    tell("p", ["kind": "think", "title": "Updating plan"])
    tell("p", ["status": "completed"])
    tell("w", ["kind": "edit", "title": "Write `/w/Tide.swift`", "locations": [["path": "/w/Tide.swift"]]])
    tell("w", ["status": "completed"])
    // 2.0 names a file only once it has written the whole of it.
    lab.fake.update("tool_call", ["toolCallId": "c", "_meta": ["x.ai/tool": ["kind": "write"]]])
    tell("c", ["kind": "edit", "rawInput": ["file_path": "/w/b.swift"]])
    tell("c", ["kind": "edit", "status": "in_progress", "locations": [["path": "/w/b.swift"]]])
    tell("c", ["kind": "edit", "status": "failed"])
    lab.fake.ends()
    // The end itself is told last.
    #expect(await lab.heard(.ended(.finished(""))))
    let told = lab.events.withLock { $0.filter(\.isAct) }
    #expect(
      told == [
        .does(id: "w", .write("/w/Tide.swift")), .did(id: "w", isDone: true), .does(id: "c", .write("")),
        .does(id: "c", .write("/w/b.swift")), .did(id: "c", isDone: false),
      ])
  }

  @Test func aQuestionWaitsForTheOwner() async throws {
    let lab = Lab()
    let job = try await lab.start()
    let ask = { (id: Int) in
      lab.fake.emit([
        "id": .number(Double(id)), "method": "_x.ai/ask_user_question",
        "params": [
          "sessionId": "x",
          "questions": [["question": "Which colour?", "options": [["label": "Blue"], ["label": "Red"]]]],
        ],
      ])
    }
    let question = [AgentQuestion("Which colour?", choices: ["Blue", "Red"])]
    ask(0)
    #expect(await lab.heard(.asks(id: "0", question)))
    // A question isn't a step to let through.
    job.allow("0")
    #expect(lab.fake.answer(to: 0) == nil)
    job.answer("0", ["Which colour?": "Red"])
    #expect(lab.fake.answer(to: 0)?["result"]?["answers"] == ["Which colour?": ["Red"]])
    ask(1)
    #expect(await lab.heard(.asks(id: "1", question)))
    job.answer("1", ["Which colour?": "Purple please"])
    let own = lab.fake.answer(to: 1)?["result"]
    #expect(own?["answers"] == ["Which colour?": ["Other"]])
    #expect(own?["annotations"] == ["Which colour?": ["notes": "Purple please"]])
    job.stop()
  }

  @Test func aStepLeftToTheOwnerIsShownWholeAndAllowedOnce() async throws {
    let lab = Lab()
    let job = try await lab.start()
    let ask = { (id: Int, call: JSONValue, options: [JSONValue]) in
      lab.fake.emit([
        "id": .number(Double(id)), "method": "session/request_permission",
        "params": ["sessionId": "x", "toolCall": call, "options": .array(options)],
      ])
    }
    let options: [JSONValue] = [
      ["optionId": "always", "kind": "allow_always"], ["optionId": "yes", "kind": "allow_once"],
      ["optionId": "no", "kind": "reject_once"],
    ]
    ask(1, ["title": "Execute", "rawInput": ["variant": "Bash", "command": "git push", "description": "d"]], options)
    #expect(await lab.heard(.wants(id: "1", "git push")))
    job.allow("1")
    #expect(lab.fake.answer(to: 1)?["result"] == ["outcome": ["outcome": "selected", "optionId": "yes"]])
    ask(2, ["title": "Write `/etc/x`", "rawInput": ["file_path": "/etc/x"]], options)
    #expect(await lab.heard(.wants(id: "2", #"Write `/etc/x` {"file_path":"/etc/x"}"#)))
    job.refuse("2", because: "Not there.")
    // A no without its reason would end the turn, and with it the job.
    #expect(
      lab.fake.answer(to: 2)?["result"] == [
        "outcome": ["outcome": "selected", "optionId": "no"], "_meta": ["followup_message": "Not there."],
      ])
    #expect(lab.fake.sent("_x.ai/interject").isEmpty)
    // One that doesn't say what, or can only be allowed for good, is refused.
    ask(3, ["title": "Trust me"], options)
    ask(4, ["title": "Execute", "rawInput": ["command": "ls"]], [options[0]])
    #expect(await lab.until { lab.fake.answer(to: 4) != nil })
    let third = lab.fake.answer(to: 3)?["result"]
    #expect(third?["outcome"]?["optionId"] == "no" && third?["_meta"]?["followup_message"]?.string?.isEmpty == false)
    #expect(lab.fake.answer(to: 4)?["result"] == ["outcome": ["outcome": "cancelled"]])
    // Anything else it asks of Sosia is refused.
    lab.fake.emit(["id": 5, "method": "fs/read_text_file", "params": ["path": "/x"]])
    #expect(await lab.until { lab.fake.answer(to: 5)?["error"] != nil })
    job.stop()
  }

  /// Words that come as its turn ends have a turn of their own: the job isn't done before that.
  @Test func wordsThatComeAtTheEndAreStillHeard() async throws {
    let lab = Lab()
    let job = try await lab.start()
    lab.fake.says("All done.")
    #expect(await lab.heard(.tokens(450)))
    job.say("Use green")
    #expect(lab.fake.sent("_x.ai/interject").first?["text"]?.string == "Use green")
    lab.fake.ends()
    lab.fake.update("turn_completed", ["stop_reason": "end_turn"], isOwn: true)
    lab.fake.writesBack("Use green")
    lab.fake.says("Green now.")
    #expect(await lab.heard(.tokens(900)))
    #expect(lab.events.withLock { !$0.contains { if case .ended = $0 { true } else { false } } })
    lab.fake.update("turn_completed", ["stop_reason": "end_turn"], isOwn: true)
    #expect(await lab.heard(.ended(.finished("Green now."))))
  }

  @Test(arguments: [(-32000, GrokWords.signedOut), (-32003, GrokWords.limit), (-32603, GrokWords.ended)])
  func whyItCouldNotGoOnIsSaidWithoutItsMessage(_ code: Int, _ words: String) async throws {
    let lab = Lab()
    _ = try await lab.start()
    lab.fake.ends(code: code)
    #expect(await lab.heard(.ended(.failed(words))))
  }

  @Test func stopEndsItAtOnce() async throws {
    let lab = Lab()
    let job = try await lab.start()
    job.stop()
    #expect(lab.ends.withLock { $0 } > 0)
    #expect(await lab.heard(.ended(.failed(GrokWords.ended))))
    job.say("More")
    #expect(lab.fake.sent("_x.ai/interject").isEmpty)
  }

  // MARK: The list

  @Test func theListHasTheOpenAndTheLatest() async throws {
    let since = try #require(AcpReading.date("2026-12-26T11:00:00.5+00:00"))
    let all = try await SavedConversation.list(AppServer(FakeGrok(), saysVersion: true), open: ["c": 42], since: since)
    #expect(all.map(\.id) == ["b", "c"] && all.map(\.pid) == [nil, 42] && all[0].folder == "/w/Pebble")
    // An open one may be pages back, and a list without an end is given up on.
    let far = try await SavedConversation.list(
      AppServer(FakeGrok(pages: 3), saysVersion: true), open: ["c": 42], since: since)
    #expect(far.map(\.id) == ["p0", "p1", "p2", "b", "c"])
    let endless = try await SavedConversation.list(
      AppServer(FakeGrok(pages: .max), saysVersion: true), open: [:], since: since)
    #expect(endless.count == 10)
    let kept = #"[{"session_id":"a","pid":7,"cwd":"/w"},{"session_id":"b","pid":8,"cwd":"/w"},{"pid":9}]"#
    #expect(GrokCli.open(kept) { $0 == 8 } == ["b": 8])
    #expect(GrokCli.open("not a list") { _ in true }.isEmpty)
  }
}

/// The real `grok` program against a pretend model on this Mac, only when `SOSIA_GROK_TRY` names a folder. It has `bin/grok`;
/// `home/.grok/config.toml`, which names the pretend model's address on 127.0.0.1; and `work`, a git repository. The pretend
/// model lists a step, asks one question, commits, and ends; asked again, it says "Carried on." It uses no account.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_GROK_TRY"] != nil), .timeLimit(.minutes(1)))
struct GrokTryTests {
  @Test func theRealProgramDoesAJob() async throws {
    let place = URL(filePath: ProcessInfo.processInfo.environment["SOSIA_GROK_TRY"] ?? "")
    let cli = place.appending(path: "bin/grok").path
    let home = place.appending(path: "home").path
    let work = place.appending(path: "work")
    let environment = GrokCli.environment(parent: ["HOME": home, "GROK_HOME": home + "/.grok"], cli: cli)
    let run = { (session: UUID?, words: String, tokens: Int) async throws -> GrokJob in
      let child = try ChildProcess(
        executable: cli, arguments: GrokCli.arguments, environment: environment, directory: work.path)
      child.followAll()
      return try await GrokJob.open(
        child, session: session, name: "Tide", words: words, folder: work, tokens: tokens, signIn: "xai.api_key"
      ) { child.killAll() }
    }
    var said: [String] = []
    var number: UUID?
    var count = 0
    for (words, session) in [("Go", false), ("More", true)] {
      let job = try await run(session ? number : nil, words, count)
      for await event in job.events {
        switch event {
        case .began(let id): number = id?.uuid
        case .asks(let id, let questions):
          said.append("asks \(questions.map(\.words))")
          job.answer(id, [questions[0].words: "Purple"])
        case .steps(let steps): said.append("steps \(steps.map(\.state))")
        case .does(_, let act): said.append(act.doing)
        case .did: said.append("did")
        case .tokens(let tokens): count = tokens
        case .wants(_, let what): said.append("wants \(what)")
        case .ended(let end): said.append("ended \(end)")
        case .says(let words): said.append("says \(words)")
        case .usage, .withdrew, .commits: break
        }
      }
    }
    await #expect(throws: ConversationGone()) { try await run(UUID(), "Go", 0) }
    let lister = AppServer(
      try ChildProcess(executable: cli, arguments: GrokCli.arguments, environment: environment, directory: work.path),
      saysVersion: true)
    defer { lister.kill() }
    _ = try await GrokCli.hello(lister)
    let list = try await SavedConversation.list(lister, open: [:], since: .now.addingTimeInterval(-600))
    print("TRY " + said.joined(separator: "\nTRY "), "\nTRY tokens \(count), named \(list.first?.name ?? "-")")
    #expect(list.contains { UUID(uuidString: $0.id) == number && $0.name == "Tide" })
    #expect(said.contains { $0.hasPrefix("steps") } && said.contains { $0.hasPrefix("asks") } && count > 0)
    #expect(said.firstIndex(of: "Running a command").map { said[$0 + 1] } == "did")
    #expect(said.last == #"ended finished("Carried on.")"#)
  }
}

extension AgentWorkEvent {
  var isAct: Bool {
    switch self {
    case .does, .did: true
    default: false
    }
  }
}
