import Foundation
import Synchronization
import Testing

@testable import Brain

@Suite(.timeLimit(.minutes(1)))
struct ClaudeCodeBrainTests {
  @Test func handshakeWritesNoUserFrame() async throws {
    let launches = Launches { frame, fake in _ = FakeClaude.answersInitialize(frame, fake) }
    let brain = launches.brain()
    try await brain.prepare()
    try await brain.prepare()  // Idempotent: still one process.
    let fake = try #require(launches.fakes.first)
    #expect(launches.fakes.count == 1)
    #expect(fake.written.count == 1)
    #expect(fake.written.first?["request"]?["subtype"]?.string == "initialize")
    #expect(!fake.written.contains(where: FakeClaude.isUserFrame))
  }

  @Test func passesTheFenceFlags() async throws {
    let launches = Launches { frame, fake in _ = FakeClaude.answersInitialize(frame, fake) }
    try await launches.brain().prepare()
    let arguments = try #require(launches.lastArguments)
    #expect(arguments.contains("--strict-mcp-config"))
    #expect(arguments.contains("claude-opus-5-5"))
  }

  @Test func textTurnStreamsWordsThenCompletes() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit(["type": "system", "subtype": "init"])
      fake.emit(FakeClaude.words("Hello"))
      fake.emit(FakeClaude.words(" there."))
      fake.emit(FakeClaude.result())
    }
    let brain = launches.brain()
    let events = await collect(brain.send(TurnInput(text: "Hi", note: "Voice conversation.")))
    #expect(words(events) == "Hello there.")
    #expect(events.last == .done(.completed))
    let frame = try #require(launches.fakes.first?.written.first(where: FakeClaude.isUserFrame))
    #expect(frame["message"]?["content"]?.string == "[Voice conversation.]\n\nHi")
  }

  @Test func aReplySaysWhenItCameAndWhatItUsed() async throws {
    @Sendable func stream(_ event: JSONValue) -> JSONValue { ["type": "stream_event", "event": event] }
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit(
        stream([
          "type": "message_start",
          "message": [
            "usage": [
              "input_tokens": 2, "cache_read_input_tokens": 100, "cache_creation_input_tokens": 30, "output_tokens": 1,
            ]
          ],
        ]))
      fake.emit(stream(["type": "content_block_start", "index": 0, "content_block": ["type": "thinking"]]))
      fake.emit(stream(["type": "content_block_start", "index": 1, "content_block": ["type": "tool_use"]]))
      fake.emit(stream(["type": "message_delta", "usage": ["output_tokens": 40]]))
      fake.emit(stream(["type": "message_stop"]))
      fake.emit(FakeClaude.result())
    }
    let round = try #require(rounds(await collect(launches.brain().send(TurnInput(text: "Hi")))).first)
    #expect((round.input, round.cached, round.output, round.calls) == (132, 100, 40, 1))
    #expect(round.acted != nil)
  }

  @Test func toolTurnCallsTheHostAndReturnsTheImage() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.words("Looking."))
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "screenshot"))
      } else if frame["type"]?.string == "control_response", frame["response"]?["request_id"]?.string == "cli-1" {
        fake.emit(FakeClaude.words(" It's red."))
        fake.emit(FakeClaude.result())
      }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    let events = await collect(brain.send(TurnInput(text: "What colour?")))
    #expect(host.callNames == ["screenshot"])
    let started = try #require(events.firstIndex { if case .toolStarted = $0 { true } else { false } })
    let later = try #require(events.lastIndex { $0 == .words(" It's red.") })
    #expect(
      events[started]
        == .toolStarted(ToolCall(id: "toolu_1", name: "screenshot", arguments: [:]), summary: "Running screenshot"))
    #expect(started < later)
    #expect(events.contains(.toolFinished(id: "toolu_1", ok: true)))
    #expect(events.last == .done(.completed))
    let answer = try #require(
      launches.fakes.first?.written.first { $0["response"]?["request_id"]?.string == "cli-1" })
    let content = answer["response"]?["response"]?["mcp_response"]?["result"]?["content"]?.array?.first
    #expect(content?["type"]?.string == "image")
    #expect(content?["mimeType"]?.string == "image/png")
    #expect(content?["data"]?.string == Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString())
  }

  @Test func answersTheMcpHandshakeAndUnknownThings() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else {
        if frame["response"]?["request_id"]?.string == "cli-5" { fake.emit(FakeClaude.result()) }
        return
      }
      fake.emit(
        FakeClaude.mcp(requestID: "cli-1", message: ["jsonrpc": "2.0", "id": "x", "method": "server/discover"]))
      fake.emit(FakeClaude.mcp(requestID: "cli-2", message: ["jsonrpc": "2.0", "id": 1, "method": "tools/list"]))
      fake.emit(FakeClaude.mcp(requestID: "cli-3", message: ["jsonrpc": "2.0", "method": "notifications/initialized"]))
      fake.emit(["type": "control_request", "request_id": "cli-4", "request": ["subtype": "can_use_tool"]])
      fake.emit(FakeClaude.toolCall(requestID: "cli-5", name: "format_disk"))
    }
    let brain = launches.brain()
    let events = await collect(brain.send(TurnInput(text: "Go")))
    #expect(events.last == .done(.completed))
    let written = try #require(launches.fakes.first?.written)
    func reply(_ id: String) -> JSONValue? {
      written.first { $0["response"]?["request_id"]?.string == id }?["response"]
    }
    #expect(reply("cli-1")?["response"]?["mcp_response"]?["result"] == [:])
    let tools = reply("cli-2")?["response"]?["mcp_response"]?["result"]?["tools"]?.array
    #expect(tools?.compactMap { $0["name"]?.string } == ["get_time", "screenshot", "slow", "decline"])
    #expect(reply("cli-3")?["response"]?["mcp_response"]?["result"] == [:])
    #expect(reply("cli-4")?["subtype"]?.string == "error")
    #expect(reply("cli-5")?["response"]?["mcp_response"]?["result"]?["isError"] == true)
    #expect(events.contains(.toolFinished(id: "toolu_1", ok: false)))
  }

  @Test func interruptEndsTheTurnAsInterrupted() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.words("A long"))
      } else if FakeClaude.isInterrupt(frame), let id = frame["request_id"]?.string {
        fake.emit(FakeClaude.controlSuccess(id, ["still_queued": []]))
        fake.emit(FakeClaude.result(error: true, terminal: "aborted_streaming"))
      }
    }
    let brain = launches.brain()
    let stream = brain.send(TurnInput(text: "Tell me a story"))
    var events: [BrainEvent] = []
    for await event in stream {
      events.append(event)
      if event == .words("A long") { await brain.interrupt() }
    }
    #expect(events.last == .done(.interrupted))
    let interrupt = try #require(launches.fakes.first?.written.first(where: FakeClaude.isInterrupt))
    #expect(interrupt["request"]?["cancel_queued"] == true)
    #expect(launches.fakes.first?.killed == false)
  }

  @Test func unansweredInterruptKillsTheProcessAndTheNextTurnRestarts() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame), frame["message"]?["content"]?.string == "Again" {
        fake.emit(FakeClaude.words("Back."))
        fake.emit(FakeClaude.result())
      } else if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.words("Stuck"))
      }
    }
    let brain = launches.brain(grace: .milliseconds(100))
    let stream = brain.send(TurnInput(text: "Hang"))
    var events: [BrainEvent] = []
    let clock = ContinuousClock()
    var interruptTook: Duration = .zero
    for await event in stream {
      events.append(event)
      if event == .words("Stuck") { interruptTook = await clock.measure { await brain.interrupt() } }
    }
    #expect(events.last == .done(.interrupted))
    #expect(launches.fakes.first?.killed == true)
    #expect(interruptTook < .seconds(1))
    let next = await collect(brain.send(TurnInput(text: "Again")))
    #expect(next.last == .done(.completed))
    #expect(launches.fakes.count == 2)
  }

  @Test func theCliCancellingAToolCallCancelsTheHostTask() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "slow"))
      } else if FakeClaude.isInterrupt(frame) {
        fake.emit(["type": "control_cancel_request", "request_id": "cli-1"])
        fake.emit(FakeClaude.result(error: true, terminal: "aborted_streaming"))
      }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Slow")) {
      events.append(event)
      if case .toolStarted = event { await brain.interrupt() }
    }
    #expect(events.last == .done(.interrupted))
    #expect(events.contains(.toolFinished(id: "toolu_1", ok: false)))
    try await Task.sleep(for: .milliseconds(100))
    #expect(host.sawCancel)
    let answers = launches.fakes.first?.written.filter { $0["response"]?["request_id"]?.string == "cli-1" }
    #expect(answers?.map { $0["response"]?["subtype"]?.string } == ["error"])
  }

  @Test func stopCancelsAToolAtOnceEvenIfTheCliDoesNot() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "slow"))
      } else if FakeClaude.isInterrupt(frame) {
        fake.emit(FakeClaude.result(error: true, terminal: "aborted_streaming"))
      }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    for await event in brain.send(TurnInput(text: "Slow")) {
      if case .toolStarted = event { await brain.interrupt() }
    }
    try await Task.sleep(for: .milliseconds(100))
    #expect(host.sawCancel)
  }

  @Test func aToolCallOutsideATurnIsRefused() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit(FakeClaude.result())
      fake.emit(FakeClaude.toolCall(requestID: "cli-9", name: "get_time"))
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    #expect(await collect(brain.send(TurnInput(text: "Hi"))).last == .done(.completed))
    try await Task.sleep(for: .milliseconds(100))
    #expect(host.callNames.isEmpty)
    let reply = launches.fakes.first?.written.first { $0["response"]?["request_id"]?.string == "cli-9" }
    #expect(reply?["response"]?["subtype"]?.string == "error")
  }

  @Test func stopDuringAColdStartStopsTheTurnBeforeItBegins() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake, after: .milliseconds(200)) { return }
      if FakeClaude.isUserFrame(frame) { fake.emit(FakeClaude.result()) }
    }
    let brain = launches.brain()
    let stream = brain.send(TurnInput(text: "Hi"))
    try await Task.sleep(for: .milliseconds(50))
    await brain.interrupt()
    #expect(await collect(stream) == [.done(.interrupted)])
    try await Task.sleep(for: .milliseconds(300))
    #expect(launches.userTexts.isEmpty)
    // The next turn runs as normal.
    #expect(await collect(brain.send(TurnInput(text: "Again"))).last == .done(.completed))
    #expect(launches.userTexts == ["Again"])
  }

  @Test func onlyTheNewestSendRuns() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake, after: .milliseconds(100)) { return }
      if FakeClaude.isUserFrame(frame) { fake.emit(FakeClaude.result()) }
    }
    let brain = launches.brain()
    let first = brain.send(TurnInput(text: "First"))
    let second = brain.send(TurnInput(text: "Second"))
    async let firstEvents = collect(first)
    async let secondEvents = collect(second)
    #expect(await firstEvents == [.done(.interrupted)])
    #expect(await secondEvents.last == .done(.completed))
    #expect(launches.userTexts == ["Second"])
  }

  @Test func aSendNobodyListensToNeverStarts() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake, after: .milliseconds(100)) { return }
      if FakeClaude.isUserFrame(frame) { fake.emit(FakeClaude.result()) }
    }
    let brain = launches.brain()
    let stream = brain.send(TurnInput(text: "Hi"))
    let listener = Task { await collect(stream) }
    listener.cancel()
    _ = await listener.value
    try await Task.sleep(for: .milliseconds(300))
    #expect(launches.userTexts.isEmpty)
  }

  @Test func shutdownEndsTheTurnAndStaysShut() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) { fake.emit(FakeClaude.words("Going")) }
    }
    let brain = launches.brain()
    var events: [BrainEvent] = []
    for await event in brain.send(TurnInput(text: "Go")) {
      events.append(event)
      if event == .words("Going") { await brain.shutdown() }
    }
    #expect(events.last == .done(.interrupted))
    #expect(launches.fakes.first?.killed == true)
    #expect(await collect(brain.send(TurnInput(text: "Again"))) == [.done(.interrupted)])
    await #expect(throws: BrainFailure.self) { try await brain.prepare() }
    #expect(launches.fakes.count == 1)
  }

  @Test func a429WithoutACodeGivesTheLimitWords() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) { fake.emit(FakeClaude.result(error: true, terminal: "api_error", status: 429)) }
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Hi")))
    #expect(events.last == .done(.failed(PlanWords.limit(nil))))
  }

  @Test func aRefusalEndsAsRefused() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(["type": "result", "subtype": "success", "is_error": false, "stop_reason": "refusal"])
      }
    }
    #expect(await collect(launches.brain().send(TurnInput(text: "Hi"))).last == .done(.refused))
  }

  @Test func handshakeReadsTheModels() async throws {
    let launches = Launches { frame, fake in
      _ = FakeClaude.answersInitialize(
        frame, fake,
        models: [["value": "claude-opus-5-5", "displayName": "Opus 5.5", "supportedEffortLevels": ["low"]]])
    }
    let brain = launches.brain()
    try await brain.prepare()
    #expect(await brain.models == [ModelInfo(value: "claude-opus-5-5", label: "Opus 5.5", efforts: [.low])])
  }

  @Test func anAliasIsRefusedBeforeLaunching() async throws {
    let launches = Launches { frame, fake in _ = FakeClaude.answersInitialize(frame, fake) }
    let events = await collect(launches.brain(model: "opus").send(TurnInput(text: "Hi")))
    #expect(events == [.done(.failed(PlanWords.notAModelID))])
    #expect(launches.fakes.isEmpty)
  }

  @Test func signedOutGivesTheSignInWords() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit([
        "type": "assistant", "error": "authentication_failed",
        "message": ["content": [["type": "text", "text": "Not logged in · Please run /login"]]],
      ])
      fake.emit(FakeClaude.result(error: true, terminal: "api_error"))
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Hi")))
    #expect(events.last == .done(.failed(PlanWords.signedOut)))
  }

  @Test func usedUpLimitGivesTheLimitWordsWithoutRetrying() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit([
        "type": "rate_limit_event",
        "rate_limit_info": ["status": "rejected", "rateLimitType": "five_hour", "resetsAt": 1_900_000_000],
      ])
      fake.emit(["type": "assistant", "error": "rate_limit"])
      fake.emit(FakeClaude.result(error: true, terminal: "api_error", status: 429))
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Hi")))
    guard case .done(.failed(let text)) = events.last else {
      Issue.record("expected a failure, got \(String(describing: events.last))")
      return
    }
    #expect(text.hasPrefix("Your Claude plan's session limit is used up. It resets"))
    #expect(events.contains { if case .usage(let usage) = $0 { usage.status == .rejected } else { false } })
    #expect(launches.fakes.first?.written.filter(FakeClaude.isUserFrame).count == 1)
  }

  @Test func exitMidTurnFailsAndTheNextTurnRestarts() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      if frame["message"]?["content"]?.string == "Again" {
        fake.emit(FakeClaude.result())
      } else {
        fake.emit(FakeClaude.words("Half"))
        fake.exit()
      }
    }
    let brain = launches.brain()
    let first = await collect(brain.send(TurnInput(text: "Go")))
    #expect(first.last == .done(.failed(PlanWords.crashed)))
    let second = await collect(brain.send(TurnInput(text: "Again")))
    #expect(second.last == .done(.completed))
    #expect(launches.fakes.count == 2)
  }

  @Test func aFreshProcessGetsTheRecapOnlyAfterAnEarlierOneWasLost() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      if frame["message"]?["content"]?.string?.hasSuffix("Go") == true {
        fake.emit(FakeClaude.words("Half"))
        fake.exit()
      } else {
        fake.emit(FakeClaude.result())
      }
    }
    let host = TestHost()
    let brain = launches.brain(host: host)
    _ = await collect(brain.send(TurnInput(text: "Go", recap: "nothing yet")))
    // Before the next turn is sent, as its note is made first (plan 123).
    #expect(host.lost == 1)
    _ = await collect(brain.send(TurnInput(text: "Again", note: "Voice.", recap: "You: Go")))
    _ = await collect(brain.send(TurnInput(text: "More", recap: "You: Go. You: Again")))

    let first = try #require(launches.fakes.first?.written.first(where: FakeClaude.isUserFrame))
    #expect(first["message"]?["content"]?.string == "Go")
    let later = try #require(launches.fakes.last?.written.filter(FakeClaude.isUserFrame))
    #expect(later.count == 2)
    let expected =
      "[You were restarted, so you don't have the conversation so far. It went like this:\nYou: Go\nVoice.]\n\nAgain"
    #expect(later.first?["message"]?["content"]?.string == expected)
    #expect(later.last?["message"]?["content"]?.string == "More")
    // Once, and not when it is shut down: there is no next turn.
    await brain.shutdown()
    #expect(host.lost == 1)
  }

  /// The program makes a long conversation shorter by itself. What was told once may be gone from it (plan 123).
  @Test func aConversationMadeShorterIsToldToTheTools() async {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit(["type": "system", "subtype": "status", "status": "compacting"])
      fake.emit(["type": "system", "subtype": "compact_boundary", "compact_metadata": ["trigger": "auto"]])
      fake.emit(FakeClaude.result())
    }
    let host = TestHost()
    #expect(await collect(launches.brain(host: host).send(TurnInput(text: "Go"))).last == .done(.completed))
    #expect(host.lost == 1)
  }

  @Test func anApiRetryIsReported() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      guard FakeClaude.isUserFrame(frame) else { return }
      fake.emit(["type": "system", "subtype": "api_retry", "attempt": 2, "retry_delay_ms": 800, "error": "overloaded"])
      fake.emit(FakeClaude.words("Done."))
      fake.emit(FakeClaude.result())
    }
    let events = await collect(launches.brain().send(TurnInput(text: "Hi")))
    #expect(events.contains(.retrying(attempt: 2)))
    #expect(events.last == .done(.completed))
  }

  @Test func unansweredInitializeFailsTheStart() async throws {
    let launches = Launches { _, _ in }
    let brain = launches.brain(startTimeout: .milliseconds(100))
    await #expect(throws: BrainFailure(PlanWords.notStarting)) { try await brain.prepare() }
    #expect(launches.fakes.first?.killed == true)
    let events = await collect(brain.send(TurnInput(text: "Hi")))
    #expect(events == [.done(.failed(PlanWords.notStarting))])
  }

  @Test func aNewTurnInterruptsTheRunningOne() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame), frame["message"]?["content"]?.string == "Second" {
        fake.emit(FakeClaude.result())
      } else if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.words("First"))
      } else if FakeClaude.isInterrupt(frame) {
        fake.emit(FakeClaude.result(error: true, terminal: "aborted_streaming"))
      }
    }
    let brain = launches.brain()
    let first = brain.send(TurnInput(text: "First"))
    var iterator = first.makeAsyncIterator()
    #expect(await iterator.next() == .words("First"))
    let second = await collect(brain.send(TurnInput(text: "Second")))
    #expect(await iterator.next() == .done(.interrupted))
    #expect(second.last == .done(.completed))
  }

  // MARK: - Steering (plan 17)

  /// A fake CLI whose turn calls `get_time`. Once the tool is answered and the steer has come, it ends the turn with
  /// `end`; a steer that isn't read then starts the CLI's next turn, which `followOn` plays.
  static func steering(
    end: @escaping @Sendable () -> JSONValue, followOn: @escaping @Sendable (FakeClaude) -> Void = { _ in }
  ) -> Launches {
    let seen = Mutex((answered: false, steered: false, ended: false))
    return Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame), frame["priority"] == nil {
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "get_time"))
        return
      }
      let ready = seen.withLock { seen -> Bool in
        if FakeClaude.isUserFrame(frame) {
          seen.steered = true
        } else if frame["response"]?["request_id"]?.string == "cli-1" {
          seen.answered = true
        } else {
          return false
        }
        guard seen.answered, seen.steered, !seen.ended else { return false }
        seen.ended = true
        return true
      }
      guard ready else { return }
      fake.emit(end())
      followOn(fake)
    }
  }

  /// Sends "Write it", and steers with "Make it blue" once its tool has started.
  static func steer(_ brain: ClaudeCodeBrain, first: UUID, steer: UUID) async -> (events: [BrainEvent], took: Bool) {
    var events: [BrainEvent] = []
    var took = false
    for await event in brain.send(TurnInput(id: first, text: "Write it")) {
      events.append(event)
      if case .toolStarted = event {
        took = await brain.steer(TurnInput(id: steer, text: "Make it blue", note: "Changed course."))
      }
    }
    return (events, took)
  }

  @Test func aSteerIsWrittenAsNextAndReadInTheSameTurn() async throws {
    let first = UUID()
    let steer = UUID()
    let launches = Self.steering { FakeClaude.result(consumed: [first, steer]) }
    let (events, took) = await Self.steer(launches.brain(), first: first, steer: steer)
    #expect(took)
    #expect(events.filter { if case .done = $0 { true } else { false } } == [.done(.completed)])
    let frames = launches.fakes.first?.written.filter(FakeClaude.isUserFrame) ?? []
    #expect(frames.count == 2)
    #expect(frames.first?["priority"] == nil)
    #expect(frames.last?["priority"] == "next")
    #expect(frames.last?["uuid"]?.string == steer.uuidString.lowercased())
    #expect(frames.last?["message"]?["content"]?.string == "[Changed course.]\n\nMake it blue")
  }

  @Test func aSteerTheTurnDidntReadCarriesTheStreamIntoTheNextTurn() async throws {
    let first = UUID()
    let steer = UUID()
    let launches = Self.steering(end: { FakeClaude.result(consumed: [first]) }) { fake in
      fake.emit(FakeClaude.messageStart())
      fake.emit(FakeClaude.words("Blue now."))
      fake.emit(FakeClaude.result(consumed: [steer]))
    }
    let (events, took) = await Self.steer(launches.brain(), first: first, steer: steer)
    #expect(took)
    #expect(words(events) == "Blue now.")
    #expect(events.filter { if case .done = $0 { true } else { false } } == [.done(.completed)])
    #expect(events.last == .done(.completed))
  }

  /// The uuids Sosia asked the CLI to drop with `cancel_async_message`.
  static func dropped(_ launches: Launches) -> [String] {
    (launches.fakes.first?.written ?? []).compactMap { frame in
      frame["request"]?["subtype"]?.string == "cancel_async_message" ? frame["request"]?["message_uuid"]?.string : nil
    }
  }

  @Test func aSteerStillUnreadAfterTheNextTurnEndsTheTurnAndIsDropped() async throws {
    let first = UUID()
    let steer = UUID()
    let launches = Self.steering(end: { FakeClaude.result(consumed: [first]) }) { fake in
      fake.emit(FakeClaude.result(consumed: []))
    }
    let (events, took) = await Self.steer(launches.brain(), first: first, steer: steer)
    #expect(took)
    #expect(events.last == .done(.completed))
    #expect(Self.dropped(launches) == [steer.uuidString.lowercased()])
  }

  @Test func aRefusalWithASteerUnreadEndsTheTurnAndDropsIt() async throws {
    let first = UUID()
    let steer = UUID()
    let launches = Self.steering {
      guard case .object(var result) = FakeClaude.result(consumed: [first]) else { return [:] }
      result["stop_reason"] = "refusal"
      return .object(result)
    }
    let (events, _) = await Self.steer(launches.brain(), first: first, steer: steer)
    #expect(events.last == .done(.refused))
    #expect(Self.dropped(launches) == [steer.uuidString.lowercased()])
  }

  @Test func aSteerTheCliNeverTakesUpEndsTheTurnAfterAWait() async throws {
    let first = UUID()
    let steer = UUID()
    let launches = Self.steering { FakeClaude.result(consumed: [first]) }
    let (events, _) = await Self.steer(
      launches.brain(steerWait: .milliseconds(200)), first: first, steer: steer)
    #expect(events.last == .done(.completed))
    #expect(Self.dropped(launches) == [steer.uuidString.lowercased()])
  }

  @Test func aCliThatDoesntSayWhatItReadEndsTheTurn() async throws {
    let launches = Self.steering { FakeClaude.result() }
    let (events, took) = await Self.steer(launches.brain(), first: UUID(), steer: UUID())
    #expect(took)
    #expect(events.last == .done(.completed))
  }

  @Test func thereIsNothingToSteerBetweenTurns() async throws {
    let launches = Launches { frame, fake in _ = FakeClaude.answersInitialize(frame, fake) }
    let brain = launches.brain()
    #expect(await brain.steer(TurnInput(text: "Make it blue")) == false)
    try await brain.prepare()
    #expect(await brain.steer(TurnInput(text: "Make it blue")) == false)
    #expect(launches.fakes.first?.written.contains(where: FakeClaude.isUserFrame) == false)
  }
}
