import Foundation
import Synchronization
import Testing

@testable import Brain

/// A scripted stand-in for `opencode acp` 2.6.1 and `hermes acp` 1.0.7. It answers the opening as the real ones did on 26
/// December 2026.
final class FakeAcp: LineTransport {
  let lines: AsyncStream<String>
  private let output: AsyncStream<String>.Continuation
  private let hello: JSONValue
  private let gone: JSONValue?
  private let state = Mutex((written: [JSONValue](), ended: false, saved: [JSONValue]()))
  var saved: [JSONValue] {
    get { state.withLock { $0.saved } }
    set { state.withLock { $0.saved = newValue } }
  }

  static let number = "ses_d4c6e94d0ffesnHAtxBfG5ZjJ2"

  static func hello(_ program: AcpProgram) -> [String: JSONValue] {
    [
      "protocolVersion": 1,
      "agentInfo": ["name": program.worksElsewhere ? "hermes-agent" : "OpenCode", "version": "2.6.1"],
      "agentCapabilities": ["sessionCapabilities": ["list": [:], "resume": [:]]],
      "_meta": ["steering": ["supported": true]], "authMethods": [["id": "custom"], ["id": "hermes-setup"]],
    ]
  }

  init(_ program: AcpProgram, without missing: String? = nil, gone: JSONValue? = nil) {
    (lines, output) = AsyncStream.makeStream()
    var hello = Self.hello(program)
    if let missing { hello[missing] = nil }
    (self.hello, self.gone) = (.object(hello), gone)
  }

  var written: [JSONValue] { state.withLock { $0.written } }
  func sent(_ method: String) -> [JSONValue] {
    written.filter { $0["method"]?.string == method }.compactMap { $0["params"] }
  }
  func answer(to id: Int) -> JSONValue? {
    written.first { $0["method"] == nil && $0["id"]?.whole == id }?["result"]
  }
  /// The last words of each message.
  var prompts: [String] {
    sent("session/prompt").compactMap { $0["prompt"]?.array?.last?["text"]?.string }
  }

  func writeLine(_ text: String) -> Bool {
    guard let message = JSONValue.parse(text) else { return false }
    let isOpen = state.withLock { state in
      if !state.ended { state.written.append(message) }
      return !state.ended
    }
    guard isOpen else { return false }
    let reply = { (result: JSONValue) in _ = self.emit(["id": message["id"] ?? .null, "result": result]) }
    switch message["method"]?.string {
    case "initialize": reply(hello)
    case "session/new": reply(["sessionId": .string(Self.number)])
    case "session/resume":
      if let gone { return emit(["id": message["id"] ?? .null, "error": gone]) }
      // The whole conversation again, before the answer.
      update("plan", ["entries": [["content": "Old", "status": "pending"]]])
      update("agent_message_chunk", ["content": ["type": "text", "text": "Old words"]])
      reply([:])
    case "session/set_mode": reply([:])
    case "session/list": reply(["sessions": .array(saved)])
    case "session/prompt" where message["params"]?["prompt"]?.array?.first?["text"]?.string?.hasPrefix("/title") == true:
      reply(["stopReason": "end_turn"])
    default: break
    }
    return true
  }

  func closeInput() {}
  func kill() {
    state.withLock { $0.ended = true }
    output.finish()
  }
  @discardableResult func emit(_ value: JSONValue) -> Bool {
    output.yield(value.line)
    return true
  }

  func update(_ kind: String, _ more: [String: JSONValue] = [:], session: String = number) {
    emit([
      "method": "session/update",
      "params": [
        "sessionId": .string(session), "update": .object(more.merging(["sessionUpdate": .string(kind)]) { $1 }),
      ],
    ])
  }

  func says(_ words: String) { update("agent_message_chunk", ["content": ["type": "text", "text": .string(words)]]) }

