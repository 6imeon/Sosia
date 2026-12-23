import Foundation
import Network
import Synchronization
import Testing

@testable import Brain

/// The Responses API's events, in the shapes of OpenAI's API description.
private enum Events {
  static func event(_ type: String, _ data: [String: JSONValue]) -> [String] {
    var data = data
    data["type"] = .string(type)
    return ["event: \(type)", "data: \(JSONValue.object(data).line)", ""]
  }

  static func words(_ place: Int, _ parts: [String], phase: String = "final_answer") -> [String] {
    let id = "msg_\(place)"
    var lines = parts.flatMap {
      event(
        "response.output_text.delta",
        ["item_id": .string(id), "output_index": .number(Double(place)), "delta": .string($0)])
    }
    lines += item(
      place,
      [
        "id": .string(id), "type": "message", "role": "assistant", "status": "completed", "phase": .string(phase),
        "content": [["type": "output_text", "text": .string(parts.joined()), "annotations": [], "logprobs": []]],
      ])
    return lines
  }

  static func item(_ place: Int, _ item: JSONValue) -> [String] {
    event("response.output_item.done", ["output_index": .number(Double(place)), "item": item])
  }

  static func reasoning(_ place: Int) -> JSONValue {
    ["id": .string("rs_\(place)"), "type": "reasoning", "summary": [], "encrypted_content": "sealed"]
  }

  static func call(_ place: Int, _ id: String, _ name: String, _ arguments: String = "{}") -> [String] {
    item(
      place,
      [
        "id": .string("fc_\(id)"), "type": "function_call", "call_id": .string(id), "name": .string(name),
        "arguments": .string(arguments), "status": "completed",
      ])
  }

  static func completed() -> [String] {
    event(
      "response.completed",
      [
        "response": [
          "status": "completed",
          "usage": ["input_tokens": 20, "input_tokens_details": ["cached_tokens": 12], "output_tokens": 3],
        ]
      ])
  }

  static func incomplete(_ reason: String) -> [String] {
    event("response.incomplete", ["response": ["incomplete_details": ["reason": .string(reason)]]])
  }

  static func reply(_ text: String) -> [String] { words(0, [text]) + completed() }
}

