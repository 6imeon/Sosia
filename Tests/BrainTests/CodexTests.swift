import Foundation
import Synchronization
import Testing

@testable import Brain

private func ends(_ events: [BrainEvent]) -> TurnEnd? {
  if case .done(let end) = events.last { end } else { nil }
}

/// ChatGPT on the owner's plan (plan 48).
@Suite(.timeLimit(.minutes(1))) struct CodexBrainTests {
  @Test func aTurnGoesInAndItsWordsComeOut() async throws {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.words("Hello ", turn: turn)
      fake.words("there.", turn: turn)
      // Another conversation's words are nobody's here.
      fake.emit(["method": "item/agentMessage/delta", "params": ["threadId": "other", "delta": "No"]])
      fake.replyEnded(turn: turn)
      fake.ends(turn)
    }
    let brain = launches.brain()
    let picture = ImageAttachment(data: Data([1, 2]), mimeType: "image/jpeg")
    let events = await collect(brain.send(TurnInput(text: "Hi", note: "Voice.", images: [picture])))
    #expect(words(events) == "Hello there.")
    #expect(ends(events) == .completed)
    let fake = try #require(launches.fakes.first)
    let turn = try #require(fake.sent("turn/start").first)
    #expect(turn["effort"] == "low")
    #expect(turn["input"]?.array?.first == ["type": "image", "url": "data:image/jpeg;base64,AQI="])
    #expect(turn["input"]?.array?.last == ["type": "text", "text": "[Voice.]\n\nHi"])
  }

  @Test func theConversationIsIsolatedAndHasOnlySosiasTools() async throws {
    let launches = CodexLaunches()
    try await launches.brain().prepare()
    let start = try #require(launches.fakes.first?.sent("thread/start").first)
    #expect(start["isolatedDynamicTools"] == true)
    #expect(start["ephemeral"] == true)
    #expect(start["environments"] == [])
    // Codex refuses an isolated thread that has any of these.
    #expect(start["cwd"] == nil && start["sandbox"] == nil && start["approvalPolicy"] == nil)
    #expect(start["dynamicTools"]?.array?.compactMap { $0["name"]?.string } == TestHost().tools.map(\.name))
    #expect(start["baseInstructions"] == "Be Sosia.")
  }

  /// Each of these must end in words, never in a conversation without the fence.
  @Test(arguments: [
    (FakeCodex.Opening(isolated: nil), CodexWords.tooOld), (FakeCodex.Opening(isolated: false), CodexWords.tooOld),
    (FakeCodex.Opening(threadError: "Invalid request: unknown field"), CodexWords.tooOld),
    (FakeCodex.Opening(threadError: "failed to load configuration: x"), CodexWords.refusedToStart),
    (FakeCodex.Opening(account: nil), CodexWords.signedOut),
    (FakeCodex.Opening(account: ["type": "apiKey"]), CodexWords.signedOut),
  ]) func itDoesntStartWithoutTheFenceOrThePlan(opening: FakeCodex.Opening, words: String) async {
    let launches = CodexLaunches(opening)
    let events = await collect(launches.brain().send(TurnInput(text: "Hi")))
    #expect(ends(events) == .failed(words))
    #expect(launches.fakes.allSatisfy { $0.killed })
    #expect(launches.fakes.allSatisfy { $0.sent("turn/start").isEmpty })
  }

  @Test func aReplySaysWhatItUsed() async throws {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.toolCall("9", "get_time", turn: turn) }
      if message["method"] == nil {
        fake.notice(
          "thread/tokenUsage/updated",
          [
            "turnId": "turn-1",
            "tokenUsage": ["last": ["inputTokens": 20, "cachedInputTokens": 12, "outputTokens": 3]],
          ])
        fake.ends("turn-1")
      }
    }
    let round = try #require(rounds(await collect(launches.brain().send(TurnInput(text: "Time?")))).first)
    #expect((round.input, round.cached, round.output, round.calls) == (20, 12, 3, 1))
  }

  @Test func aToolsPictureGoesBackToTheModel() async throws {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.toolCall("9", "screenshot", turn: turn) }
      if message["method"] == nil {
        fake.replyEnded(turn: "turn-1")
        fake.ends("turn-1")
      }
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Look")))
    #expect(events.contains(.toolFinished(id: "call-9", ok: true)))
    let answer = try #require(launches.fakes.first?.answer(to: "9")?["result"])
    #expect(answer["success"] == true)
    #expect(answer["contentItems"] == [["type": "inputImage", "imageUrl": "data:image/png;base64,iVBORw=="]])
  }

  @Test func theRestOfABatchIsSkippedAfterAStepThatDidntGoThrough() async throws {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) {
        fake.toolCall("1", "decline", turn: turn)
        fake.toolCall("2", "get_time", turn: turn)
      }
      if message["method"] == nil, message["id"] == "2" {
        // The model has seen what happened: its next reply's calls run.
        fake.replyEnded(turn: "turn-1")
        fake.toolCall("3", "get_time", turn: "turn-1")
      }
      if message["method"] == nil, message["id"] == "3" { fake.ends("turn-1") }
    }
    let host = TestHost()
    let events = await collect(launches.brain(host: host).send(TurnInput(text: "Go")))
    #expect(host.callNames == ["decline", "get_time"])
    #expect(events.contains(.toolFinished(id: "call-2", ok: false)))
    #expect(events.contains(.toolFinished(id: "call-3", ok: true)))
  }

  @Test func stopCancelsTheToolAndTheTurnAtOnce() async throws {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.toolCall("1", "slow", turn: turn) }
      if message["method"]?.string == "turn/interrupt" {
        fake.reply(message, [:])
        fake.ends("turn-1", status: "interrupted")
      }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Go")) {
      events.append(event)
      if case .toolStarted = event { Task { await brain.interrupt() } }
    }
    #expect(ends(events) == .interrupted)
    let fake = try #require(launches.fakes.first)
    #expect(fake.sent("turn/interrupt").first?["turnId"] == "turn-1")
    #expect(fake.answer(to: "1")?["result"]?["success"] == false)
    #expect(!fake.killed)
    while !host.sawCancel { await Task.yield() }
  }

  @Test func aStopThatIsntAnsweredEndsTheProgram() async throws {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.words("Um", turn: turn) }
    }
    let brain = launches.brain()
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Go")) {
      events.append(event)
      if case .words = event { Task { await brain.interrupt() } }
    }
    #expect(ends(events) == .interrupted)
    #expect(launches.fakes.first?.killed == true)
  }

  /// If an update opens a hole in the fence, the turn ends before its result can matter.
  @Test(arguments: ["commandExecution", "fileChange", "mcpToolCall", "webSearch", "somethingNew"])
  func aToolOfItsOwnEndsTheTurn(kind: String) async {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.notice("item/started", ["turnId": .string(turn), "item": ["type": .string(kind)]])
      fake.words("Done it.", turn: turn)
      fake.ends(turn)
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.ownTool))
    #expect(words(events).isEmpty)
    #expect(launches.fakes.first?.killed == true)
  }

  @Test func itsRequestsForApprovalAreRefused() async throws {
    let launches = CodexLaunches { message, fake in
      guard fake.begins(message) != nil else { return }
      fake.emit(["id": "5", "method": "item/commandExecution/requestApproval", "params": ["threadId": "t1"]])
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.ownTool))
    let answer = try #require(launches.fakes.first?.answer(to: "5"))
    #expect(answer["result"] == nil && answer["error"] != nil)
  }

  @Test func aResearchSessionSearchesTheWebAndNothingElse() async throws {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.notice("item/started", ["turnId": .string(turn), "item": ["type": "webSearch"]])
      fake.words("Found.", turn: turn)
      fake.ends(turn)
    }
    let events = await collect(launches.brain(fence: .webSearch).send(TurnInput(text: "Find out")))
    #expect(ends(events) == .completed)
    let start = try #require(launches.fakes.first?.sent("thread/start").first)
    #expect(start["sandbox"] == "read-only" && start["approvalPolicy"] == "never")
    #expect(start["config"] == ["web_search": "live"])
    // One of the owner's own servers still on: no session.
    let open = CodexLaunches(FakeCodex.Opening(mcpTools: ["run": [:]]))
    let refused = await collect(open.brain(fence: .webSearch).send(TurnInput(text: "Find out")))
    #expect(ends(refused) == .failed(CodexWords.notStarting))
    // An answer that can't be read isn't a yes.
    let unread = CodexLaunches(FakeCodex.Opening(mcpTools: nil))
    let odd = await collect(unread.brain(fence: .webSearch).send(TurnInput(text: "Find out")))
    #expect(ends(odd) == .failed(CodexWords.notStarting))
  }

  @Test func moreWordsJoinTheRunningTurnOrAreGivenBack() async throws {
    let accepts = Mutex(true)
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.words("One", turn: turn) }
      if message["method"]?.string == "turn/steer" {
        if accepts.withLock({ $0 }) {
          fake.reply(message, ["turnId": "turn-1"])
        } else {
          fake.emit(["id": message["id"] ?? .null, "error": ["code": 1, "message": "no active turn"]])
          fake.ends("turn-1")
        }
      }
    }
    let brain = launches.brain()
    #expect(await !brain.steer(TurnInput(text: "Too soon")))
    for await event in brain.send(TurnInput(text: "Go")) where event == .words("One") {
      #expect(await brain.steer(TurnInput(text: "In French")))
      accepts.withLock { $0 = false }
      #expect(await !brain.steer(TurnInput(text: "Too late")))
    }
    #expect(launches.fakes.first?.sent("turn/steer").first?["expectedTurnId"] == "turn-1")
  }

  @Test func aNewProgramGetsTheConversationSoFar() async throws {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      if message.line.contains("Break now") { fake.exit() } else { fake.ends(turn) }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    #expect(ends(await collect(brain.send(TurnInput(text: "Break now")))) == .failed(CodexWords.crashed))
    // Before the next turn is sent, as its note is made first (plan 123).
    #expect(host.lost == 1)
    let events = await collect(brain.send(TurnInput(text: "Again", recap: "You: Crash")))
    #expect(ends(events) == .completed)
    #expect(launches.fakes.count == 2)
    let text = launches.fakes.last?.sent("turn/start").first?["input"]?.array?.last?["text"]?.string
    #expect(text?.contains("You: Crash") == true)
    // Once, and not when it is shut down: there is no next turn.
    await brain.shutdown()
    #expect(host.lost == 1)
  }

  /// What was told once may be gone from a conversation made shorter (plan 123).
  @Test func aConversationMadeShorterIsToldToTheTools() async {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      for method in ["item/started", "item/completed"] {
        fake.notice(method, ["turnId": .string(turn), "item": ["type": "contextCompaction", "id": "c"]])
      }
      fake.ends(turn)
    }
    let host = TestHost()
    #expect(ends(await collect(launches.brain(host: host).send(TurnInput(text: "Go")))) == .completed)
    #expect(host.lost == 1)
  }

  @Test func aFailureIsSaidInPlainWordsAndNeverQuoted() async {
    for (code, end) in [
      ("usageLimitExceeded" as JSONValue, TurnEnd.failed("Your ChatGPT plan's usage limit is used up.")),
      ("unauthorized", .failed(CodexWords.signedOut)), ("cyberPolicy", .refused),
      (["httpConnectionFailed": [:]], .failed("ChatGPT couldn't answer that. Please try again.")),
    ] {
      let launches = CodexLaunches { message, fake in
        if let turn = fake.begins(message) { fake.ends(turn, status: "failed", code: code) }
      }
      #expect(ends(await collect(launches.brain().send(TurnInput(text: "Go")))) == end)
    }
  }

  @Test func aTurnThatNeverEndsIsStopped() async {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { for _ in 0..<5 { fake.replyEnded(turn: turn) } }
      if message["method"]?.string == "turn/interrupt" { fake.ends("turn-1", status: "interrupted") }
    }
    let events = await collect(launches.brain(maxReplies: 3).send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.tooLong))
  }

  @Test func anOddModelNameNeverReachesTheProgram() async {
    let launches = CodexLaunches()
    let events = await collect(launches.brain(model: "gpt 6; rm").send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.noSuchModel))
    #expect(launches.fakes.isEmpty)
  }

  /// The program has one conversation, so a command in another is a hole too.
  @Test(arguments: [["threadId": "other"], ["threadId": "t1", "turnId": "earlier"]] as [[String: JSONValue]])
  func aToolOfItsOwnAnywhereEndsTheTurn(place: [String: JSONValue]) async {
    let launches = CodexLaunches { message, fake in
      guard fake.begins(message) != nil else { return }
      var params = place
      params["item"] = ["type": "commandExecution"]
      fake.emit(["method": "item/started", "params": .object(params)])
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.ownTool))
    #expect(launches.fakes.first?.killed == true)
  }

  @Test func twoMessagesDontRunTogether() async {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.words("Done.", turn: turn, message: "m1")
      fake.words("It's ", turn: turn, message: "m2")
      fake.words("open.", turn: turn, message: "m2")
      fake.ends(turn)
    }
    #expect(words(await collect(launches.brain().send(TurnInput(text: "Go")))) == "Done. It's open.")
  }

  /// If a version said the reply was over before its calls were answered, a failure mustn't reach the next reply.
  @Test func aFailureStaysInItsOwnReplyWhicheverComesFirst() async {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) {
        fake.toolCall("1", "decline", turn: turn)
        fake.toolCall("2", "get_time", turn: turn)
        fake.replyEnded(turn: turn)
      }
      if message["method"] == nil, message["id"] == "2" { fake.toolCall("3", "get_time", turn: "turn-1") }
      if message["method"] == nil, message["id"] == "3" { fake.ends("turn-1") }
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Go")))
    #expect(events.contains(.toolFinished(id: "call-2", ok: false)))
    #expect(events.contains(.toolFinished(id: "call-3", ok: true)))
  }

  @Test func aTurnItRefusesFailsAndTheConversationGoesOn() async {
    let launches = CodexLaunches { message, fake in
      if message.line.contains("Refuse this") {
        fake.emit(["id": message["id"] ?? .null, "error": ["code": -32_600, "message": "Something private."]])
      } else if let turn = fake.begins(message) {
        fake.ends(turn)
      }
    }
    let brain = launches.brain()
    let refused = await collect(brain.send(TurnInput(text: "Refuse this")))
    #expect(ends(refused) == .failed(CodexWords.failure(nil, usage: nil)))
    #expect(ends(await collect(brain.send(TurnInput(text: "And this")))) == .completed)
    #expect(launches.fakes.count == 1)
  }

  @Test func aConversationThatGotTooLongStartsAfresh() async {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      if message.line.contains("One more") {
        fake.ends(turn, status: "failed", code: "contextWindowExceeded")
      } else {
        fake.ends(turn)
      }
    }
    let brain = launches.brain()
    #expect(ends(await collect(brain.send(TurnInput(text: "One more")))) == .failed(CodexWords.tooMuch))
    #expect(ends(await collect(brain.send(TurnInput(text: "Again", recap: "You: Hello")))) == .completed)
    #expect(launches.fakes.count == 2)
    #expect(launches.fakes.last?.sent("turn/start").first?.line.contains("You: Hello") == true)
  }

  @Test func usageIsToldAsItChanges() async {
    let told = Mutex<[PlanUsage]>([])
    let launches = CodexLaunches { message, fake in
      if message["method"]?.string == "account/rateLimits/read" { return fake.reply(message, [:]) }
      guard let turn = fake.begins(message) else { return }
      fake.emit([
        "method": "account/rateLimits/updated",
        "params": [
          "rateLimits": [
            "primary": ["usedPercent": 100, "windowDurationMins": 300],
            "rateLimitReachedType": "primary",
          ]
        ],
      ])
      // No code for why: the used-up plan says it.
      fake.ends(turn, status: "failed")
    }
    let brain = launches.brain(onUsage: { usage in told.withLock { $0.append(usage) } })
    let events = await collect(brain.send(TurnInput(text: "Go")))
    #expect(told.withLock { $0.map(\.status) } == [.rejected])
    #expect(ends(events) == .failed("Your ChatGPT plan's 5-hour limit is used up."))
  }

  @Test func aRetryIsReported() async {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.notice("error", ["turnId": .string(turn), "willRetry": true, "error": ["message": "x"]])
      fake.ends(turn)
    }
    #expect(await collect(launches.brain().send(TurnInput(text: "Go"))).contains(.retrying(attempt: 1)))
  }

  // MARK: As Claude's

  @Test func aNewTurnInterruptsTheRunningOne() async {
    let launches = CodexLaunches { message, fake in
      if message["method"]?.string == "turn/interrupt" { fake.ends("turn-1", status: "interrupted") }
      guard let turn = fake.begins(message) else { return }
      if turn == "turn-1" { fake.words("First", turn: turn) } else { fake.ends(turn) }
    }
    let brain = launches.brain()
    var first = brain.send(TurnInput(text: "First")).makeAsyncIterator()
    #expect(await first.next() == .words("First"))
    let second = await collect(brain.send(TurnInput(text: "Second")))
    #expect(await first.next() == .done(.interrupted))
    #expect(ends(second) == .completed)
  }

  @Test func onlyTheNewestSendRuns() async throws {
    let launches = CodexLaunches { message, fake in if let turn = fake.begins(message) { fake.ends(turn) } }
    let brain = launches.brain()
    let first = brain.send(TurnInput(text: "First"))
    let second = brain.send(TurnInput(text: "Second"))
    #expect(ends(await collect(second)) == .completed)
    #expect(ends(await collect(first)) == .interrupted)
    let turns = try #require(launches.fakes.first).sent("turn/start")
    #expect(turns.count == 1 && turns[0].line.contains("Second"))
  }

  @Test func aSendNobodyListensToNeverStarts() async throws {
    let launches = CodexLaunches { message, fake in if let turn = fake.begins(message) { fake.ends(turn) } }
    let brain = launches.brain()
    let abandoned = Task { for await _ in brain.send(TurnInput(text: "Nobody")) {} }
    abandoned.cancel()
    await abandoned.value
    #expect(ends(await collect(brain.send(TurnInput(text: "Somebody")))) == .completed)
    let turns = launches.fakes.flatMap { $0.sent("turn/start") }
    #expect(!turns.contains { $0.line.contains("Nobody") })
  }

  /// `thread/start` is held until Sosia has been told to stop, or shut down.
  @Test(arguments: [false, true]) func aStopWhileItStartsMeansNoTurn(shutDown: Bool) async {
    let held = AsyncStream<Void>.makeStream()
    let launches = CodexLaunches(FakeCodex.Opening(silent: "thread/start")) { message, fake in
      guard message["method"]?.string == "thread/start" else { return }
      Task {
        for await _ in held.stream { break }
        fake.reply(message, ["thread": ["id": "t1"], "isolatedDynamicTools": true])
      }
    }
    let brain = launches.brain()
    let events = Task { await collect(brain.send(TurnInput(text: "Go"))) }
    while launches.fakes.first?.sent("thread/start").isEmpty != false { await Task.yield() }
    if shutDown {
      // The program is stopped at once, though it hasn't answered.
      await brain.shutdown()
      #expect(launches.fakes.first?.killed == true)
    } else {
      await brain.interrupt()
      held.continuation.yield()
    }
    #expect(ends(await events.value) == .interrupted)
    #expect(launches.fakes.first?.sent("turn/start").isEmpty == true)
  }

  @Test func shutdownEndsTheTurnAndStaysShut() async {
    let launches = CodexLaunches { message, fake in
      if let turn = fake.begins(message) { fake.words("Um", turn: turn) }
    }
    let brain = launches.brain()
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Go")) {
      events.append(event)
      if case .words = event { await brain.shutdown() }
    }
    #expect(ends(events) == .interrupted)
    #expect(launches.fakes.first?.killed == true)
    #expect(ends(await collect(brain.send(TurnInput(text: "Again")))) == .interrupted)
    #expect(launches.fakes.count == 1)
  }

  @Test func aToolCallOutsideATurnIsRefused() async throws {
    let launches = CodexLaunches { message, fake in
      guard let turn = fake.begins(message) else { return }
      fake.ends(turn)
      fake.toolCall("late", "get_time", turn: turn)
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    _ = await collect(brain.send(TurnInput(text: "Go")))
    let fake = try #require(launches.fakes.first)
    while fake.answer(to: "late") == nil { await Task.yield() }
    #expect(fake.answer(to: "late")?["result"]?["success"] == false)
    #expect(host.callNames.isEmpty)
  }

  @Test func aStartThatIsNeverAnsweredFails() async {
    let launches = CodexLaunches(FakeCodex.Opening(silent: "thread/start"))
    let events = await collect(launches.brain(patience: .milliseconds(100)).send(TurnInput(text: "Go")))
    #expect(ends(events) == .failed(CodexWords.notStarting))
    #expect(launches.fakes.allSatisfy { $0.killed })
  }
}