  /// Answers the request that went with these words.
  func answers(_ words: String, _ result: JSONValue) {
    let request = written.last {
      $0["method"] != nil && $0["params"]?["prompt"]?.array?.last?["text"]?.string == words
    }
    emit(["id": request?["id"] ?? .null, "result": result])
  }
  func ends(_ words: String = "Make it.", _ reason: String = "end_turn", used: Int = 0) {
    answers(
      words,
      [
        "stopReason": .string(reason),
        "usage": ["inputTokens": .number(Double(used)), "outputTokens": 0, "cachedReadTokens": 900],
      ])
  }
}

/// Jobs handed over to OpenCode and Hermes (plan 94).
@Suite(.timeLimit(.minutes(1)))
struct AcpJobTests {
  private static func open(
    _ fake: FakeAcp, _ program: AcpProgram, resuming: Bool = false, words: String = "Make it.", tokens: Int? = 0
  ) async throws -> AcpJob {
    try await AcpJob.open(
      fake, program, session: resuming ? ConversationNumber(FakeAcp.number) : nil, name: "Tide  app", words: words,
      folder: URL(filePath: "/w/Tide"), tokens: tokens, end: fake.kill)
  }

  private static func rest(_ job: AcpJob) async -> [AgentWorkEvent] {
    var all: [AgentWorkEvent] = []
    for await event in job.events { all.append(event) }
    return all
  }