/// OpenAI with an API key (plan 49). The turn loop is `APIBrain`'s, which Claude's tests cover too.
@Suite(.timeLimit(.minutes(1))) struct ResponsesTests {
  private func brain(
    _ transport: FakeAPI, host: APITestHost = APITestHost(),
    _ change: (inout Responses.Configuration) -> Void = { _ in }
  ) -> APIBrain<Responses> {
    // A name of its own, so what one test learns about a model doesn't reach another.
    var configuration = Responses.Configuration(model: "gpt-test-\(UUID().uuidString)", effort: .low)
    configuration.retryDelays = [.zero, .zero]
    change(&configuration)
    return APIBrain(
      format: Responses(configuration: configuration, tools: host.tools, system: "Be brief."), host: host,
      key: { "test-key" }, transport: transport)
  }

  private func input(_ transport: FakeAPI, _ index: Int) -> [JSONValue] {
    let bodies = transport.bodies
    return bodies.indices.contains(index) ? bodies[index]["input"]?.array ?? [] : []
  }

  private func text(_ item: JSONValue?) -> String? { item?["content"]?.array?.last?["text"]?.string }

  @Test func aTurnGoesInAndItsWordsComeOut() async throws {
    let transport = FakeAPI([
      .ok(
        Events.words(0, ["Let me ", "look."], phase: "commentary") + Events.words(1, ["It's ", "sunny."])
          + Events.completed())
    ])
    let picture = ImageAttachment(data: Data([1, 2]), mimeType: "image/jpeg")
    let events = await collect(
      brain(transport).send(TurnInput(text: "Weather?", note: "Voice.", images: [picture])))
    #expect(words(events) == "Let me look. It's sunny.")
    #expect(events.last == .done(.completed))
    #expect(transport.keys == ["test-key"])
    let body = try #require(transport.bodies.first)
    #expect(body["store"] == false && body["stream"] == true)
    #expect(body["reasoning"] == ["effort": "low"])
    #expect(body["service_tier"] == "default" && body["instructions"] == nil)
    let sent = input(transport, 0)
    #expect(sent.first?["role"] == "developer" && text(sent.first) == "Be brief.")
    #expect(
      sent.last?["content"]?.array?.first == [
        "type": "input_image", "detail": "auto", "image_url": "data:image/jpeg;base64,AQI=",
      ])
    #expect(text(sent.last) == "[Voice.]\n\nWeather?")
    let tool = try #require(body["tools"]?.array?.first)
    #expect(tool["type"] == "function" && tool["strict"] == false && tool["parameters"]?.object != nil)
  }

  @Test func everyItemGoesBackAsItCame() async throws {
    let transport = FakeAPI([
      .ok(
        Events.item(0, Events.reasoning(0)) + Events.call(1, "c1", "ui_snapshot") + Events.completed()),
      .ok(Events.reply("Noon.")), .ok(Events.reply("Yes.")),
    ])
    let brain = brain(transport)
    let events = await collect(brain.send(TurnInput(text: "Time?")))
    #expect(words(events) == "Noon.")
    #expect(events.contains(.toolFinished(id: "c1", ok: true)))
    _ = await collect(brain.send(TurnInput(text: "Sure?")))
    let last = input(transport, 2)
    #expect(
      last.map { $0["type"]?.string } == [
        "message", "message", "reasoning", "function_call", "function_call_output", "message", "message",
      ])
    #expect(last[2] == Events.reasoning(0))
    #expect(last[4]["call_id"] == "c1")
    #expect(last[5]["phase"] == "final_answer")
    // What went before is never changed.
    #expect(Array(last.prefix(5)) == input(transport, 1))
  }

  @Test func aFailedStepIsSaidAndTheRestIsSkipped() async throws {
    let transport = FakeAPI([
      .ok(
        Events.call(0, "c1", "nothing_like_it") + Events.call(1, "c2", "ui_snapshot") + Events.completed()),
      .ok(Events.call(0, "c3", "ui_snapshot", "{broken") + Events.completed()), .ok(Events.reply("Sorry.")),
    ])
    let host = APITestHost()
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Go")))
    #expect(events.last == .done(.completed))
    #expect(host.received.isEmpty)
    func output(_ item: JSONValue) -> [String] { item["output"]?.array?.compactMap { $0["text"]?.string } ?? [] }
    let answers = input(transport, 1).suffix(2).map(output)
    #expect(answers[0] == ["This call failed.", "There is no tool called nothing_like_it."])
    #expect(answers[1].first?.hasPrefix("skipped") == true)
    #expect(input(transport, 2).last.map(output) == ["This call failed.", APINotes.invalidInput])
  }

  @Test func aReplyCutShortKeepsNoLooseThinking() async throws {
    let transport = FakeAPI([
      .ok(
        Events.words(0, ["So"]) + Events.item(1, Events.reasoning(1)) + Events.incomplete("max_output_tokens")),
      .ok(Events.reply("Fine.")),
    ])
    let brain = brain(transport)
    #expect(await collect(brain.send(TurnInput(text: "Go"))).last == .done(.completed))
    _ = await collect(brain.send(TurnInput(text: "And?")))
    #expect(input(transport, 1).map { $0["type"]?.string } == ["message", "message", "message", "message"])
  }

  @Test func aRefusalEndsAsRefused() async {
    let said = Events.event("response.refusal.delta", ["item_id": "m", "output_index": 0, "delta": "I can't."])
    for lines in [said + Events.completed(), Events.incomplete("content_filter")] {
      let events = await collect(brain(FakeAPI([.ok(lines)])).send(TurnInput(text: "Go")))
      #expect(events == [.done(.refused)])
    }
    let policy = FakeAPI([.status(400, body: #"{"error":{"type":"invalid_request_error","code":"bio_policy"}}"#)])
    #expect(await collect(brain(policy).send(TurnInput(text: "Go"))).last == .done(.refused))
  }

  @Test(arguments: [
    (401, "invalid_api_key", ResponsesWords.keyRefused), (403, "none", ResponsesWords.notAllowed),
    (404, "model_not_found", ResponsesWords.noSuchModel), (429, "insufficient_quota", ResponsesWords.spent),
    (429, "project_spend_limit_exceeded", ResponsesWords.spent), (400, "none", ResponsesWords.notTaken),
    (400, "invalid_prompt", ResponsesWords.notTaken),
  ]) func aFailureThatWaitingWontMendIsSaidAtOnce(status: Int, code: String, words: String) async {
    let body = #"{"error":{"message":"Something private.","type":"x","code":"\#(code)","param":null}}"#
    let transport = FakeAPI([.status(status, body: body)])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events == [.done(.failed(words))])
    #expect(transport.bodies.count == 1)
  }

  @Test func aBusyModelIsAskedAgainUnlessItSaysNotTo() async {
    let busy = #"{"error":{"type":"service_unavailable_error","code":"server_is_overloaded"}}"#
    let failed = Events.event("response.failed", ["response": ["error": ["code": "server_error", "message": "x"]]])
    let transport = FakeAPI([.status(503, body: busy), .ok(failed), .ok(Events.reply("Hello."))])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events.filter { if case .retrying = $0 { true } else { false } }.count == 2)
    #expect(words(events) == "Hello.")
    let told = FakeAPI([.status(503, shouldRetry: false, body: busy)])
    #expect(
      await collect(brain(told).send(TurnInput(text: "Go"))) == [.done(.failed(ResponsesWords.busy))])
  }

  /// An `error` event has its fields at the top, and isn't asked again once words were said.
  @Test func anErrorAfterWordsIsNotAskedAgain() async {
    let transport = FakeAPI([
      .ok(Events.words(0, ["One"]) + Events.event("error", ["code": "server_error", "message": "x", "param": nil]))
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events == [.words("One"), .done(.failed(ResponsesWords.busy))])
  }

  @Test func aStreamThatJustStopsWasCutOff() async {
    let transport = FakeAPI([.ok(Events.words(0, ["One"]))])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events.last == .done(.failed(ResponsesWords.lost)))
  }

  /// What was blocked can be a picture in a tool's answer. Sent again, it would block every later turn.
  @Test func whatWasBlockedIsNotSentAgain() async {
    let blocked = #"{"error":{"type":"invalid_request_error","code":"image_content_policy_violation"}}"#
    for reply in [FakeAPI.Reply.status(400, body: blocked), .ok(Events.incomplete("content_filter"))] {
      let transport = FakeAPI([
        .ok(Events.call(0, "c1", "screenshot") + Events.completed()), reply, .ok(Events.reply("Noon.")),
      ])
      let brain = brain(transport)
      #expect(await collect(brain.send(TurnInput(text: "Look"))).last == .done(.refused))
      let events = await collect(brain.send(TurnInput(text: "Time?", recap: "You: Look")))
      #expect(events.last == .done(.completed))
      #expect(input(transport, 2).count == 2)
      #expect(text(input(transport, 2).last)?.contains("You: Look") == true)
    }
  }

  @Test func aReplyThatIsAllThinkingSaysSo() async {
    let transport = FakeAPI([
      .ok(Events.item(0, Events.reasoning(0)) + Events.incomplete("max_output_tokens")), .ok(Events.reply("Fine.")),
    ])
    let brain = brain(transport)
    #expect(await collect(brain.send(TurnInput(text: "Go"))) == [.done(.failed(APINotes.cutShort))])
    #expect(await collect(brain.send(TurnInput(text: "Again"))).last == .done(.completed))
    #expect(!input(transport, 1).contains { $0["type"] == "reasoning" })
  }

  /// The API may never finish a message it cut off, and the last event has it.
  @Test func wordsFromAnUnfinishedMessageAreKept() {
    let half: JSONValue = [
      "id": "m", "type": "message", "role": "assistant", "status": "incomplete",
      "content": [["type": "output_text", "text": "Half", "annotations": []]],
    ]
    var parser = ServerSentEventParser()
    var reader = ResponsesReader()
    let lines =
      Events.event("response.output_text.delta", ["item_id": "m", "delta": "Half"])
      + Events.event(
        "response.incomplete",
        ["response": ["incomplete_details": ["reason": "max_output_tokens"], "output": .array([half])]])
    for line in lines { if let event = parser.add(line) { _ = try? reader.read(event) } }
    #expect(reader.reply() == APIReply(content: [half], calls: [], invalid: [], stop: .finished))
  }

  /// One effort refused says nothing of the others.
  @Test func anotherEffortIsStillTried() async {
    let model = "gpt-test-\(UUID().uuidString)"
    let refusal = #"{"error":{"type":"invalid_request_error","param":"reasoning.effort"}}"#
    let first = FakeAPI([.status(400, body: refusal), .ok(Events.reply("Hello."))])
    _ = await collect(brain(first) { ($0.model, $0.effort) = (model, .max) }.send(TurnInput(text: "Go")))
    let second = FakeAPI([.ok(Events.reply("Hello."))])
    _ = await collect(brain(second) { $0.model = model }.send(TurnInput(text: "Go")))
    #expect(first.bodies.last?["reasoning"] == nil && second.bodies.first?["reasoning"] == ["effort": "low"])
  }

  /// Fast mode or effort that a model doesn't take is left out, and Settings can say so.
  @Test func aPartTheModelRefusesIsLeftOut() async {
    func refusal(_ param: String) -> FakeAPI.Reply {
      .status(400, body: #"{"error":{"type":"invalid_request_error","code":null,"param":"\#(param)"}}"#)
    }
    let model = "gpt-test-\(UUID().uuidString)"
    let transport = FakeAPI([refusal("service_tier"), refusal("reasoning.effort"), .ok(Events.reply("Hello."))])
    let events = await collect(
      brain(transport) {
        $0.model = model
        $0.fast = true
      }.send(TurnInput(text: "Go")))
    #expect(events.last == .done(.completed))
    #expect(transport.bodies.map { $0["service_tier"] } == ["fast", nil, nil])
    #expect(transport.bodies.map { $0["reasoning"] == nil } == [false, false, true])
    #expect(OpenAIConnection().fastRefused(model))
    #expect(!OpenAIConnection().fastRefused("gpt-other"))
  }

  @Test func aConversationThatGotTooLongStartsAfresh() async throws {
    let transport = FakeAPI([
      .ok(Events.reply("One.")),
      .status(
        400, body: #"{"error":{"type":"invalid_request_error","code":"context_length_exceeded","param":"input"}}"#),
      .ok(Events.reply("Hello.")),
    ])
    let brain = brain(transport)
    _ = await collect(brain.send(TurnInput(text: "First")))
    #expect(await collect(brain.send(TurnInput(text: "Second"))) == [.done(.failed(ResponsesWords.tooLong))])
    #expect(await collect(brain.send(TurnInput(text: "Third", recap: "You: First"))).last == .done(.completed))
    let sent = input(transport, 2)
    #expect(sent.count == 2)
    #expect(text(sent.last)?.contains("You: First") == true)
  }

  @Test func aSteerGoesAfterTheToolsAnswer() async {
    let transport = FakeAPI([
      .ok(Events.call(0, "c1", "ui_snapshot") + Events.completed()), .ok(Events.reply("Noon, in French.")),
    ])
    // The tool runs until the words are in.
    let steered = AsyncStream<Void>.makeStream()
    let host = APITestHost { _ in
      for await _ in steered.stream { break }
      return .text("done")
    }
    let brain = brain(transport, host: host)
    for await event in brain.send(TurnInput(text: "Time?")) {
      guard case .toolStarted = event else { continue }
      #expect(await brain.steer(TurnInput(text: "In French")))
      steered.continuation.yield()
    }
    #expect(input(transport, 1).suffix(2).map { $0["type"]?.string } == ["function_call_output", "message"])
    #expect(text(input(transport, 1).last) == "In French")
  }

  @Test func researchGetsWebSearchAndItsOwnLimit() async throws {
    let request = BrainRequest(pick: OpenAIConnection().standard, purpose: .research)
    let configuration = OpenAIConnection.configuration(request)
    #expect(configuration.webSearch && configuration.rounds == BrainPurpose.researchTurns)
    let transport = FakeAPI([.ok(Events.reply("Found."))])
    _ = await collect(brain(transport) { $0.webSearch = true }.send(TurnInput(text: "Find")))
    #expect(transport.bodies.first?["tools"]?.array?.last == ["type": "web_search"])
    let talk = OpenAIConnection.configuration(BrainRequest(pick: OpenAIConnection().standard))
    #expect(!talk.webSearch)
  }

  /// A redirect would take the key and the screen to another address.
  @Test func aRedirectIsNotFollowed() async throws {
    let server = try RedirectingServer()
    defer { server.stop() }
    let url = try await server.url()
    let transport = URLSessionTransport(url: url, headers: [:]) { ("authorization", "Bearer \($0)") }
    #expect(try await transport.post(Data("{}".utf8), key: "k").status == 307)
    #expect(try await URLSessionTransport.get(url, headers: [:]).status == 307)
    #expect(server.requests == 2)
  }

  // MARK: - Models

  @Test func theKeysModelsAreJudgedByName() async throws {
    let ids = [
      "gpt-6-luna", "gpt-6.3-astra", "gpt-5.4-mini", "gpt-5.4-mini-2026-03-17", "gpt-4o", "gpt-4.1", "gpt-image-2",
      "gpt-realtime", "gpt-6-sol", "gpt-5.4-pro", "text-embedding-3", "o3", "gpt-7-nova", "gpt-6-luna", "gpt-6.x-sol",
      "gpt-6.2-cyber", "gpt-6.3-astra-healthcare",
    ]
    let rows = JSONValue.array(ids.map { ["id": .string($0), "object": "model"] })
    let connection = OpenAIConnection { url, key in
      #expect(url.absoluteString == "https://api.openai.com/v1/models" && key == "k")
      return (200, Data(JSONValue.object(["data": rows]).line.utf8))
    }
    let models = try #require(try await connection.models(key: "k"))
    #expect(models.map(\.value) == ["gpt-7-nova", "gpt-6.3-astra", "gpt-6-luna", "gpt-6-sol", "gpt-5.4-mini"])
    #expect(models.map(\.label) == ["GPT-7 Nova", "GPT-6.3 Astra", "GPT-6 Luna", "GPT-6 Sol", "GPT-5.4 Mini"])
    #expect(models[0].efforts.contains(.max) && !models[4].efforts.contains(.max))
    let refused = OpenAIConnection { _, _ in (401, Data()) }
    await #expect(throws: ModelListFailure(status: 401)) { try await refused.models(key: "k") }
  }
}

/// A server on this Mac that sends every request on to another path of its own.
private final class RedirectingServer: Sendable {
  private let listener: NWListener
  private let count = Mutex(0)
  private let ready = AsyncStream<UInt16>.makeStream()

  var requests: Int { count.withLock { $0 } }

  init() throws {
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    listener = try NWListener(using: parameters)
    listener.stateUpdateHandler = { [listener, ready] state in
      if case .ready = state, let port = listener.port { ready.continuation.yield(port.rawValue) }
    }
    listener.newConnectionHandler = { [weak self] connection in
      connection.start(queue: .global())
      connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] _, _, _, _ in
        self?.count.withLock { $0 += 1 }
        let reply =
          "HTTP/1.1 307 Temporary Redirect\r\nLocation: /elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
      }
    }
    listener.start(queue: .global())
  }

  func url() async throws -> URL {
    for await port in ready.stream { return try #require(URL(string: "http://127.0.0.1:\(port)/first")) }
    throw URLError(.cannotConnectToHost)
  }

  func stop() { listener.cancel() }
}

/// A few small turns with the owner's OpenAI key, which they pay for. Runs only by hand, and never yet:
///   SOSIA_LIVE_OPENAI_KEY=… swift test --filter ResponsesLive
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE_OPENAI_KEY"]?.isEmpty == false),
  .timeLimit(.minutes(3)), .serialized) struct ResponsesLive
{
  private let key = ProcessInfo.processInfo.environment["SOSIA_LIVE_OPENAI_KEY"] ?? ""

  @Test func itListsItsModelsLooksAnswersAndRemembers() async throws {
    let connection = OpenAIConnection()
    let models = try await connection.models(key: key) ?? []
    #expect(models.contains { $0.value == connection.standard.model })
    let request = BrainRequest(pick: connection.standard, key: { [key] in key })
    let brain = try await connection.makeBrain(request, host: LiveGate.RedScreen())
    let look = await collect(brain.send(TurnInput(text: "Take a screenshot. What colour fills it?")))
    #expect(words(look).lowercased().contains("red"))
    let again = await collect(brain.send(TurnInput(text: "Which colour was that? One word.")))
    #expect(words(again).lowercased().contains("red"))
    await brain.shutdown()
  }
}