@Suite struct CodexPartsTests {
  @Test func theProgramGetsOnlySafeVariables() {
    let parent = [
      "HOME": "/h", "OPENAI_API_KEY": "k", "OPENAI_BASE_URL": "u", "HTTPS_PROXY": "p", "CODEX_API_KEY": "k",
      "PATH": "/odd",
    ]
    let environment = CodexCli.environment(parent: parent, cli: "/a/bin/codex")
    #expect(environment == ["HOME": "/h", "PATH": "/a/bin:/usr/bin:/bin:/usr/sbin:/sbin"])
  }

  @Test func itsOwnToolsAreOffAndSoAreTheOwnersServers() throws {
    let features: Set = ["shell_tool", "code_mode_host", "unified_exec", "fast_mode"]
    let talk = try #require(CodexCli.arguments(.isolated, features: features))
    #expect(talk.contains("shell_tool") && talk.contains("code_mode_host"))
    // A name it doesn't have would stop it from starting.
    #expect(!talk.contains("apps") && !talk.contains("fast_mode"))
    let research = try #require(CodexCli.arguments(.webSearch, features: features, mcpServers: ["node_repl"]))
    #expect(!research.contains("code_mode_host"))
    #expect(research.contains("mcp_servers.node_repl.enabled=false"))
    #expect(CodexCli.arguments(.webSearch, features: features, mcpServers: ["a.b=1"]) == nil)
    #expect(CodexCli.features("apps    stable   true\ngoals   removed  false\n") == ["apps", "goals"])
  }