  @Test func openCodeIsGivenTheBriefBesideTheWords() async throws {
    let fake = FakeAcp(.openCode)
    let job = try await Self.open(fake, .openCode)
    #expect(fake.sent("session/new") == [["cwd": "/w/Tide", "mcpServers": []]])
    let prompt = try #require(fake.sent("session/prompt").first?["prompt"]?.array)
    #expect(prompt.count == 2 && prompt[0]["resource"]?["text"]?.string?.contains("todowrite") == true)
    #expect(prompt[1]["text"]?.string == "Make it.")
    fake.update("tool_call", ["toolCallId": "t1", "name": "todowrite", "kind": "other", "rawInput": [:]])
    let todos: JSONValue = [
      ["content": "Write", "status": "in_progress"], ["content": "Drop", "status": "cancelled"],
      ["content": "Check", "status": "pending"],
    ]
    fake.update("tool_call_update", ["toolCallId": "t1", "kind": "other", "rawInput": ["todos": todos]])
    fake.says("Working.")
    fake.update("tool_call", ["toolCallId": "t2", "name": "shell", "kind": "execute"])
    fake.update("tool_call_update", ["toolCallId": "t2", "status": "completed"])
    fake.says("Another's.")
    fake.update("agent_message_chunk", ["content": ["type": "text", "text": "No."]], session: "ses_other")
    fake.ends(used: 450)
    #expect(
      await Self.rest(job) == [
        .began(ConversationNumber(FakeAcp.number)),
        .steps([
          AgentStep(id: "0", name: "Write", state: .doing), AgentStep(id: "2", name: "Check", state: .waiting),
        ]),
        .says("Working."), .does(id: "t2", .run), .did(id: "t2", isDone: true), .tokens(450),
        .ended(.finished("Another's.")),
      ])
  }

  @Test func hermesIsSetToWorkByItselfAndNamed() async throws {
    let fake = FakeAcp(.hermes)
    let job = try await Self.open(fake, .hermes, words: "/help me")
    #expect(fake.sent("session/set_mode").first?["modeId"] == "accept_edits")
    #expect(fake.prompts.first == "/title Tide app")
    let words = try #require(fake.prompts.last)
    // The words are never a command to it, and the brief stands before them.
    #expect(words.hasPrefix("Sosia, an assistant") && words.hasSuffix("The job:\nThe owner says: /help me"))
    fake.update("plan", ["entries": [["content": "Write", "status": "completed"]]])
    fake.ends(words, used: 100)
    let all = await Self.rest(job)
    #expect(all.contains(.steps([AgentStep(id: "0", name: "Write", state: .done)])) && all.contains(.tokens(100)))
  }

  /// What was said before isn't news, and a brief is given once.
  @Test func whatItTellsAgainAsItOpensIsSkipped() async throws {
    let fake = FakeAcp(.hermes)
    let job = try await Self.open(fake, .hermes, resuming: true, words: "More.", tokens: 1_000)
    #expect(fake.prompts == ["More."])
    // Its counter began again, then goes on.
    fake.ends("More.", used: 300)
    #expect(
      await Self.rest(job) == [.began(ConversationNumber(FakeAcp.number)), .tokens(1_300), .ended(.finished(""))])
    var reader = AcpJobReader(.hermes, session: "s", tokens: 1_000)
    reader.turn = "1"
    let usage: JSONValue = ["stopReason": "end_turn", "usage": ["inputTokens": 1_200, "outputTokens": 50]]
    // One that is ahead has counted those before.
    #expect(reader.read(.answer(id: "1", .success(usage))).events == [.tokens(1_250)])
    var unknown = AcpJobReader(.hermes, session: "s", tokens: nil)
    unknown.turn = "1"
    #expect(unknown.read(.answer(id: "1", .success(usage))).events.isEmpty)
  }

  @Test(arguments: [true, false])
  func aQuestionIsAnsweredByItsForm(_ isOwn: Bool) async throws {
    let fake = FakeAcp(.openCode)
    let job = try await Self.open(fake, .openCode)
    let colour: JSONValue = [
      "type": "string", "title": "Colour", "description": "Which colour?",
      "oneOf": [["const": "b", "title": "Blue"], ["const": "r", "title": "Red"]],
    ]
    let sizes: JSONValue = [
      "type": "array", "description": "Which sizes?", "items": ["type": "string", "enum": ["Small", "Large"]],
    ]
    fake.emit([
      "id": 7, "method": "elicitation/create",
      "params": [
        "sessionId": .string(FakeAcp.number), "message": "Questions", "toolCallId": "t1",
        "requestedSchema": [
          "properties": ["q0": colour, "q0_custom": ["type": "string"], "q1": sizes, "q1_custom": ["type": "string"]]
        ],
      ],
    ])
    for await event in job.events {
      guard case .asks(let id, let questions) = event else { continue }
      #expect(
        questions == [
          AgentQuestion("Which colour?", choices: ["Blue", "Red"]),
          AgentQuestion("Which sizes?", choices: ["Small", "Large"]),
        ])
      job.answer(id, ["Which colour?": isOwn ? "Teal" : "Blue", "Which sizes?": "Large"])
      let content: JSONValue = isOwn ? ["q0_custom": "Teal", "q1": ["Large"]] : ["q0": "b", "q1": ["Large"]]
      #expect(fake.answer(to: 7) == ["action": "accept", "content": content])
      break
    }
    // Hermes's has one field, and its question is the message.
    var reader = AcpJobReader(.hermes, session: "s")
    let news = reader.read(
      .request(
        id: 1, method: "elicitation/create",
        params: ["message": "Go on?", "requestedSchema": ["properties": ["answer": ["type": "string"]]]]))
    #expect(news.asked?.answered(["Go on?": "Yes"]) == ["action": "accept", "content": ["answer": "Yes"]])
    #expect(news.asked?.answered([:]) == ["action": "cancel"])
    // A form Sosia can't show is no question.
    let empty = reader.read(.request(id: 2, method: "elicitation/create", params: ["mode": "url"]))
    #expect(empty.answer?.1 == ["action": "cancel"] && empty.events.isEmpty)
  }

  private static func asks(_ id: Int, _ input: JSONValue, call: String = "t1") -> JSONValue {
    [
      "id": .number(Double(id)), "method": "session/request_permission",
      "params": [
        "sessionId": .string(FakeAcp.number),
        "toolCall": ["toolCallId": .string(call), "title": "Delete", "rawInput": input],
        "options": [
          ["optionId": "always", "kind": "allow_always"], ["optionId": "once", "kind": "allow_once"],
          ["optionId": "reject", "kind": "reject_once"],
        ],
      ],
    ]
  }

  /// OpenCode ends its turn at a no: it is given another, with the reason.
  @Test func aNoDoesntEndTheJob() async throws {
    let fake = FakeAcp(.openCode)
    let job = try await Self.open(fake, .openCode)
    fake.emit(Self.asks(1, ["command": "rm -rf old", "description": "recursive delete"]))
    var ended: AgentWorkEnd?
    for await event in job.events {
      switch event {
      case .wants(let id, let what):
        #expect(what == "rm -rf old")
        job.refuse(id, because: "Go on without it.")
        // Once only.
        job.allow(id)
        #expect(fake.answer(to: 1) == ["outcome": ["outcome": "selected", "optionId": "reject"]])
        fake.ends("Make it.", "cancelled")
        while !fake.prompts.contains("Go on without it.") { await Task.yield() }
        fake.says("Done without.")
        fake.ends("Go on without it.")
      case .ended(let end): ended = end
      default: break
      }
    }
    #expect(ended == .finished("Done without."))
  }

  @Test func hermesIsToldWhyInTheSameTurn() async throws {
    let fake = FakeAcp(.hermes)
    let job = try await Self.open(fake, .hermes)
    fake.emit(Self.asks(1, ["command": "rm -rf old"]))
    fake.emit(Self.asks(2, [:], call: "t2"))
    fake.emit(Self.asks(3, ["command": "rm -rf new"], call: "t3"))
    var events = job.events.makeAsyncIterator()
    while case .some(let event) = await events.next() {
      guard case .wants(let id, "rm -rf old") = event else { continue }
      job.refuse(id, because: "Go on.")
      break
    }
    while fake.answer(to: 2) == nil || fake.prompts.count < 4 { await Task.yield() }
    #expect(fake.prompts.contains("/steer Go on."))
    // One that says nothing of what it does is refused, never shown.
    #expect(fake.answer(to: 2) == ["outcome": ["outcome": "selected", "optionId": "reject"]])
    // One it no longer waits for goes from the card.
    fake.update("tool_call_update", ["toolCallId": "t3", "status": "failed"])
    var seen: [AgentWorkEvent] = []
    while let event = await events.next() {
      seen.append(event)
      if case .withdrew = event { break }
    }
    #expect(seen == [.wants(id: "3", "rm -rf new"), .withdrew(id: "3")])
    job.stop()
  }

  /// Words sent while it works are read then, or have a turn of their own: none are lost at the end.
  @Test func newWordsAreNeverLost() async throws {
    let fake = FakeAcp(.openCode)
    let job = try await Self.open(fake, .openCode)
    job.say("Use blue.")
    #expect(fake.sent("_session/steering").first?["prompt"]?.array?.last?["text"] == "Use blue.")
    fake.says("Red it is.")
    fake.ends()
    fake.answers("Use blue.", ["outcome": "promptRequired"])
    while !fake.prompts.contains("Use blue.") { await Task.yield() }
    fake.says("Blue it is.")
    fake.ends("Use blue.")
    #expect(await Self.rest(job).last == .ended(.finished("Blue it is.")))

    let other = FakeAcp(.hermes)
    let steered = try await Self.open(other, .hermes)
    let words = try #require(other.prompts.last)
    // Before it is at work they would be a second turn, which a Stop would end in place of the first.
    steered.say("Use blue.")
    #expect(other.prompts.last == words)
    other.update("tool_call", ["toolCallId": "t1", "kind": "execute"])
    while !other.prompts.contains("/steer Use blue.") { await Task.yield() }
    other.says("⏩ Steer queued for the active turn: Use blue.\n")
    other.answers("/steer Use blue.", ["stopReason": "end_turn"])
    // It has them with the step's result.
    other.update("tool_call_update", ["toolCallId": "t1", "status": "completed"])
    other.says("Blue it is.")
    other.ends(words)
    #expect(await Self.rest(steered).last == .ended(.finished("Blue it is.")))
  }

  private static func update(_ kind: String, _ more: [String: JSONValue] = [:]) -> AppServer.Incoming {
    .notice(
      method: "session/update",
      params: ["sessionId": "s", "update": .object(more.merging(["sessionUpdate": .string(kind)]) { $1 })])
  }
  private static let done = AppServer.Incoming.answer(id: "1", .success(["stopReason": "end_turn"]))
  private static func reader(
    _ program: AcpProgram, isResumed: Bool = false, isRunning: @escaping (Int) -> Bool = { _ in true }
  ) -> AcpJobReader {
    var reader = AcpJobReader(program, session: "s", isResumed: isResumed, isRunning: isRunning)
    reader.turn = "1"
    return reader
  }

  /// OpenCode says it has them, but its turn was ending; or it couldn't take them.
  @Test func wordsThatCameTooLateHaveATurn() {
    let taken = AppServer.Incoming.answer(id: "2", .success(["outcome": "injected"]))
    var reader = Self.reader(.openCode)
    reader.said("Use blue.", by: "2")
    _ = reader.read(taken)
    #expect(reader.read(Self.done).prompt?.contains("Use blue.") == true)
    // They were read: another message came after them.
    reader = Self.reader(.openCode)
    reader.said("Use blue.", by: "2")
    _ = reader.read(taken)
    _ = reader.read(Self.update("agent_message_chunk", ["messageId": "m2", "content": ["text": "Blue it is."]]))
    #expect(reader.read(Self.done).end == .finished("Blue it is."))
    // Its turn was over first.
    reader = Self.reader(.openCode)
    reader.said("Use blue.", by: "2")
    #expect(reader.read(Self.done).end == nil)
    #expect(reader.read(taken).prompt == "Use blue.")
    let refused = AppServer.Incoming.answer(id: "2", .failure(.init(message: "x")))
    reader = Self.reader(.openCode)
    reader.said("Use blue.", by: "2")
    #expect(reader.read(refused).prompt == nil)
    #expect(reader.read(Self.done).prompt == "Use blue.")
  }

  /// OpenCode ends its turn to wait for a command it left running. The job isn't done, and it is asked once.
  @Test func aCommandLeftRunningIsntTheEnd() {
    let left = Self.update(
      "tool_call_update",
      ["toolCallId": "t1", "status": "completed", "rawOutput": ["metadata": ["status": "running", "pid": 84_615]]])
    var reader = Self.reader(.openCode)
    _ = reader.read(left)
    let news = reader.read(Self.done)
    #expect(news.end == nil && news.prompt?.contains("kill -0 84615") == true)
    reader.turn = "1"
    #expect(reader.read(Self.done).end == .finished(""))
    // One that is over by then needs nothing.
    reader = Self.reader(.openCode, isRunning: { _ in false })
    _ = reader.read(left)
    #expect(reader.read(Self.done).end == .finished(""))
  }

  @Test func aHelpersWordsArentTheJobs() {
    let helper: JSONValue = ["opencode/child-session": ["id": "ses_c"]]
    var reader = Self.reader(.openCode)
    _ = reader.read(Self.update("agent_message_chunk", ["content": ["text": "Done."]]))
    let said = Self.update("agent_message_chunk", ["content": ["text": "Mine."], "_meta": helper])
    let does = Self.update("tool_call", ["toolCallId": "t1", "kind": "execute", "_meta": helper])
    #expect(reader.read(said).events.isEmpty && reader.read(does).events.isEmpty)
    #expect(reader.read(Self.done).end == .finished("Done."))
    #expect(AcpProgram.settings["permissions"]?.array?.first?["action"] == "subagent")
  }

  /// OpenCode ends its turn at an answer that isn't one of its own, when it has no room for others.
  @Test func anAnswerWithNoRoomIsSaidInstead() async throws {
    let fake = FakeAcp(.openCode)
    let job = try await Self.open(fake, .openCode)
    fake.emit([
      "id": 7, "method": "elicitation/create",
      "params": [
        "requestedSchema": ["properties": ["q0": ["type": "string", "description": "Which?", "enum": ["A", "B"]]]]
      ],
    ])
    for await event in job.events {
      guard case .asks(let id, _) = event else { continue }
      job.answer(id, ["Which?": "C"])
      break
    }
    #expect(fake.answer(to: 7) == ["action": "cancel"])
    fake.ends("Make it.", "cancelled")
    while fake.prompts.last?.hasSuffix("The owner says: C") != true { await Task.yield() }
    job.stop()
  }

  /// Hermes's own program may go in the middle of a turn.
  @Test func hermesLosingItsProgram() {
    let failure = { (words: String) -> AppServer.Incoming in
      .answer(id: "1", .failure(.init(message: "x", code: -32_603, detail: ["details": .string(words)])))
    }
    var reader = Self.reader(.hermes)
    #expect(
      reader.read(failure("Gateway disconnected; turn outcome is unknown.")).end
        == .failed(AcpProgram.hermes.words.lost))
    // A conversation it was lost in before takes nothing more: the job begins another.
    reader = Self.reader(.hermes, isResumed: true)
    #expect(reader.read(failure("unknown_execution: do not resend")).end == .gone)
    reader = Self.reader(.hermes)
    #expect(reader.read(failure("unknown_execution: do not resend")).end != .gone)
  }

  @Test func aHelpersConversationIsntListed() async throws {
    let fake = FakeAcp(.openCode)
    fake.saved = [
      ["sessionId": "ses_a", "title": "Tide", "cwd": "/w/Tide", "updatedAt": "2026-12-26T12:00:00.000Z"],
      [
        "sessionId": "ses_b", "cwd": "/w/Tide", "updatedAt": "2026-12-26T12:00:00.000Z",
        "_meta": ["opencode/child-session": ["id": "ses_b"]],
      ],
    ]
    let all = try await SavedConversation.list(AppServer(fake, saysVersion: true), since: .distantPast)
    #expect(all.map(\.id) == ["ses_a"])
  }

  /// The brief knows whose work is in the folder, and how each program is to wait.
  @Test func theBriefFitsTheFolder() {
    let briefs = [ProjectOrigin.new, .earlier, .owners].map(AcpProgram.openCode.brief)
    #expect(Set(briefs).count == 3 && briefs.allSatisfy { $0.contains("foreground") })
    #expect(AcpProgram.openCode.prompt("  /help").array?.first?["text"] == "The owner says:   /help")
  }

  /// What Hermes is told last reaches it, and it goes by itself.
  @Test func aWindowIsClosedNotKilled() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "sosia-window-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    let child = try ChildProcess(
      executable: "/bin/sh", arguments: ["-c", "cat > \"$0\"; echo closed >> \"$0\"", file.path],
      environment: ["PATH": "/usr/bin:/bin"], directory: "/")
    #expect(child.writeLine("stop"))
    AcpProgram.hermes.ending(child)()
    while !child.hasExited { try await Task.sleep(for: .milliseconds(10)) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "stop\nclosed\n")
  }

  @Test func howItEnds() async throws {
    func end(_ program: AcpProgram, _ code: Int, after update: JSONValue? = nil) -> AgentWorkEnd? {
      var reader = AcpJobReader(program, session: "s")
      reader.turn = "1"
      if let update {
        let params: JSONValue = ["sessionId": "s", "update": update]
        if let end = reader.read(.notice(method: "session/update", params: params)).end { return end }
      }
      return reader.read(.answer(id: "1", .failure(.init(message: "Something private.", code: code)))).end
    }
    let words = AcpProgram.openCode.words
    #expect(end(.openCode, -32_000) == .failed(words.signedOut))
    #expect(end(.openCode, -32_603) == .failed(words.failed))
    #expect(end(.hermes, -32_603) == .failed(AcpProgram.hermes.words.failed))
    let retry = { (type: String, at: String) -> JSONValue in
      [
        "sessionUpdate": "session_info_update",
        "_meta": ["opencode/retry": ["attempt": 1, "nextRetryAt": .string(at), "error": ["type": .string(type)]]],
      ]
    }
    // A limit it tries again soon is told only when it gives up; one far off, at once.
    #expect(end(.openCode, 1, after: retry("provider.rate-limit", "2026-12-26T12:00:00.000Z")) == .failed(words.limit))
    var reader = AcpJobReader(.openCode, session: "s")
    let far = JSONValue.object(["sessionId": "s", "update": retry("provider.rate-limit", "2999-01-01T00:00:00.000Z")])
    #expect(reader.read(.notice(method: "session/update", params: far)).end == .failed(words.limit))
    #expect(end(.openCode, 1, after: retry("provider.server", "2999-01-01T00:00:00.000Z")) == .failed(words.failed))
  }

  @Test func oneThatCantIsntStarted() async throws {
    for (program, missing, need) in [
      (AcpProgram.openCode, "_meta", JobTrouble.Need.update), (.openCode, "agentCapabilities", .update),
      (.openCode, "agentInfo", .update), (.hermes, "authMethods", .signIn), (.hermes, "agentInfo", .update),
    ] {
      await #expect {
        try await program.hello(AppServer(FakeAcp(program, without: missing), saysVersion: true))
      } throws: {
        ($0 as? JobTrouble)?.need == need
      }
    }
    let gone: [(AcpProgram, JSONValue)] = [
      (.openCode, ["code": -32602, "message": "x", "data": ["sessionId": "ses_x"]]),
      (.hermes, ["code": -32603, "message": "x", "data": ["details": "not_found"]]),
    ]
    for (program, failure) in gone {
      let fake = FakeAcp(program, gone: failure)
      await #expect(throws: ConversationGone()) { try await Self.open(fake, program, resuming: true) }
      #expect(!fake.writeLine("{}"))
    }
  }

  /// Hermes's work is another program's: that is told to stop. OpenCode goes with all it started.
  @Test func stopTellsTheOneThatWouldGoOn() async throws {
    let fake = FakeAcp(.hermes)
    let job = try await Self.open(fake, .hermes)
    job.stop()
    #expect(fake.sent("session/cancel") == [["sessionId": .string(FakeAcp.number)]])
    #expect(await Self.rest(job).last == .ended(.failed(AcpProgram.hermes.words.ended)))
    let other = FakeAcp(.openCode)
    try await Self.open(other, .openCode).stop()
    #expect(other.sent("session/cancel").isEmpty && !other.writeLine("{}"))
  }

  /// No key of the owner's shell reaches it: it would be billed.
  @Test func onlyWhatIsNamedIsInherited() {
    let parent = [
      "HOME": "/h", "HERMES_HOME": "/x", "OPENROUTER_API_KEY": "k", "OPENAI_API_KEY": "k", "ANTHROPIC_API_KEY": "k",
      "OPENCODE_CONFIG_CONTENT": "{}", "HERMES_YOLO_MODE": "1",
    ]
    let hermes = AcpProgram.hermes.environment(parent: parent, cli: "/b/hermes")
    #expect(Set(hermes.keys) == ["HOME", "HERMES_HOME", "HERMES_SINGLE_QUERY_SESSION", "PATH"])
    let openCode = AcpProgram.openCode.environment(parent: parent, cli: "/b/opencode", path: "/p")
    #expect(Set(openCode.keys) == ["HOME", "OPENCODE_CONFIG_CONTENT", "OPENCODE_DISABLE_AUTOUPDATE", "PATH"])
    #expect(openCode["OPENCODE_CONFIG_CONTENT"]?.contains("mcp.use") == true && openCode["PATH"] == "/p")
  }
}
