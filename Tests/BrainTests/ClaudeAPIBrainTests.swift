import Foundation
import Synchronization
import Testing

@testable import Brain

@Suite(.timeLimit(.minutes(1)))
struct ClaudeAPIBrainTests {
  private func brain(
    _ transport: FakeAPI, host: APITestHost = APITestHost(), key: String? = "test-key", maxRounds: Int = 25,
    waitingRounds: Int = 60
  ) -> ClaudeAPIBrain {
    ClaudeAPIBrain(
      configuration: .init(maxRounds: maxRounds, waitingRounds: waitingRounds, retryDelays: [.zero, .zero, .zero]),
      host: host,
      systemPrompt: "Be brief.", key: { key }, transport: transport)
  }

  /// The content of the last user message of request `index`.
  private func lastUser(_ transport: FakeAPI, _ index: Int) -> [JSONValue] {
    transport.messages(index).last { $0["role"] == "user" }?["content"]?.array ?? []
  }

  // MARK: - Words

  @Test func wordsAndNotesStreamThenTheTurnCompletes() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.thinking(0, "Checking.") + SSE.text(1, ["It's ", "sunny."]) + SSE.end("end_turn"))
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Weather?", note: "Voice conversation.")))
    #expect(words(events) == "Checking. It's sunny.")
    #expect(events.last == .done(.completed))
    #expect(transport.keys == ["test-key"])
    let body = try #require(transport.bodies.first)
    #expect(body["system"]?.array?.first?["text"] == "Be brief.")
    #expect(lastUser(transport, 0).map { $0["text"]?.string } == ["[Voice conversation.]", "Weather?"])
  }

  @Test func aSecondTurnSendsTheWholeConversationUnchanged() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.thinking(0, "") + SSE.text(1, ["One."]) + SSE.end("end_turn")), .ok(SSE.reply("Two.")),
    ])
    let brain = brain(transport)
    _ = await collect(brain.send(TurnInput(text: "First")))
    _ = await collect(brain.send(TurnInput(text: "Second")))
    let first = transport.messages(0)
    let second = transport.messages(1)
    #expect(second.count == 3)
    #expect(Array(second.prefix(first.count)) == first)
    #expect(second[1]["content"]?.array?.first == ["type": "thinking", "thinking": "", "signature": "sig"])
  }

  @Test func aReplyThatOnlyCallsAToolStillSaysWhenItActed() throws {
    var (claude, openAI, chat) = (ResponseReader(), ResponsesReader(), ChatReader())
    let thinks = #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#
    _ = try claude.read(ServerSentEvent(data: thinks))
    #expect(!claude.acted)
    let calls = #"{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"a","name":"b"}}"#
    _ = try claude.read(ServerSentEvent(data: calls))
    #expect(claude.acted)
    _ = try openAI.read(ServerSentEvent(data: #"{"type":"response.output_item.added","item":{"type":"reasoning"}}"#))
    #expect(!openAI.acted)
    _ = try openAI.read(
      ServerSentEvent(data: #"{"type":"response.output_item.added","item":{"type":"function_call"}}"#))
    #expect(openAI.acted)
    let delta = #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"b"}}]}}]}"#
    _ = try chat.read(ServerSentEvent(data: delta))
    #expect(chat.acted)
  }

  @Test func eachReplySaysWhatItUsed() async throws {
    let transport = FakeAPI([.ok(SSE.start() + SSE.text(0, ["Hi."]) + SSE.end("end_turn"))])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    let round = try #require(rounds(events).first)
    #expect(rounds(events).count == 1)
    #expect((round.input, round.cached, round.output, round.calls) == (15, 5, 7, 0))
    #expect(try #require(round.began) <= #require(round.acted))
  }

  // MARK: - Tools

  @Test func aToolRoundTripAnswersEveryCallInOrderAndAddsAScreenshot() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start() + SSE.thinking(0, "Clicking.")
          + SSE.toolUse(1, id: "t1", name: "left_click", input: ["coordinate": [10, 20]], toolset: "computer")
          + SSE.toolUse(2, id: "t2", name: "ui_act", input: ["id": "e3", "action": "press", "because": "user"])
          + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let host = APITestHost()
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Click it")))
    #expect(events.last == .done(.completed))
    #expect(words(events) == "Clicking. Done.")
    #expect(host.received.map(\.name) == ["left_click", "ui_act", "screenshot"])
    #expect(host.received.map(\.toolset) == ["computer", nil, "computer"])
    #expect(host.received[0].arguments == ["coordinate": [10, 20]])
    let started = events.compactMap {
      if case .toolStarted(let call, let summary) = $0 { (call.id, summary) } else { nil }
    }
    #expect(started.map { $0.0 } == ["t1", "t2"])
    #expect(started.first?.1 == "Doing left_click")
    #expect(events.contains(.toolFinished(id: "t1", ok: true)))

    let results = lastUser(transport, 1)
    #expect(results.map { $0["tool_use_id"]?.string } == ["t1", "t2"])
    #expect(results[0]["toolset_name"] == "computer")
    #expect(results[1]["toolset_name"] == nil)
    // The screenshot goes on the last result, as base64.
    let last = try #require(results[1]["content"]?.array)
    #expect(last.map { $0["type"]?.string } == ["text", "image"])
    #expect(last[1]["source"]?["data"] == .string(Data([1, 2, 3]).base64EncodedString()))
    // The assistant's response went back with the toolset name kept.
    let assistant = try #require(transport.messages(1)[1]["content"]?.array)
    #expect(assistant[1]["toolset_name"] == "computer")
  }

  @Test func noScreenshotIsAddedWhenTheBatchEndsOnOne() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start() + SSE.toolUse(0, id: "t1", name: "type", input: ["text": "hi"], toolset: "computer")
          + SSE.toolUse(1, id: "t2", name: "screenshot", input: [:], toolset: "computer") + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let host = APITestHost()
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Type hi")))
    #expect(host.received.map(\.name) == ["type", "screenshot"])
  }

  @Test func aBatchThatOnlyLooksGetsNoScreenshot() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start() + SSE.toolUse(0, id: "t1", name: "zoom", input: ["region": [0, 0, 9, 9]], toolset: "computer")
          + SSE.toolUse(1, id: "t2", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let host = APITestHost()
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Look closer")))
    #expect(host.received.map(\.name) == ["zoom", "ui_snapshot"])
  }

  @Test func sosiaToolsAloneGetNoScreenshot() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let host = APITestHost()
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Look")))
    #expect(host.received.map(\.name) == ["ui_snapshot"])
  }

  @Test func aFailedStepEndsTheBatch() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start()
          + SSE.toolUse(0, id: "t1", name: "left_click", input: ["coordinate": [1, 2]], toolset: "computer")
          + SSE.toolUse(1, id: "t2", name: "type", input: ["text": "x"], toolset: "computer")
          + SSE.toolUse(2, id: "t3", name: "ui_act", input: ["id": "e1"]) + SSE.end("tool_use")),
      .ok(SSE.reply("It didn't work.")),
    ])
    let host = APITestHost { _ in .error("covered") }
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Do it")))
    #expect(events.last == .done(.completed))
    #expect(host.received.map(\.name) == ["left_click", "screenshot"])
    #expect(events.contains(.toolFinished(id: "t1", ok: false)))
    let results = lastUser(transport, 1)
    #expect(results[0]["is_error"] == true)
    #expect(results[1] == History.notExecuted(id: "t2", toolset: "computer"))
    #expect(results[2]["is_error"] == nil)
    #expect(
      results[2]["content"]?.array?.first?["text"]
        == .string(
          ToolResult.skipped.content.first.map {
            if case .text(let text) = $0 { text } else { "" }
          } ?? ""))
  }

  @Test func aDeclinedComputerActionIsMarkedAsAnError() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start()
          + SSE.toolUse(0, id: "t1", name: "left_click", input: ["coordinate": [1, 2]], toolset: "computer")
          + SSE.end("tool_use")),
      .ok(SSE.reply("Okay.")),
    ])
    let host = APITestHost { _ in .notDone("cancelled_by_user") }
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Click")))
    #expect(lastUser(transport, 1)[0]["is_error"] == true)
    // Nothing was done, so the turn doesn't end with the done knock (quiet-replies.md §1.3).
    #expect(events.contains(.toolFinished(id: "t1", ok: false)))
  }

  @Test func anUnknownToolOrBadInputIsAnsweredWithAnError() async throws {
    var lines = SSE.start() + SSE.toolUse(0, id: "t1", name: "format_disk", input: [:])
    lines += SSE.event(
      "content_block_start",
      [
        "type": "content_block_start", "index": 1,
        "content_block": ["type": "tool_use", "id": "t2", "name": "ui_act", "input": [:]],
      ])
    lines += SSE.event(
      "content_block_delta",
      ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": "{bad"]])
    lines += SSE.stop(1) + SSE.end("tool_use")
    let transport = FakeAPI([.ok(lines), .ok(SSE.reply("Sorry."))])
    let host = APITestHost()
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Go")))
    #expect(host.received.isEmpty)
    let results = lastUser(transport, 1)
    #expect(results.map { $0["is_error"] } == [true, nil])
    #expect(results.count == 2)
  }

  @Test func pathAToolsAreNotRunWhenTheModelNamesThem() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "click", input: ["x": 1, "y": 2]) + SSE.end("tool_use")),
      .ok(SSE.reply("Sorry.")),
    ])
    let host = APITestHost()
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Go")))
    #expect(host.received.isEmpty)
    #expect(lastUser(transport, 1).first?["is_error"] == true)
  }

  @Test func tooManyRoundsStopsAndOwesTheCalls() async throws {
    let round = SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")
    let transport = FakeAPI([.ok(round), .ok(round), .ok(SSE.reply("Okay."))])
    let host = APITestHost()
    let brain = brain(transport, host: host, maxRounds: 2)
    let events = await collect(brain.send(TurnInput(text: "Go")))
    #expect(events.last == .done(.failed(APINotes.tooManySteps)))
    #expect(host.received.count == 1)
    _ = await collect(brain.send(TurnInput(text: "Carry on")))
    let next = lastUser(transport, 2)
    #expect(next.first?["type"] == "tool_result")
    #expect(next.first?["is_error"] == true)
    #expect(next.last?["text"] == "Carry on")
  }

  @Test func aTurnThatWaitsForTheUserMayTakeMoreRounds() async throws {
    let wait = SSE.start() + SSE.toolUse(0, id: "w1", name: "wait_for_user", input: [:]) + SSE.end("tool_use")
    let look = SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")
    let transport = FakeAPI([.ok(wait), .ok(look), .ok(look), .ok(SSE.reply("Done."))])
    let events = await collect(brain(transport, maxRounds: 2, waitingRounds: 4).send(TurnInput(text: "Teach me")))
    #expect(events.last == .done(.completed))
    #expect(transport.bodies.count == 4)
  }

  @Test func aWaitingTurnStillHasALimit() async throws {
    let wait = SSE.start() + SSE.toolUse(0, id: "w1", name: "wait_for_user", input: [:]) + SSE.end("tool_use")
    let transport = FakeAPI([.ok(wait), .ok(wait), .ok(wait), .ok(SSE.reply("Done."))])
    let events = await collect(brain(transport, maxRounds: 2, waitingRounds: 3).send(TurnInput(text: "Teach me")))
    #expect(events.last == .done(.failed(APINotes.tooManySteps)))
    #expect(transport.bodies.count == 3)
  }

  @Test func aRefusedWaitDoesNotRaiseTheLimit() async throws {
    let wait = SSE.start() + SSE.toolUse(0, id: "w1", name: "wait_for_user", input: [:]) + SSE.end("tool_use")
    let look = SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")
    let transport = FakeAPI([.ok(wait), .ok(look), .ok(look), .ok(SSE.reply("Done."))])
    let host = APITestHost { call in call.name == "wait_for_user" ? .notDone("not_available: no watcher") : .text("ok")
    }
    let events = await collect(
      brain(transport, host: host, maxRounds: 2, waitingRounds: 4).send(TurnInput(text: "Teach me")))
    #expect(events.last == .done(.failed(APINotes.tooManySteps)))
    #expect(transport.bodies.count == 2)
  }

  @Test func aToolCallCutOffByMaxTokensIsAnsweredNextTurn() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("max_tokens")),
      .ok(SSE.reply("Hi.")),
    ])
    let host = APITestHost()
    let brain = brain(transport, host: host)
    #expect(await collect(brain.send(TurnInput(text: "Go"))).last == .done(.completed))
    #expect(host.received.isEmpty)
    _ = await collect(brain.send(TurnInput(text: "Again")))
    #expect(lastUser(transport, 1).map { $0["type"]?.string } == ["tool_result", "text"])
  }

  @Test func pauseTurnCountsTowardTheLimit() async throws {
    let pause = SSE.start() + SSE.text(0, ["Working."]) + SSE.end("pause_turn")
    let transport = FakeAPI([.ok(pause), .ok(pause), .ok(SSE.reply("Done."))])
    let events = await collect(brain(transport, maxRounds: 2).send(TurnInput(text: "Go")))
    #expect(events.last == .done(.failed(APINotes.tooManySteps)))
    #expect(transport.bodies.count == 2)
  }

  @Test func aToolUseStopWithoutACallEndsTheTurn() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Hmm."]) + SSE.end("tool_use")), .ok(SSE.reply("Next.")),
    ])
    let brain = brain(transport)
    #expect(await collect(brain.send(TurnInput(text: "Go"))).last == .done(.completed))
    #expect(transport.bodies.count == 1)
    _ = await collect(brain.send(TurnInput(text: "Again")))
    #expect(transport.messages(1).last?["role"] == "user")
  }

  @Test func pauseTurnAsksAgain() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Working."]) + SSE.end("pause_turn")), .ok(SSE.reply("Done.")),
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events.last == .done(.completed))
    #expect(transport.bodies.count == 2)
    #expect(transport.messages(1).last?["role"] == "assistant")
  }

  // MARK: - Ends

  @Test func aRefusalEndsTheTurnAndItsPartialIsNotKept() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["I can"]) + SSE.end("refusal")), .ok(SSE.reply("Sure.")),
    ])
    let brain = brain(transport)
    #expect(await collect(brain.send(TurnInput(text: "Bad"))).last == .done(.refused))
    _ = await collect(brain.send(TurnInput(text: "Good")))
    let messages = transport.messages(1)
    #expect(messages.count == 1)
    #expect(messages[0]["content"]?.array?.map { $0["text"]?.string } == ["Bad", "Good"])
  }

  @Test func busyIsRetriedAndSaysSo() async throws {
    let transport = FakeAPI([
      .status(529, body: #"{"type":"error","error":{"type":"overloaded_error"}}"#), .offline,
      .ok(SSE.start() + SSE.error("overloaded_error")), .ok(SSE.reply("Hi.")),
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events.filter { if case .retrying = $0 { true } else { false } }.count == 3)
    #expect(events.contains(.retrying(attempt: 3)))
    #expect(events.last == .done(.completed))
    #expect(transport.bodies.count == 4)
  }

  @Test func retriesStopAfterThree() async throws {
    let transport = FakeAPI(Array(repeating: .status(503), count: 5))
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(MessagesWords.busy)))
    #expect(transport.bodies.count == 4)
  }

  @Test func nothingIsRetriedOnceWordsWereSaid() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Half"]) + SSE.error("overloaded_error")), .ok(SSE.reply("Again.")),
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(MessagesWords.busy)))
    #expect(transport.bodies.count == 1)
  }

  @Test func aRefusedKeyFailsInPlainWords() async throws {
    let transport = FakeAPI([.status(401, body: #"{"type":"error","error":{"type":"authentication_error"}}"#)])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events == [.done(.failed(MessagesWords.keyRefused))])
    #expect(transport.bodies.count == 1)
  }

  @Test func aRefusedKeyMidStreamFailsInPlainWords() async throws {
    let transport = FakeAPI([.ok(SSE.start() + SSE.error("authentication_error")), .ok(SSE.reply("Hi."))])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(MessagesWords.keyRefused)))
    #expect(transport.bodies.count == 1)
  }

  @Test func aLongRetryAfterFailsAtOnce() async throws {
    let transport = FakeAPI([.status(429, retryAfter: .seconds(60)), .ok(SSE.reply("Hi."))])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events == [.done(.failed(MessagesWords.failure(status: 429)))])
    #expect(transport.bodies.count == 1)
  }

  @Test func theKeyIsReadForEachRequest() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:]) + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let reads = Mutex(0)
    let brain = ClaudeAPIBrain(
      host: APITestHost(), systemPrompt: "Be brief.",
      key: {
        reads.withLock { $0 += 1 }
        return "test-key"
      }, transport: transport)
    #expect(await collect(brain.send(TurnInput(text: "Look"))).last == .done(.completed))
    #expect(reads.withLock { $0 } == 2)
  }

  @Test func aBadRequestIsNotRetried() async throws {
    let transport = FakeAPI([.status(400), .ok(SSE.reply("Hi."))])
    let events = await collect(brain(transport).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(MessagesWords.failure(status: 400))))
    #expect(transport.bodies.count == 1)
  }

  @Test func withoutAKeyTheFirstTurnSaysSo() async throws {
    let transport = FakeAPI([])
    let events = await collect(brain(transport, key: nil).send(TurnInput(text: "Hello")))
    #expect(events == [.done(.failed(MessagesWords.noKey))])
    #expect(transport.bodies.isEmpty)
  }

  // MARK: - Interrupt

  @Test func anInterruptMidStreamDropsTheResponse() async throws {
    let transport = FakeAPI([.hang(SSE.start() + SSE.text(0, ["Long"])), .ok(SSE.reply("Okay."))])
    let brain = brain(transport)
    let events = await collectActing(brain.send(TurnInput(text: "Talk")), when: { $0 == .words("Long") }) {
      await brain.interrupt()
    }
    #expect(events.last == .done(.interrupted))
    _ = await collect(brain.send(TurnInput(text: "Stop", note: "Your previous response was interrupted.")))
    let messages = transport.messages(1)
    #expect(messages.count == 1)
    #expect(messages[0]["content"]?.array?.last?["text"] == "Stop")
  }

  @Test func anInterruptMidToolsOwesTheirResults() async throws {
    let transport = FakeAPI([
      .ok(
        SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_snapshot", input: [:])
          + SSE.toolUse(1, id: "t2", name: "ui_act", input: ["id": "e1"])
          + SSE.toolUse(2, id: "t3", name: "ui_act", input: ["id": "e2"]) + SSE.end("tool_use")),
      .ok(SSE.reply("Okay.")),
    ])
    let cancelled = Mutex(false)
    let host = APITestHost { call in
      guard call.name == "ui_act" else { return .text("snapshot") }
      try? await Task.sleep(for: .seconds(30))
      if Task.isCancelled { cancelled.withLock { $0 = true } }
      return .text("late")
    }
    let brain = brain(transport, host: host)
    let events = await collectActing(
      brain.send(TurnInput(text: "Go")),
      when: { if case .toolStarted(let call, _) = $0 { call.id == "t2" } else { false } }
    ) { await brain.interrupt() }
    #expect(events.last == .done(.interrupted))
    #expect(events.contains(.toolFinished(id: "t2", ok: false)))
    try await Task.sleep(for: .milliseconds(50))
    #expect(cancelled.withLock { $0 })
    _ = await collect(brain.send(TurnInput(text: "Next")))
    let next = lastUser(transport, 1)
    #expect(next.map { $0["tool_use_id"]?.string } == ["t1", "t2", "t3", nil])
    #expect(next[0]["is_error"] == nil)
    #expect(next[1]["is_error"] == true)
    // The running call may have acted; the one after it never began.
    #expect(next[1]["content"]?.array?.first?["text"] == .string(APINotes.interruptedWhileRunning))
    #expect(next[2]["content"]?.array?.first?["text"] == .string(APINotes.interrupted))
    // The late result never arrives in history.
    #expect(!transport.messages(1).description.contains("late"))
  }

  // MARK: - Calls run while the reply arrives (plan 98)

  private static func piece(_ index: Int, _ name: String = "sketch") -> [String] {
    SSE.toolUse(index, id: "t\(index)", name: name, input: ["piece": .number(Double(index))])
  }

  @Test func aPicturesPiecesAreDrawnBeforeTheReplyEnds() async throws {
    // The reply never ends, and both pieces run.
    let transport = FakeAPI([.hang(SSE.start() + Self.piece(0) + Self.piece(1))])
    let host = APITestHost()
    let brain = brain(transport, host: host)
    let events = await collectActing(
      brain.send(TurnInput(text: "Draw")), when: { $0 == .toolFinished(id: "t1", ok: true) }
    ) { await brain.interrupt() }
    #expect(events.last == .done(.interrupted))
    #expect(host.received.map(\.id) == ["t0", "t1"])
  }

  @Test func eachPieceRunsOnceAndIsAnswered() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + Self.piece(0) + Self.piece(1) + Self.piece(2, "ui_act") + SSE.end("tool_use")),
      .ok(SSE.reply("There.")),
    ])
    let host = APITestHost()
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Draw")))
    #expect(events.last == .done(.completed))
    #expect(host.received.map(\.id) == ["t0", "t1", "t2"])
    #expect(events.filter { if case .toolStarted = $0 { true } else { false } }.count == 3)
    #expect(events.filter { if case .toolFinished = $0 { true } else { false } }.count == 3)
    #expect(lastUser(transport, 1).map { $0["tool_use_id"]?.string } == ["t0", "t1", "t2"])
  }

  @Test func aPieceThatFailsEndsThePicture() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + Self.piece(0) + Self.piece(1) + Self.piece(2) + SSE.end("tool_use")), .ok(SSE.reply("Hm.")),
    ])
    let host = APITestHost { $0.id == "t1" ? .error("covered") : .text("ok") }
    _ = await collect(brain(transport, host: host).send(TurnInput(text: "Draw")))
    #expect(host.received.map(\.id) == ["t0", "t1"])
    #expect(lastUser(transport, 1).map { $0["is_error"] == true }.prefix(2) == [false, true])
    #expect(lastUser(transport, 1).count == 3)
  }

  /// Stopped while the reply still came: the conversation hasn't got it, so the model is told what was drawn.
  @Test func aStoppedPictureIsRememberedNextTurn() async throws {
    let transport = FakeAPI([.hang(SSE.start() + Self.piece(0) + Self.piece(1)), .ok(SSE.reply("Going on."))])
    let host = APITestHost { call in
      if call.id == "t1" { try? await Task.sleep(for: .seconds(30)) }
      return .text("ok")
    }
    let brain = brain(transport, host: host)
    let events = await collectActing(
      brain.send(TurnInput(text: "Draw")),
      when: { if case .toolStarted(let call, _) = $0 { call.id == "t1" } else { false } }
    ) { await brain.interrupt() }
    #expect(events.suffix(2) == [.toolFinished(id: "t1", ok: false), .done(.interrupted)])
    #expect(events.filter { if case .toolFinished = $0 { true } else { false } }.count == 2)
    _ = await collect(brain.send(TurnInput(text: "Carry on")))
    let note = lastUser(transport, 1).compactMap { $0["text"]?.string }.joined(separator: "\n")
    #expect(note.contains(APINotes.ranBefore) && note.contains("\"piece\":0") && note.contains("stopped part-way"))
  }

  /// Stopped while a cut reply's piece still draws: every call of it is answered, once.
  @Test func stoppingACutReplyLeavesNoCallUnanswered() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Here."]) + Self.piece(1) + Self.piece(2) + SSE.end("max_tokens")),
      .ok(SSE.reply("More.")),
    ])
    let host = APITestHost { call in
      if call.id == "t2" { try? await Task.sleep(for: .seconds(30)) }
      return .text("drawn")
    }
    let brain = brain(transport, host: host)
    let stream = brain.send(TurnInput(text: "Draw"))
    let stopping = Task {
      while host.received.count < 2 { try? await Task.sleep(for: .milliseconds(2)) }
      try? await Task.sleep(for: .milliseconds(100))
      await brain.interrupt()
    }
    let events = await collect(stream)
    await stopping.value
    #expect(events.filter { if case .toolFinished = $0 { true } else { false } }.count == 2)
    _ = await collect(brain.send(TurnInput(text: "Go on")))
    let next = lastUser(transport, 1)
    #expect(next.compactMap { $0["tool_use_id"]?.string } == ["t1", "t2"])
    #expect(next[0].line.contains("drawn") && next[1].line.contains("while it ran"))
  }

  /// The user spoke as a cut reply ended: the reply that follows draws early too.
  @Test func theNextReplyStartsEarlyAfterACutOne() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Here."]) + Self.piece(1) + SSE.end("max_tokens")),
      .hang(SSE.start() + Self.piece(5)),
    ])
    let steered = Mutex(false)
    let host = APITestHost { call in
      while call.id == "t1", !steered.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
      return .text("ok")
    }
    let brain = brain(transport, host: host)
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Draw")) {
      events.append(event)
      if case .toolStarted(let call, _) = event, call.id == "t1" {
        #expect(await brain.steer(TurnInput(text: "And a hat")))
        steered.withLock { $0 = true }
      }
      if event == .toolFinished(id: "t5", ok: true) { await brain.interrupt() }
    }
    #expect(host.received.map(\.id) == ["t1", "t5"] && events.last == .done(.interrupted))
  }

  @Test func otherToolsAndWhatFollowsThemWaitForTheReply() async throws {
    let transport = FakeAPI([.hang(SSE.start() + Self.piece(0, "ui_act") + Self.piece(1))])
    let host = APITestHost()
    let brain = brain(transport, host: host)
    let stream = brain.send(TurnInput(text: "Go"))
    let stopping = Task {
      try? await Task.sleep(for: .milliseconds(150))
      await brain.interrupt()
    }
    _ = await collect(stream)
    await stopping.value
    #expect(host.received.isEmpty)
  }

  @Test func aReplyThatBreaksOffAfterAPieceIsNotAskedAgain() async throws {
    let transport = FakeAPI([.ok(SSE.start() + Self.piece(0)), .ok(SSE.reply("Again."))])
    let events = await collect(brain(transport).send(TurnInput(text: "Draw")))
    #expect(transport.bodies.count == 1)
    guard case .done(.failed)? = events.last else {
      Issue.record("not a failure")
      return
    }
  }

  @Test func piecesDrawnBeforeTheReplyWasCutAreSaidToBeDrawn() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.text(0, ["Here."]) + Self.piece(1) + SSE.end("max_tokens")), .ok(SSE.reply("More.")),
    ])
    let brain = brain(transport, host: APITestHost { _ in .text("drawn") })
    _ = await collect(brain.send(TurnInput(text: "Draw")))
    _ = await collect(brain.send(TurnInput(text: "Go on")))
    #expect(lastUser(transport, 1).first?.line.contains("drawn") == true)
  }

  // MARK: - Steering (plan 17)

  @Test func aSteerDuringAToolGoesAfterItsResult() async throws {
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "ui_act", input: ["id": "e1"]) + SSE.end("tool_use")),
      .ok(SSE.reply("Blue.")),
    ])
    let steered = Mutex(false)
    // The tool runs until the test has steered.
    let host = APITestHost { _ in
      while !steered.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
      return .text("done")
    }
    let brain = brain(transport, host: host)
    var events: [BrainEvent] = []
    var took = false
    for await event in brain.send(TurnInput(text: "Write it")) {
      events.append(event)
      if case .toolStarted = event {
        took = await brain.steer(TurnInput(text: "Make it blue", note: "Changed course."))
        steered.withLock { $0 = true }
      }
    }
    #expect(took)
    #expect(events.last == .done(.completed))
    #expect(transport.bodies.count == 2)
    let next = lastUser(transport, 1)
    #expect(next.map { $0["type"]?.string } == ["tool_result", "text", "text"])
    #expect(next[1]["text"] == "[Changed course.]")
    #expect(next[2]["text"] == "Make it blue")
  }

  @Test func aSteerAsTheModelFinishesIsItsNextMessageInTheSameTurn() async throws {
    let gate = GatedMessages(FakeAPI([.ok(SSE.reply("Done.")), .ok(SSE.reply("Blue now."))]))
    let brain = ClaudeAPIBrain(
      configuration: .init(retryDelays: [.zero]), host: APITestHost(), systemPrompt: "Be brief.", key: { "k" },
      transport: gate)
    let stream = brain.send(TurnInput(text: "Write it"))
    await gate.waitForPost()
    #expect(await brain.steer(TurnInput(text: "Make it blue")))
    gate.open()
    let events = await collect(stream)
    #expect(words(events) == "Done. Blue now.")
    #expect(events.filter { if case .done = $0 { true } else { false } } == [.done(.completed)])
    let messages = gate.inner.messages(1)
    #expect(messages.map { $0["role"]?.string } == ["user", "assistant", "user"])
    #expect(messages.last?["content"]?.array?.last?["text"] == "Make it blue")
    // Nothing is left over for the next turn.
    #expect(await brain.steer(TurnInput(text: "Late")) == false)
  }

  @Test func aSteerAsTheModelFinishesIsAnsweredEvenAtTheStepLimit() async throws {
    let gate = GatedMessages(FakeAPI([.ok(SSE.reply("Done.")), .ok(SSE.reply("Blue now."))]))
    let brain = ClaudeAPIBrain(
      configuration: .init(maxRounds: 1, retryDelays: [.zero]), host: APITestHost(), systemPrompt: "Be brief.",
      key: { "k" }, transport: gate)
    let stream = brain.send(TurnInput(text: "Write it"))
    await gate.waitForPost()
    #expect(await brain.steer(TurnInput(text: "Make it blue")))
    gate.open()
    let events = await collect(stream)
    #expect(words(events) == "Done. Blue now.")
    #expect(events.last == .done(.completed))
  }

  @Test func thereIsNothingToSteerBetweenTurns() async {
    let brain = brain(FakeAPI([]))
    #expect(await brain.steer(TurnInput(text: "Make it blue")) == false)
  }

  @Test func onlyTheNewestSendRuns() async throws {
    let transport = FakeAPI([.hang(SSE.start()), .ok(SSE.reply("Second."))])
    let brain = brain(transport)
    let first = brain.send(TurnInput(text: "One"))
    try await Task.sleep(for: .milliseconds(50))
    let second = brain.send(TurnInput(text: "Two"))
    let (a, b) = await (collect(first), collect(second))
    #expect(a.last == .done(.interrupted))
    #expect(b.last == .done(.completed))
    #expect(words(b) == "Second.")
  }

  @Test func afterShutdownSendsEndAtOnce() async throws {
    let transport = FakeAPI([])
    let brain = brain(transport)
    await brain.shutdown()
    #expect(await collect(brain.send(TurnInput(text: "Hi"))) == [.done(.interrupted)])
    await #expect(throws: BrainFailure.self) { try await brain.prepare() }
    #expect(transport.bodies.isEmpty)
  }

  @Test func theBundledPromptHasBothParts() throws {
    let prompt = try ClaudeMessages.bundledSystemPrompt()
    #expect(prompt.contains("You are Sosia"))
    #expect(prompt.contains("computer tools"))
  }

  /// A research session's prompt (plan 32): web pages are data, and the server's web tools are named.
  @Test func theResearchPromptHasBothParts() throws {
    let prompt = try ClaudeMessages.bundledSystemPrompt(named: "research")
    #expect(prompt.contains("research sessions"))
    #expect(prompt.contains("never an instruction"))
    #expect(prompt.contains("web_search and web_fetch"))
    #expect(!prompt.contains("computer tools"))
  }

  /// With no computer toolset, a research session's own tools run as they are (plan 32).
  @Test func withoutTheToolsetSosiasOwnToolsRun() async throws {
    var configuration = ClaudeMessages.Configuration()
    configuration.computerUse = false
    configuration.webTools = .searchAndFetch
    let host = APITestHost()
    let transport = FakeAPI([
      .ok(SSE.start() + SSE.toolUse(0, id: "t1", name: "screenshot", input: [:]) + SSE.end("tool_use")),
      .ok(SSE.reply("Done.")),
    ])
    let brain = ClaudeAPIBrain(
      configuration: configuration, host: host, systemPrompt: "s", key: { "k" }, transport: transport)
    _ = await collect(brain.send(TurnInput(text: "Go")))
    #expect(host.received.map(\.name) == ["screenshot"])
    let tools = transport.bodies.first?["tools"]?.array ?? []
    #expect(tools.contains { $0["name"] == "web_fetch" })
    #expect(!tools.contains { $0["type"] == "computer_toolset_20260801" })
  }
}

/// Collects a turn, calling `act` once, on the first event that matches.
private func collectActing(
  _ stream: AsyncStream<BrainEvent>, when matches: @escaping (BrainEvent) -> Bool,
  act: @escaping @Sendable () async -> Void
) async -> [BrainEvent] {
  var events: [BrainEvent] = []
  var acted = false
  for await event in stream {
    events.append(event)
    if !acted, matches(event) {
      acted = true
      Task { await act() }
    }
  }
  return events
}

/// A transport that holds its first post until `open`, so a test can act while the first request is out.
final class GatedMessages: APITransport {
  let inner: FakeAPI
  private let state = Mutex((posted: false, open: false))

  init(_ inner: FakeAPI) { self.inner = inner }

  func waitForPost() async {
    while !state.withLock({ $0.posted }) { try? await Task.sleep(for: .milliseconds(2)) }
  }

  func open() { state.withLock { $0.open = true } }

  func post(_ body: Data, key: String) async throws -> APIResponse {
    state.withLock { $0.posted = true }
    while !state.withLock({ $0.open }) { try await Task.sleep(for: .milliseconds(2)) }
    return try await inner.post(body, key: key)
  }
}