  /// Two of the owner's servers, with an address and a key beside them: only the names come back, and both go off.
  @Test func theOwnersServersAreReadByNameAndSwitchedOff() async throws {
    let settings: JSONValue = [
      "config": [
        "mcp_servers": [
          "notes": ["url": "https://example.com", "bearer_token": "sesame"], "files": ["command": "/bin/x"],
        ]
      ]
    ]
    let fake = FakeCodex(FakeCodex.Opening(settings: settings))
    let names = try await CodexSession.mcpServers(AppServer(fake))
    #expect(names == ["files", "notes"])
    let research = try #require(CodexCli.arguments(.webSearch, features: ["shell_tool"], mcpServers: names))
    #expect(research.contains("mcp_servers.files.enabled=false"))
    #expect(research.contains("mcp_servers.notes.enabled=false"))
    #expect(research.contains("notify=[]"))
    #expect(!research.joined().contains("sesame"))
    // Settings that can't be read are no reason to think there are none.
    let odd = FakeCodex(FakeCodex.Opening(settings: [:]))
    await #expect(throws: AppServer.Failure.self) { try await CodexSession.mcpServers(AppServer(odd)) }
  }

  @Test func onlyAWholeListOfFeaturesCounts() throws {
    #expect(try CodexCli.listed("apps stable true\nshell_tool stable true", status: 0) == ["apps", "shell_tool"])
    #expect(throws: CodexSession.NotReady.tooOld(version: "")) { try CodexCli.listed("", status: 2) }
    #expect(throws: AppServer.Failure.self) { try CodexCli.listed("apps stable true", status: 0) }
    #expect(throws: AppServer.Failure.self) { try CodexCli.listed("shell_tool stable true", status: 137) }
  }

