import Foundation
import Testing

@testable import Brain

struct ServerSentEventTests {
  private func parse(_ lines: [String]) -> [ServerSentEvent] {
    var parser = ServerSentEventParser()
    var events = lines.compactMap { parser.add($0) }
    if let last = parser.finish() { events.append(last) }
    return events
  }

  @Test func aBlankLineEndsEachEvent() {
    let events = parse(["event: ping", "data: {\"type\":\"ping\"}", "", "event: message_stop", "data: {}", ""])
    #expect(events == [.init(name: "ping", data: "{\"type\":\"ping\"}"), .init(name: "message_stop", data: "{}")])
  }

  @Test func severalDataLinesJoinWithLineEnds() {
    #expect(parse(["data: one", "data: two", ""]) == [.init(name: nil, data: "one\ntwo")])
  }

  @Test func commentsAndUnknownFieldsAreIgnored() {
    #expect(parse([": keep-alive", "id: 3", "retry: 10", "data:x", ""]) == [.init(name: nil, data: "x")])
  }

  @Test func onlyOneSpaceAfterTheColonIsDropped() {
    #expect(parse(["data:  two spaces", ""]) == [.init(name: nil, data: " two spaces")])
  }

  @Test func theLastEventCountsWithoutItsBlankLine() {
    #expect(parse(["event: message_stop", "data: {}"]) == [.init(name: "message_stop", data: "{}")])
  }

  @Test func anEventWithNoDataIsNotSent() {
    #expect(parse(["event: nothing", "", ""]).isEmpty)
  }
}

struct ResponseReaderTests {
  /// Reads the lines; returns the words and the response.
  private func read(_ lines: [String]) throws -> ([String], ResponseReader.Response, ResponseReader) {
    var parser = ServerSentEventParser()
    var reader = ResponseReader()
    var words: [String] = []
    for line in lines {
      guard let event = parser.add(line) else { continue }
      words += try reader.read(event)
    }
    return (words, reader.response(), reader)
  }

  @Test func textIsSpokenAsItComes() throws {
    let (words, response, reader) = try read(SSE.start() + SSE.text(0, ["Hel", "lo."]) + SSE.end("end_turn"))
    #expect(words == ["Hel", "lo."])
    #expect(response.content == [["type": "text", "text": "Hello."]])
    #expect(response.stopReason == "end_turn")
    #expect(reader.finished)
    #expect(reader.usage == APIUsage(input: 10, cacheRead: 5, cacheWrite: 0, output: 7))
  }

