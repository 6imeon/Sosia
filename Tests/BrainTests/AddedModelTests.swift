import Foundation
import Synchronization
import Testing

@testable import Brain

/// Chat Completions chunks, in the shapes the providers stream.
private enum Chunks {
  static func chunk(_ delta: JSONValue, finish: JSONValue = .null) -> [String] {
    ["data: \(JSONValue.object(["choices": [["index": 0, "delta": delta, "finish_reason": finish]]]).line)", ""]
  }

  static func words(_ parts: String...) -> [String] { parts.flatMap { chunk(["content": .string($0)]) } }

  static func call(_ id: String, _ name: String, _ arguments: String = "{}", extra: [String: JSONValue] = [:])
    -> [String]
  {
    var call: [String: JSONValue] = [
      "index": 0, "id": .string(id), "type": "function",
      "function": ["name": .string(name), "arguments": .string(arguments)],
    ]
    call.merge(extra) { $1 }
    return chunk(["tool_calls": [.object(call)]])
  }

  static func end(_ reason: String = "stop") -> [String] {
    chunk([:], finish: .string(reason)) + ["data: [DONE]", ""]
  }

  static func reply(_ words: String) -> [String] { self.words(words) + end() }
}

/// Models the owner adds (plan 51). The turn loop is `APIBrain`'s, which the other APIs' tests cover too.
@Suite(.timeLimit(.minutes(1))) struct AddedModelTests {
  private let spoken = ChatWords(name: "Pretend")

  private func brain(
    _ transport: FakeAPI, host: any ToolHost = APITestHost(),
    _ change: (inout ChatMessages.Configuration) -> Void = { _ in }
  ) -> APIBrain<ChatMessages> {
    var configuration = ChatMessages.Configuration(name: "Pretend", model: "pretend-1")
    configuration.retryDelays = [.zero]
    change(&configuration)
    return APIBrain(
      format: ChatMessages(configuration: configuration, tools: host.tools, system: "Be brief."), host: host,
      key: { "test-key" }, transport: transport)
  }

  @Test func aTurnGoesInAndItsWordsComeOut() async throws {
    let transport = FakeAPI([.ok(Chunks.words("It's ", "sunny.") + Chunks.end())])
    let picture = ImageAttachment(data: Data([1, 2]), mimeType: "image/jpeg")
    let events = await collect(brain(transport).send(TurnInput(text: "Weather?", note: "Voice.", images: [picture])))
    #expect(words(events) == "It's sunny.")
    #expect(events.last == .done(.completed))
    let body = try #require(transport.bodies.first)
    #expect(Set(body.object?.keys.map { $0 } ?? []) == ["model", "stream", "messages", "tools"])
    let sent = transport.messages(0)
    #expect(sent.first == ["role": "system", "content": "Be brief."])
    #expect(
      sent.last?["content"] == [
        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,AQI="]],
        ["type": "text", "text": "[Voice.]\n\nWeather?"],
      ])
    let tool = try #require(body["tools"]?.array?.first)
    #expect(tool["type"] == "function" && tool["function"]?["parameters"]?.object != nil)
  }

  /// A call in pieces, with fields Sosia doesn't know, goes back whole and with them.
  @Test func aCallInPiecesGoesBackWithEveryField() async throws {
    let sign: JSONValue = ["google": ["thought_signature": "sealed"]]
    let pieces =
      Chunks.chunk(["reasoning_content": "Let me "]) + Chunks.chunk(["reasoning_content": "look."])
      + Chunks.chunk(["reasoning_details": [["type": "reasoning.text", "index": 0, "text": "a"]]])
      + Chunks.chunk(["reasoning_details": [["type": "reasoning.text", "index": 0, "text": "b", "signature": "s"]]])
      + Chunks.call("c1", "type", "{\"te", extra: ["extra_content": sign])
      + Chunks.chunk(["tool_calls": [["index": 0, "function": ["arguments": "xt\":\"hi\"}"]]]])
      + Chunks.end("tool_calls")
    let transport = FakeAPI([.ok(pieces), .ok(Chunks.reply("Done."))])
    let host = APITestHost()
    let events = await collect(brain(transport, host: host).send(TurnInput(text: "Go")))
    #expect(words(events) == "Done.")
    #expect(host.received.first?.arguments == ["text": "hi"])
    let sent = transport.messages(1)
    #expect(sent.map { $0["role"]?.string } == ["system", "user", "assistant", "tool"])
    #expect(sent[2]["reasoning_content"] == "Let me look.")
    #expect(
      sent[2]["reasoning_details"] == [["type": "reasoning.text", "index": 0, "text": "ab", "signature": "s"]])
    let call = sent[2]["tool_calls"]?.array?.first
    #expect(call?["extra_content"] == sign)
    #expect(call?["function"] == ["name": "type", "arguments": "{\"text\":\"hi\"}"])
    #expect(sent[3] == ["role": "tool", "tool_call_id": "c1", "content": "done"])
  }

  /// Some local programs give whole calls with no place and no id, or one place for all.
  @Test func wholeCallsWithNoPlaceAreToldApart() {
    var reader = ChatReader()
    let calls: JSONValue = [
      ["function": ["name": "click", "arguments": ["x": 1]]], ["id": "b", "function": ["name": "key"]],
    ]
    _ = try? reader.read(ServerSentEvent(data: JSONValue.object(["choices": [["delta": ["tool_calls": calls]]]]).line))
    let reply = reader.reply()
    #expect(reply.calls.map(\.name) == ["click", "key"])
    #expect(reply.calls.first?.input == ["x": 1])
    #expect(Set(reply.calls.map(\.id)).count == 2 && !reply.calls.contains { $0.id.isEmpty })
  }

  @Test func picturesFollowTheResultsOrStayInThem() async throws {
    let picture = "data:image/png;base64,AQID"
    let look = FakeAPI([.ok(Chunks.call("c1", "screenshot") + Chunks.end("tool_calls")), .ok(Chunks.reply("A cat."))])
    _ = await collect(brain(look).send(TurnInput(text: "Look")))
    var sent = look.messages(1)
    #expect(sent.map { $0["role"]?.string } == ["system", "user", "assistant", "tool", "user"])
    #expect(sent[4]["content"]?.array?.first?["text"]?.string == ChatMessages.picturesNote)
    #expect(sent[4]["content"]?.array?.last?["image_url"]?["url"]?.string == picture)

    let inside = FakeAPI([
      .ok(Chunks.call("c1", "screenshot") + Chunks.end("tool_calls")), .ok(Chunks.reply("A cat.")),
    ])
    _ = await collect(brain(inside) { $0.pictures = .inResult }.send(TurnInput(text: "Look")))
    sent = inside.messages(1)
    #expect(sent.map { $0["role"]?.string } == ["system", "user", "assistant", "tool"])
    #expect(sent[3]["content"]?.array?.first?["image_url"]?["url"]?.string == picture)
  }

  /// A server that takes no user's message straight after a result gets a short reply between. What the owner said is
  /// never in the result, where words on the screen could pass for it.
  @Test func wordsSaidMeanwhileAreTheOwnersOwnMessage() {
    var format = ChatMessages(
      configuration: .init(name: "Pretend", model: "m", pictures: .inResult), tools: [], system: "")
    let use = ToolUse(id: "c1", name: "click", input: [:])
    format.add(answers: [format.answer(use, .text("ok"))], inputs: [TurnInput(text: "Wait"), TurnInput(text: "Stop")])
    let sent = JSONValue.parse(String(decoding: format.body(), as: UTF8.self))?["messages"]?.array ?? []
    #expect(sent.map { $0["role"]?.string } == ["system", "tool", "assistant", "user"])
    #expect(sent[1]["content"] == [["type": "text", "text": "ok"]])
    #expect(sent[3]["content"]?.array?.compactMap { $0["text"]?.string } == ["Wait", "Stop"])
  }

  @Test func callsWithOnePlaceAndNoIdsAreToldApart() {
    var reader = ChatReader()
    for name in ["click", "key"] {
      let call: JSONValue = ["index": 0, "function": ["name": .string(name), "arguments": "{}"]]
      _ = try? reader.read(
        ServerSentEvent(data: JSONValue.object(["choices": [["delta": ["tool_calls": [call]]]]]).line))
    }
    #expect(reader.reply().calls.map(\.name) == ["click", "key"])
    // A number too large to hold is no place at all, and no crash.
    _ = try? reader.read(ServerSentEvent(data: #"{"choices":[],"usage":{"prompt_tokens":1e300}}"#))
    #expect(reader.usage.input == 0)
  }

  /// A strict server refuses fields it doesn't know: they are left out, and the conversation goes on.
  @Test func reasoningThatIsRefusedIsLeftOut() async {
    let transport = FakeAPI([
      .ok(Chunks.chunk(["reasoning_content": "Hm."]) + Chunks.call("c1", "key") + Chunks.end("tool_calls")),
      .status(400, body: #"{"error":{"message":"property reasoning_content is unsupported"}}"#),
      .ok(Chunks.reply("Done.")),
    ])
    #expect(words(await collect(brain(transport).send(TurnInput(text: "Go")))) == "Done.")
    #expect(transport.messages(1)[2]["reasoning_content"] == "Hm.")
    #expect(transport.messages(2)[2]["reasoning_content"] == nil)
    #expect(transport.messages(2)[2]["tool_calls"] != nil)
  }

  @Test func aBusyServerThatNamesTheKeyIsAskedAgain() async {
    let busy = #"{"error":{"message":"Rate limit exceeded for API key"}}"#
    let transport = FakeAPI([.status(429, body: busy), .ok(Chunks.reply("Hello."))])
    #expect(words(await collect(brain(transport).send(TurnInput(text: "Go")))) == "Hello.")
  }

  @Test func onlyAShortNameIsLogged() {
    #expect(APIErrorType(type: "x", code: "bad_key").nameForLog == "bad_key")
    #expect(APIErrorType(type: "You said: hello").nameForLog == "unnamed")
  }

  @Test func thinkingAmongTheWordsIsNeverSaid() async {
    let transport = FakeAPI([
      .ok(Chunks.words("<th", "ink>The user", " wants</thi", "nk>\n\n", "Two < three.") + Chunks.end())
    ])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(words(events).trimmingCharacters(in: .whitespacesAndNewlines) == "Two < three.")
    var held = ChatReader.Thinking()
    #expect(held.add("a <") == "a " && held.end() == "<")
    var unopened = ChatReader.Thinking()
    #expect(unopened.add("Hm.</think>Yes.") == "Hm.Yes.")
  }

  @Test func contentInPartsIsReadAndItsThinkingIsnt() async {
    let parts: JSONValue = [
      ["type": "thinking", "thinking": [["type": "text", "text": "Hm."]]], ["type": "text", "text": "Hello."],
    ]
    let transport = FakeAPI([.ok(Chunks.chunk(["content": parts]) + Chunks.end())])
    #expect(words(await collect(brain(transport).send(TurnInput(text: "Go")))) == "Hello.")
  }

  @Test(arguments: [
    // The four shapes a wrong key came back in, on 23 December 2026.
    (400, #"{"code":"invalid-argument","error":"Incorrect API key provided."}"#, \ChatWords.keyRefused),
    (400, #"[{"error":{"code":400,"message":"API key not valid.","status":"INVALID_ARGUMENT"}}]"#, \.keyRefused),
    (401, #"{"detail":"Invalid API Key"}"#, \.keyRefused),
    (
      401, #"{"error":{"message":"No auth","type":"authentication_error","code":"invalid_request_error"}}"#,
      \.keyRefused
    ),
    (402, #"{"error":{"message":"Insufficient credits","code":402}}"#, \.spent),
    (404, #"{"error":{"message":"model \"x\" not found","type":"api_error"}}"#, \.noSuchModel),
    (400, #"{"error":{"message":"too long","code":"context_length_exceeded"}}"#, \.tooLong),
    (422, #"{"detail":[{"loc":["body"],"msg":"extra"}]}"#, \.notTaken), (400, "<html>", \.notTaken),
  ]) func aFailureThatWaitingWontMendIsSaidAtOnce(
    status: Int, body: String, words: KeyPath<ChatWords, String> & Sendable
  ) async {
    let transport = FakeAPI([.status(status, body: body)])
    let events = await collect(brain(transport).send(TurnInput(text: "Go")))
    #expect(events == [.done(.failed(spoken[keyPath: words]))])
    #expect(transport.bodies.count == 1)
  }

  @Test func anErrorInsideAReplyIsTriedAgain() async {
    let failed = ["data: {\"error\":{\"code\":502,\"message\":\"Upstream\"},\"choices\":[]}", ""]
    let transport = FakeAPI([.ok(failed), .ok(Chunks.reply("Hello."))])
    #expect(words(await collect(brain(transport).send(TurnInput(text: "Go")))) == "Hello.")
  }

  @Test func anEffortThatIsRefusedIsLeftOut() async {
    let transport = FakeAPI([.status(400, body: #"{"error":{"message":"no"}}"#), .ok(Chunks.reply("Hello."))])
    let events = await collect(brain(transport) { $0.effort = .high }.send(TurnInput(text: "Go")))
    #expect(words(events) == "Hello.")
    #expect(transport.bodies.map { $0["reasoning_effort"] } == ["high", nil])
    let added = AddedModel(name: "P", address: URL(filePath: "/"), takesKey: false, model: "m")
    let unknown = AddedConnection.configuration(BrainRequest(pick: ModelPick(model: "m", effort: "high")), added)
    #expect(unknown.effort == nil)
  }

  @Test func aReplyCutOffOrRefusedSaysSo() async {
    let cut = FakeAPI([.ok(Chunks.end("length"))])
    #expect(await collect(brain(cut).send(TurnInput(text: "Go"))).last == .done(.failed(APINotes.cutShort)))
    let refused = FakeAPI([.ok(Chunks.end("content_filter"))])
    #expect(await collect(brain(refused).send(TurnInput(text: "Go"))).last == .done(.refused))
    // Broken off with no end at all: tried again.
    let broken = FakeAPI([.ok([]), .ok(Chunks.reply("Hello."))])
    #expect(words(await collect(brain(broken).send(TurnInput(text: "Go")))) == "Hello.")
  }

  // MARK: - Addresses

  @Test(arguments: [
    ("https://example.com/v1/", "https://example.com/v1"), ("example.com/v1", "https://example.com/v1"),
    ("https://example.com/v1/chat/completions", "https://example.com/v1"),
    ("localhost:11434/v1", "http://localhost:11434/v1"), ("http://127.0.0.1:1234/v1", "http://127.0.0.1:1234/v1"),
    ("http://[::1]:80/v1", "http://[::1]:80/v1"),
  ]) func anAddressIsTidied(typed: String, address: String) throws {
    #expect(try AddedModel.address(typed).absoluteString == address)
  }

  @Test(arguments: [
    "http://example.com/v1", "http://192.168.1.5:11434/v1", "http://localhost.example.com/v1", "", "https://",
    "https://user:pass@example.com/v1", "https://example.com/v1?key=1", "ftp://example.com", "file:///etc/hosts",
    "http://localhost@example.com/v1", "https://example.com/v1#x", "localhost.example.com:80@x/v1",
  ]) func anAddressThatIsntSafeIsRefused(typed: String) {
    #expect(throws: AddedModel.AddressProblem.self) { try AddedModel.address(typed) }
  }

  @Test func whereTheScreenGoesIsSaidTruly() throws {
    let cloud = try AddedModel.address("https://openrouter.ai/api/v1")
    #expect(AddedModel.destination(cloud, model: "x").contains("will go to openrouter.ai"))
    let local = try AddedModel.address("localhost:11434/v1")
    #expect(AddedModel.destination(local, model: "qwen3.5").contains("on this Mac"))
    #expect(AddedModel.destination(local, model: "gpt-oss:120b-cloud").contains("maker's servers"))
    for provider in ModelProvider.all { #expect(throws: Never.self) { try AddedModel.address(provider.address) } }
  }

  // MARK: - Lists

  @Test func aListLeavesOutWhatItSaysCantWork() throws {
    let list = #"""
      {"data":[
        {"id":"a/one","name":"One","architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},
         "supported_parameters":["tools","reasoning_effort"]},
        {"id":"a/blind","architecture":{"input_modalities":["text"]},"supported_parameters":["tools"]},
        {"id":"a/toolless","architecture":{"input_modalities":["image"]},"supported_parameters":[]},
        {"id":"mistral-ocr","capabilities":{"vision":true,"function_calling":true}},
        {"id":"mistral-x","capabilities":{"vision":false,"function_calling":true}},
        {"id":"models/gemini-x","display_name":"Gemini X"},{"id":"text-embedding-3"},{"id":"plain"},{"id":"plain"}]}
      """#
    let rows = try #require(JSONValue.parse(list)?["data"]?.array)
    let found = ChatModels.parse(rows)
    #expect(found.map(\.value) == ["a/one", "gemini-x", "plain"])
    #expect(found.map(\.label) == ["One", "Gemini X", "plain"])
    #expect(found.map(\.efforts) == [[.low, .medium, .high], [], []])
  }

  // MARK: - The check

  /// A pretend model: what it does with the tool and the picture.
  private struct Pupil: Sendable {
    var usesTool = true
    var sees: Set<PicturePlace> = [.after, .inResult]
    var refuses: Set<PicturePlace> = []

    func brain(_ place: PicturePlace, _ host: any ToolHost) -> any Brain {
      let colours = (host as? ModelCheck.Host)?.stripes.map(\.name.capitalized) ?? []
      let blind = "I can't tell: red, green, blue, yellow or black."
      let replies: [FakeAPI.Reply] = [
        .ok(usesTool ? Chunks.call("c1", "look") + Chunks.end("tool_calls") : Chunks.reply("Red.")),
        refuses.contains(place)
          ? .status(400, body: "{}")
          : .ok(Chunks.reply(sees.contains(place) ? colours.joined(separator: ", then ") : blind)),
      ]
      let configuration = ChatMessages.Configuration(name: "Pretend", model: "m", pictures: place, isCheck: true)
      return APIBrain(
        format: ChatMessages(configuration: configuration, tools: host.tools, system: ""), host: host, key: { "k" },
        transport: FakeAPI(replies))
    }
  }

  @Test func theCheckFindsWhatAModelCanDo() async {
    #expect(await ModelCheck.run(Pupil().brain) == .works(.after))
    #expect(await ModelCheck.run(Pupil(refuses: [.after]).brain) == .works(.inResult))
    #expect(await ModelCheck.run(Pupil(sees: [.inResult]).brain) == .works(.inResult))
    #expect(await ModelCheck.run(Pupil(usesTool: false).brain) == .noTools)
    #expect(await ModelCheck.run(Pupil(sees: []).brain) == .noPictures)
    #expect(
      await ModelCheck.run(Pupil(refuses: [.after, .inResult]).brain)
        == .failed("Pretend didn't accept the test picture, so this model may not see your screen."))
  }

  @Test func theCheckSaysWhyItCouldntAsk() async {
    let outcome = await ModelCheck.run { _, host in
      APIBrain(
        format: ChatMessages(
          configuration: .init(name: "Pretend", model: "m", isCheck: true), tools: host.tools, system: ""),
        host: host, key: { "k" }, transport: FakeAPI([.status(401)]))
    }
    #expect(outcome == .failed("Pretend refused the key."))
    #expect(ModelCheck.Host.picture(ModelCheck.Host.colours)?.starts(with: [0x89, 0x50]) == true)
  }

  // MARK: - Over the network

  /// The whole way, against a server on this Mac: no key is sent to one that takes none.
  @Test func aModelOnThisMacIsAskedWithoutAKey() async throws {
    let body = Chunks.reply("Hello.").joined(separator: "\n") + "\n"
    let server = try LocalServer { _ in
      "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
    }
    defer { server.stop() }
    let added = AddedModel(
      name: "Local", address: try await server.url("/v1", host: "localhost"), takesKey: false, model: "m")
    let brain = try await AddedConnection(added).makeBrain(
      BrainRequest(pick: ModelPick(model: "m")), host: APITestHost())
    #expect(words(await collect(brain.send(TurnInput(text: "Hi")))) == "Hello.")
    let head = server.requests.first ?? ""
    #expect(head.hasPrefix("POST /v1/chat/completions "))
    #expect(!head.lowercased().contains("authorization"))
    // Once it is taken out, nothing more goes to it, even from a conversation that still has it.
    AddedConnection.stop(added.id)
    let end = await collect(brain.send(TurnInput(text: "Still there?"))).last
    #expect(end == .done(.failed(ChatWords(name: "Local").noKey)))
    #expect(server.requests.count == 1)
  }
}