  @Test func theBestOfSeveralCopiesSpeaks() {
    let old = CodexCli.Found(state: .tooOld(version: "1"), words: CodexWords.tooOld)
    let out = CodexCli.Found(state: .signedOut, words: CodexWords.signedOut)
    let unknown = CodexCli.Found()
    #expect(CodexCli.best(of: [unknown, old, out]) == out)
    #expect(CodexCli.best(of: [unknown, old]) == old)
    #expect(CodexCli.best(of: [unknown]) == unknown)
    #expect(CodexCli.best(of: []).state == .notInstalled)
  }

  @Test func everyPageOfModelsIsRead() async throws {
    let fake = FakeCodex { message, fake in
      guard message["method"]?.string == "model/list" else { return }
      let second = message["params"]?["cursor"] == "more"
      fake.reply(
        message,
        second
          ? ["data": [["model": "gpt-b"]], "nextCursor": nil] : ["data": [["model": "gpt-a"]], "nextCursor": "more"])
    }
    #expect(try await CodexSession.models(AppServer(fake)).map(\.value) == ["gpt-a", "gpt-b"])
  }

  @Test func theOwnersOwnCopyComesFirst() {
    let all = CodexCli.candidates(home: "/h") { _ in true }
    #expect(all.first == "/h/.local/bin/codex")
    #expect(all.contains("/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"))
    #expect(CodexCli.candidates(home: "/h") { _ in false }.isEmpty)
  }