  @Test func notesBetweenToolsAreSpokenAndKeptWithTheirSignature() throws {
    let (words, response, _) = try read(
      SSE.start() + SSE.thinking(0, "Opening Mail.", signature: "abc")
        + SSE.toolUse(1, id: "t1", name: "left_click", input: ["coordinate": [10, 20]], toolset: "computer")
        + SSE.end("tool_use"))
    #expect(words == ["Opening Mail."])
    #expect(response.content[0] == ["type": "thinking", "thinking": "Opening Mail.", "signature": "abc"])
    #expect(
      response.content[1]
        == [
          "type": "tool_use", "id": "t1", "name": "left_click", "toolset_name": "computer",
          "input": ["coordinate": [10, 20]],
        ])
  }

  @Test func anEmptyThinkingBlockSaysNothing() throws {
    let (words, response, _) = try read(SSE.start() + SSE.thinking(0, "") + SSE.text(1, ["Hi."]) + SSE.end("end_turn"))
    #expect(words == ["Hi."])
    #expect(response.content[0]["thinking"] == "")
  }

  @Test func aNewBlockIsJoinedWithASpace() throws {
    let (words, _, _) = try read(
      SSE.start() + SSE.thinking(0, "Looking") + SSE.text(1, ["Found", " it."]) + SSE.end("end_turn"))
    #expect(words == ["Looking", " Found", " it."])
  }

  @Test func theInterruptedSentinelIsNeverSpoken() throws {
    let sentinel = ResponseReader.interruptedSentinel
    let cut = sentinel.index(sentinel.startIndex, offsetBy: 10)
    let (words, response, _) = try read(
      SSE.start() + SSE.text(0, ["Done."]) + SSE.text(1, [String(sentinel[..<cut]), String(sentinel[cut...])])
        + SSE.end("max_tokens"))
    #expect(words == ["Done."])
    #expect(response.content.count == 2)
    #expect(response.stopReason == "max_tokens")
  }

  @Test func textThatOnlyStartsLikeTheSentinelIsSpoken() throws {
    let (words, _, _) = try read(SSE.start() + SSE.text(0, ["This ", "is fine."]) + SSE.end("end_turn"))
    #expect(words.joined() == "This is fine.")
  }

  @Test func unknownBlocksAndEventsAreKeptAsTheyCame() throws {
    let fallback: JSONValue = ["type": "fallback", "from": ["model": "a"], "to": ["model": "b"]]
    let lines =
      SSE.start() + SSE.event("ping", ["type": "ping"])
      + SSE.event("content_block_start", ["type": "content_block_start", "index": 0, "content_block": fallback])
      + SSE.stop(0) + SSE.event("brand_new", ["type": "brand_new"]) + SSE.end("end_turn")
    let (_, response, _) = try read(lines)
    #expect(response.content == [fallback])
  }

  @Test func badToolInputIsMarked() throws {
    var lines = SSE.start()
    lines += SSE.event(
      "content_block_start",
      [
        "type": "content_block_start", "index": 0,
        "content_block": ["type": "tool_use", "id": "t9", "name": "ui_act", "input": [:]],
      ])
    lines += SSE.event(
      "content_block_delta",
      [
        "type": "content_block_delta", "index": 0, "delta": ["type": "input_json_delta", "partial_json": "{\"id\":"],
      ])
    lines += SSE.stop(0) + SSE.end("tool_use")
    let (_, response, _) = try read(lines)
    #expect(response.invalidInputs == ["t9"])
    #expect(response.content[0]["input"] == [:])
  }

  /// A web tool's call and results (plan 32) go back exactly as they came; its input streams as a tool call's.
  @Test func serverToolBlocksAreBuiltAndKept() throws {
    var lines = SSE.start()
    lines += SSE.event(
      "content_block_start",
      [
        "type": "content_block_start", "index": 0,
        "content_block": ["type": "server_tool_use", "id": "s1", "name": "web_search", "input": [:]],
      ])
    lines += SSE.event(
      "content_block_delta",
      [
        "type": "content_block_delta", "index": 0,
        "delta": ["type": "input_json_delta", "partial_json": "{\"query\":\"FL Studio shortcuts\"}"],
      ])
    lines += SSE.stop(0)
    let results: JSONValue = [
      "type": "web_search_tool_result", "tool_use_id": "s1",
      "content": [["type": "web_search_result", "url": "https://example.com", "title": "Shortcuts"]],
    ]
    lines += SSE.event("content_block_start", ["type": "content_block_start", "index": 1, "content_block": results])
    lines += SSE.stop(1)
    lines += SSE.event(
      "content_block_start",
      [
        "type": "content_block_start", "index": 2,
        "content_block": ["type": "text", "text": "", "citations": []],
      ])
    lines += SSE.event(
      "content_block_delta",
      ["type": "content_block_delta", "index": 2, "delta": ["type": "text_delta", "text": "Cmd+S saves."]])
    let citation: JSONValue = ["type": "web_search_result_location", "url": "https://example.com", "cited_text": "x"]
    lines += SSE.event(
      "content_block_delta",
      ["type": "content_block_delta", "index": 2, "delta": ["type": "citations_delta", "citation": citation]])
    lines += SSE.stop(2) + SSE.end("end_turn")
    let (_, response, _) = try read(lines)
    #expect(
      response.content[0]
        == ["type": "server_tool_use", "id": "s1", "name": "web_search", "input": ["query": "FL Studio shortcuts"]])
    #expect(response.content[1] == results)
    #expect(response.content[2] == ["type": "text", "text": "Cmd+S saves.", "citations": [citation]])
    #expect(response.invalidInputs.isEmpty)
  }

  @Test func anUnfinishedBlockIsLeftOut() throws {
    let lines = SSE.start() + SSE.text(0, ["Hi."]) + Array(SSE.text(1, ["More"]).dropLast(3))
    let (_, response, reader) = try read(lines)
    #expect(response.content.count == 1)
    #expect(!reader.finished)
  }

  @Test func anErrorEventThrowsItsType() {
    #expect(throws: APIErrorType(type: "overloaded_error")) {
      try read(SSE.start() + SSE.error("overloaded_error"))
    }
  }

  @Test func aRefusalIsReported() throws {
    let (_, response, _) = try read(SSE.start() + SSE.text(0, ["I"]) + SSE.end("refusal"))
    #expect(response.stopReason == "refusal")
  }
}

struct HistoryTests {
  @Test func aUserTurnPutsOwedResultsFirstThenTheNoteImagesAndWords() {
    let owed = History.toolResult(id: "t1", toolset: nil, content: [.text("ok")], isError: false)
    let input = TurnInput(
      text: "Now this", note: "Voice conversation.", images: [ImageAttachment(data: Data([9]), mimeType: "image/png")])
    let content = History.userTurn(input, owed: [owed])
    #expect(content.map { $0["type"]?.string } == ["tool_result", "text", "image", "text"])
    #expect(content[1]["text"] == "[Voice conversation.]")
    #expect(content[2]["source"]?["data"] == .string(Data([9]).base64EncodedString()))
    #expect(content[3]["text"] == "Now this")
  }

  @Test func aUserTurnJoinsATrailingUserMessage() {
    var history = History()
    history.appendUser([History.text("one")])
    history.appendUser([History.text("two")])
    #expect(history.messages.count == 1)
    #expect(history.messages[0]["content"]?.array?.count == 2)
    history.appendAssistant([History.text("reply")])
    history.appendUser([History.text("three")])
    #expect(history.messages.map { $0["role"]?.string } == ["user", "assistant", "user"])
  }

  @Test func appendingNeverChangesWhatCameBefore() {
    var history = History()
    history.appendUser([History.text("one")])
    let thinking: JSONValue = ["type": "thinking", "thinking": "x", "signature": "s"]
    history.appendAssistant([thinking, History.text("reply")])
    let before = history.messages
    history.appendUser([History.text("two")])
    #expect(Array(history.messages.prefix(2)) == before)
  }

  @Test func beforeAFallbackOnlyTextAndTheFallbackAreEchoed() {
    let content: [JSONValue] = [
      ["type": "thinking", "thinking": "a", "signature": "s"],
      ["type": "text", "text": "Partly"],
      ["type": "tool_use", "id": "t0", "name": "ui_act", "input": [:]],
      ["type": "fallback", "from": ["model": "a"], "to": ["model": "b"]],
      ["type": "thinking", "thinking": "b", "signature": "t"],
      ["type": "tool_use", "id": "t1", "name": "ui_act", "input": [:]],
    ]
    let echoed = History.echoed(content)
    #expect(echoed.map { $0["type"]?.string } == ["text", "fallback", "thinking", "tool_use"])
    #expect(echoed.last?["id"] == "t1")
  }

  @Test func withoutAFallbackEverythingIsEchoed() {
    let content: [JSONValue] = [["type": "thinking", "thinking": "a"], ["type": "text", "text": "b"]]
    #expect(History.echoed(content) == content)
  }

  @Test func computerResultsEchoTheToolset() {
    let result = History.toolResult(id: "t1", toolset: "computer", content: [.text("OK")], isError: true)
    #expect(result["toolset_name"] == "computer")
    #expect(result["is_error"] == true)
    #expect(History.toolResult(id: "t2", toolset: nil, content: [], isError: false)["toolset_name"] == nil)
  }

  @Test func notExecutedIsExactlyTheDocumentedResult() {
    #expect(
      History.notExecuted(id: "t3", toolset: "computer")
        == [
          "type": "tool_result", "tool_use_id": "t3", "is_error": true, "toolset_name": "computer",
          "content": "Not executed: an earlier computer action in this turn failed.",
        ])
  }
}

struct MessagesRequestTests {
  private let specs = ["ui_snapshot", "ui_act", "screenshot", "click", "type", "key", "scroll", "open"].map {
    ToolSpec(name: $0, description: $0)
  }