  @Test func readsTheModels() {
    let rows: [JSONValue] = [
      [
        "id": "gpt-6-luna", "model": "gpt-6-luna", "displayName": "GPT-6-Luna", "description": "Fast",
        "inputModalities": ["text", "image"],
        "supportedReasoningEfforts": [["reasoningEffort": "low"], ["reasoningEffort": "ultra"]],
      ],
      ["model": "gpt-text", "inputModalities": ["text"]], ["model": "gpt-old", "hidden": true], ["model": "bad id"],
    ]
    #expect(
      CodexSession.models(rows) == [
        ModelInfo(value: "gpt-6-luna", label: "GPT-6 Luna", description: "Fast", efforts: [.low])
      ])
  }

  @Test func readsThePlansLimits() throws {
    let month = try #require(
      CodexSession.usage([
        "primary": ["usedPercent": 91, "windowDurationMins": 43_200, "resetsAt": 1_800_000_000], "secondary": nil,
      ]))
    #expect(month.status == .warning)
    #expect(month.windowWords == "monthly")
    #expect(month.windows == [UsageWindow(minutes: 43_200, used: 0.91, resetsAt: Date(timeIntervalSince1970: 1.8e9))])
    #expect(CodexSession.usage(["primary": nil]) == nil)
    #expect(CodexSession.planName("go") == "go")
    #expect(CodexSession.planName("me@example.com") == nil)
  }

  @Test func signInOpensOnlyOpenAIsPageAndWaitsForTheProgram() async {
    func signIn(_ page: String) async -> (Bool, [URL]) {
      let fake = FakeCodex { message, fake in
        guard message["method"]?.string == "account/login/start" else { return }
        fake.reply(message, ["type": "chatgpt", "loginId": "1", "authUrl": .string(page)])
        fake.emit(["method": "account/login/completed", "params": ["success": true, "loginId": "1"]])
      }
      let opened = Mutex<[URL]>([])
      let done = await CodexConnection.signIn(AppServer(fake)) { page in opened.withLock { $0.append(page) } }
      return (done == true, opened.withLock { $0 })
    }
    let good = await signIn("https://auth.openai.com/oauth?x=1")
    #expect(good.0 && good.1.count == 1)
    for bad in ["https://auth.openai.com.evil.example/", "http://auth.openai.com/", "file:///tmp/x"] {
      let result = await signIn(bad)
      #expect(!result.0 && result.1.isEmpty)
    }
  }
}