  @Test func theBodyHasEveryFieldAndNoSamplingOrToolChoice() throws {
    let body = MessagesRequest.body(
      settings: .init(), system: "Be brief.", tools: MessagesRequest.tools(specs), messages: [["role": "user"]])
    let object = try #require(body.object)
    #expect(body["model"] == "claude-opus-5-5")
    #expect(body["max_tokens"] == 16_000)
    #expect(body["stream"] == true)
    #expect(body["thinking"] == ["type": "adaptive", "display": "updates"])
    #expect(body["output_config"] == ["effort": "low"])
    #expect(body["system"] == [["type": "text", "text": "Be brief.", "cache_control": ["type": "ephemeral"]]])
    #expect(body["cache_control"] == ["type": "ephemeral"])
    #expect(body["fallbacks"] == "default")
    #expect(body["messages"] == [["role": "user"]])
    for absent in ["temperature", "top_p", "top_k", "tool_choice", "speed"] { #expect(object[absent] == nil) }
  }

  @Test func fastModeOnlyWhenSet() {
    let body = MessagesRequest.body(settings: .init(fast: true), system: "", tools: [], messages: [])
    #expect(body["speed"] == "fast")
  }

  @Test func aPlainBodyHasNoFallbacksOrProgressUpdates() throws {
    let body = MessagesRequest.body(settings: .init(plain: true), system: "", tools: [], messages: [])
    #expect(body["thinking"] == ["type": "adaptive"])
    #expect(try #require(body.object)["fallbacks"] == nil)
    #expect(body["output_config"] == ["effort": "low"])
  }

  @Test func aModelWithNoEffortGetsNoOutputConfig() throws {
    let body = MessagesRequest.body(settings: .init(effort: nil), system: "", tools: [], messages: [])
    #expect(try #require(body.object)["output_config"] == nil)
  }

  @Test func pathAToolsAreLeftOutAndTheToolsetComesLast() throws {
    let tools = MessagesRequest.tools(specs)
    #expect(tools.dropLast().map { $0["name"]?.string } == ["ui_snapshot", "ui_act", "open"])
    #expect(tools[0]["input_schema"] == ["type": "object", "properties": [:]])
    let toolset = try #require(tools.last)
    #expect(toolset["type"] == "computer_toolset_20260801")
    #expect(toolset["name"] == nil)
    let configs = try #require(toolset["configs"]?.object)
    #expect(Set(configs.keys) == ["mouse_move", "left_mouse_down", "left_mouse_up", "cursor_position", "hold_key"])
    #expect(configs.values.allSatisfy { $0 == ["enabled": false] })
  }

  /// A research session (plan 32): no computer toolset, so Sosia's own tools aren't replaced, and the web tools.
  @Test func researchHasWebToolsAndNoToolset() {
    let tools = MessagesRequest.tools(specs, computerUse: false, webTools: true)
    #expect(tools.compactMap { $0["name"]?.string }.prefix(specs.count) == ArraySlice(specs.map(\.name)))
    #expect(!tools.contains { $0["type"] == "computer_toolset_20260801" })
    #expect(
      Array(tools.suffix(2))
        == [
          ["type": "web_search_20260318", "name": "web_search", "max_uses": 10],
          ["type": "web_fetch_20260318", "name": "web_fetch", "max_uses": 10],
        ])
    #expect(!MessagesRequest.tools(specs).contains { $0["name"] == "web_search" })
  }

  @Test func theHeadersNameTheVersionAndBetas() {
    #expect(MessagesRequest.headers["anthropic-version"] == "2026-10-21")
    #expect(
      MessagesRequest.headers["anthropic-beta"]
        == "thinking-display-updates-2026-08-18,server-side-fallback-2026-07-01")
    #expect(MessagesRequest.headers["x-api-key"] == nil)
  }
}

struct MessagesTransportTests {
  @Test func linesKeepTheBlankOnesThatEndEvents() async throws {
    let (bytes, continuation) = AsyncStream<UInt8>.makeStream()
    for byte in Array("event: a\r\ndata: 1\n\ndata: 2".utf8) { continuation.yield(byte) }
    continuation.finish()
    var lines: [String] = []
    for try await line in URLSessionMessagesTransport.lines(bytes) { lines.append(line) }
    #expect(lines == ["event: a", "data: 1", "", "data: 2"])
  }

  @Test func retryAfterIsReadInSeconds() {
    #expect(URLSessionMessagesTransport.retryAfter("2") == .seconds(2))
    #expect(URLSessionMessagesTransport.retryAfter(" 0.5 ") == .milliseconds(500))
    #expect(URLSessionMessagesTransport.retryAfter(nil) == nil)
    #expect(URLSessionMessagesTransport.retryAfter("-1") == nil)
    #expect(URLSessionMessagesTransport.retryAfter("Wed, 21 Oct 2026 07:28:00 GMT") == nil)
    #expect(URLSessionMessagesTransport.retryAfter("1e300") == nil)
  }
}