/// On the owner's ChatGPT plan: a few small turns on a made-up picture. Runs only by hand:
///   SOSIA_LIVE=1 swift test --filter CodexLive
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE"] == "1"), .timeLimit(.minutes(3)), .serialized)
struct CodexLive {
  @Test func itIsReadyAndListsItsModels() async throws {
    let state = await CodexCli.find().state
    guard case .ready = state else {
      Issue.record("not ready")
      return
    }
  }

  /// The messages Sosia uses, in the protocol the installed version prints about itself.
  @Test func theProtocolStillHasWhatSosiaUses() async throws {
    let cli = try #require(await CodexCli.find().cli)
    let folder = FileManager.default.temporaryDirectory.appending(path: "sosia-codex-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try await ChildProcess.output(
      of: cli, ["app-server", "generate-json-schema", "--experimental", "--out", folder.path],
      environment: CodexCli.environment(parent: ProcessInfo.processInfo.environment, cli: cli),
      directory: NSTemporaryDirectory(), timeout: .seconds(30))
    /// Every property a file gives the type called `name`, or the file's own type.
    func properties(_ file: String, _ name: String? = nil) throws -> Set<String> {
      let schema = JSONValue.parse(try String(contentsOf: folder.appending(path: "\(file).json"), encoding: .utf8))
      let type = name.map { schema?["definitions"]?[$0] } ?? schema
      return Set((type?["properties"]?.object ?? [:]).keys)
    }
    for (file, type, names) in [
      (
        "v2/ThreadStartParams", nil,
        [
          "model", "dynamicTools", "isolatedDynamicTools", "ephemeral", "environments", "baseInstructions",
          "developerInstructions", "cwd", "sandbox", "approvalPolicy", "config",
        ]
      ),
      ("v2/ThreadStartResponse", nil, ["thread", "isolatedDynamicTools"]),
      ("v2/TurnStartParams", nil, ["threadId", "input", "model", "effort"]),
      ("v2/TurnSteerParams", nil, ["threadId", "input", "expectedTurnId"]),
      ("v2/TurnInterruptParams", nil, ["threadId", "turnId"]),
      ("v2/AgentMessageDeltaNotification", nil, ["threadId", "turnId", "itemId", "delta"]),
      ("v2/ItemStartedNotification", nil, ["threadId", "turnId", "item"]),
      ("v2/ErrorNotification", nil, ["threadId", "turnId", "error", "willRetry"]),
      ("v2/TurnCompletedNotification", "Turn", ["id", "status", "error"]),
      ("v2/TurnCompletedNotification", "TurnError", ["codexErrorInfo"]),
      ("v2/GetAccountRateLimitsResponse", "RateLimitSnapshot", ["primary", "secondary", "rateLimitReachedType"]),
      ("v2/GetAccountRateLimitsResponse", "RateLimitWindow", ["usedPercent", "windowDurationMins", "resetsAt"]),
      ("v2/ModelListResponse", nil, ["data", "nextCursor"]),
      (
        "v2/ModelListResponse", "Model",
        ["model", "displayName", "description", "hidden", "inputModalities", "supportedReasoningEfforts"]
      ),
      ("v2/ListMcpServerStatusResponse", nil, ["data", "nextCursor"]),
      ("v2/ListMcpServerStatusResponse", "McpServerStatus", ["tools"]),
      ("v2/GetAccountResponse", nil, ["account"]), ("v2/ConfigReadResponse", nil, ["config"]),
      ("v2/AccountLoginCompletedNotification", nil, ["success"]),
      ("DynamicToolCallParams", nil, ["turnId", "callId", "tool", "arguments"]),
    ] as [(String, String?, Set<String>)] {
      let missing = names.subtracting(try properties(file, type))
      #expect(missing.isEmpty, "\(file) \(type ?? ""): \(missing.sorted())")
    }
    // The messages' names, and the shapes that are one of several.
    var all = ""
    for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) where path.hasSuffix(".json") {
      all += try String(contentsOf: folder.appending(path: path), encoding: .utf8)
    }
    for name in [
      "account/read", "thread/start", "turn/start", "turn/steer", "turn/interrupt", "item/tool/call",
      "item/agentMessage/delta", "item/started", "thread/tokenUsage/updated", "turn/completed",
      "account/rateLimits/updated", "account/rateLimits/read", "model/list", "config/read", "mcpServerStatus/list",
      "account/login/start", "account/login/completed", "authUrl", "planType", "contentItems", "success", "inputText",
      "inputImage", "imageUrl", "commandExecution", "fileChange", "mcpToolCall", "webSearch", "usageLimitExceeded",
      "contextWindowExceeded",
    ] {
      #expect(all.contains("\"\(name)\""), "\(name)")
    }
  }

  @Test func itLooksAnswersAndRemembers() async throws {
    let models = Mutex<[ModelInfo]>([])
    let usage = Mutex<[PlanUsage]>([])
    let request = BrainRequest(
      pick: CodexConnection().standard, onModels: { list in models.withLock { $0 = list } },
      onUsage: { now in usage.withLock { $0.append(now) } })
    let brain = try await CodexConnection().makeBrain(request, host: LiveGate.RedScreen())
    let look = await collect(brain.send(TurnInput(text: "Take a screenshot. What colour fills it?")))
    #expect(ends(look) == .completed)
    #expect(words(look).lowercased().contains("red"))
    let again = await collect(brain.send(TurnInput(text: "Which colour was that? One word.")))
    #expect(words(again).lowercased().contains("red"))
    #expect(models.withLock { $0.contains { $0.value == "gpt-6-luna" } })
    #expect(usage.withLock { !$0.isEmpty })
    await brain.shutdown()
  }

  /// A research session's two tools, as the app gives them.
  final class Guides: ToolHost {
    private let state = Mutex((guide: "", sources: 0, last: ""))
    var guide: String { state.withLock { $0.guide } }
    var sources: Int { state.withLock { $0.sources } }
    var last: String { state.withLock { $0.last } }

    var tools: [ToolSpec] {
      [
        ToolSpec(
          name: "save_guide",
          description: "Saves the whole guide for the app you are researching: short lines under plain headings, from "
            + "what the pages say. sources: the web addresses it came from.",
          inputSchema: [
            "type": "object", "additionalProperties": false, "required": ["text", "sources"],
            "properties": ["text": ["type": "string"], "sources": ["type": "array", "items": ["type": "string"]]],
          ]),
        ToolSpec(
          name: "report",
          description: "Tells the user how your task is going: step (a few words) and state: working, done or failed.",
          inputSchema: [
            "type": "object", "additionalProperties": false, "required": ["state"],
            "properties": [
              "step": ["type": "string"], "state": ["type": "string", "enum": ["working", "done", "failed"]],
            ],
          ]),
      ]
    }

    func call(_ call: ToolCall) async -> ToolResult {
      state.withLock { state in
        if call.name == "save_guide" {
          state.guide = call.arguments["text"]?.string ?? ""
          state.sources = call.arguments["sources"]?.array?.count ?? 0
        } else {
          state.last = call.arguments["state"]?.string ?? ""
        }
      }
      return .text("ok")
    }

    func summary(for call: ToolCall) -> String { call.name }
  }

  /// The app fails a research session that ends without a guide, so finding the answer isn't enough.
  @Test func aResearchSessionSearchesAndSavesItsGuide() async throws {
    let request = BrainRequest(pick: CodexConnection().standard, purpose: .research)
    let guides = Guides()
    let brain = try await CodexConnection().makeBrain(request, host: guides)
    let events = await collect(
      brain.send(
        TurnInput(
          text: "Research for Blender: “Which keys move, turn and scale an object?”.\n\nSosia has no guide for "
            + "Blender yet.\n\nSearch and read, then save the whole guide with save_guide, then report done.")))
    #expect(ends(events) == .completed)
    print("LIVE guide: \(guides.guide.count) characters, \(guides.sources) sources, ended \(guides.last)")
    #expect(guides.guide.contains("G"))
    #expect(guides.sources > 0)
    #expect(guides.last == "done")
    await brain.shutdown()
  }
}
