import Foundation
import Synchronization
import Testing

@testable import Brain

/// Path B's model list (plan 42, docs/research/model-list.md §2).
struct ModelListTests {
  private static func row(
    _ id: String, name: String = "", lifecycle: String = "active", retires: String? = nil, images: Bool = true,
    adaptive: Bool = true,
    efforts: [String]? = ["low", "medium", "high", "xhigh", "max"]
  ) -> JSONValue {
    var effort: [String: JSONValue] = ["supported": .bool(efforts != nil)]
    for level in ["low", "medium", "high", "xhigh", "max"] {
      effort[level] = ["supported": .bool(efforts?.contains(level) ?? false)]
    }
    var row: [String: JSONValue] = [
      "type": "model", "id": .string(id), "display_name": .string(name), "lifecycle": .string(lifecycle),
      "capabilities": [
        "image_input": ["supported": .bool(images)],
        "thinking": ["supported": true, "types": ["adaptive": ["supported": .bool(adaptive)]]],
        "effort": .object(effort),
      ],
    ]
    if let retires { row["retires_at"] = .string(retires) }
    return .object(row)
  }

  @Test func keepsTheModelsSosiasRequestCanUse() {
    let rows: [JSONValue] = [
      Self.row("claude-fable-5-2", name: "Claude Fable 5.2"),
      Self.row("claude-opus-4-6", name: "Claude Opus 4.6", efforts: ["low", "medium", "high", "max"]),
      Self.row("claude-haiku-4-5-20251001", name: "Claude Haiku 4.5", adaptive: false, efforts: nil),
      Self.row("claude-text-only", images: false),
      Self.row("claude-opus-4-5", name: "Claude Opus 4.5", lifecycle: "deprecated", retires: "2027-01-22T00:00:00Z"),
      Self.row("claude-opus-4-1", name: "Claude Opus 4.1", lifecycle: "deprecated"),
      Self.row("claude-old", lifecycle: "retired"),
      Self.row("claude-no-effort", efforts: nil),
      Self.row("not-a-claude-id"),
      Self.row("claude-fable-5-2", name: "Again"),
    ]
    #expect(
      ModelList.parse(rows) == [
        PlanModel(value: "claude-fable-5-2", label: "Claude Fable 5.2", efforts: [.low, .medium, .high, .xhigh, .max]),
        PlanModel(value: "claude-opus-4-6", label: "Claude Opus 4.6", efforts: [.low, .medium, .high, .max]),
        PlanModel(
          value: "claude-opus-4-5", label: "Claude Opus 4.5, retires 22 Jan 2027",
          efforts: [.low, .medium, .high, .xhigh, .max]),
        PlanModel(
          value: "claude-opus-4-1", label: "Claude Opus 4.1, retiring", efforts: [.low, .medium, .high, .xhigh, .max]),
        PlanModel(value: "claude-no-effort", label: "claude-no-effort"),
      ])
  }

  @Test func fetchesEveryPageWithTheKey() async throws {
    let asked = Mutex<[(URL, String)]>([])
    let pages = [
      #"{"data":[\#(Self.row("claude-a").line)],"has_more":true,"last_id":"claude-a"}"#,
      #"{"data":[\#(Self.row("claude-b").line)],"has_more":false,"last_id":"claude-b"}"#,
    ]
    let models = try await ModelList.fetch(key: "test-key") { url, key in
      let index = asked.withLock { asked in
        asked.append((url, key))
        return asked.count - 1
      }
      return (200, Data(pages[index].utf8))
    }
    #expect(models.map(\.value) == ["claude-a", "claude-b"])
    let urls = asked.withLock { $0.map(\.0.absoluteString) }
    #expect(
      urls == [
        "https://api.anthropic.com/v1/models?limit=1000",
        "https://api.anthropic.com/v1/models?limit=1000&after_id=claude-a",
      ])
    #expect(asked.withLock { $0.map(\.1) } == ["test-key", "test-key"])
  }

  @Test func anHTTPErrorThrows() async {
    await #expect(throws: ModelList.Failure(status: 401)) {
      try await ModelList.fetch(key: "bad") { _, _ in (401, Data()) }
    }
  }

  @Test func stopsAfterAFewPages() async throws {
    let count = Mutex(0)
    _ = try await ModelList.fetch(key: "k") { _, _ in
      count.withLock { $0 += 1 }
      return (200, Data(#"{"data":[],"has_more":true,"last_id":"x"}"#.utf8))
    }
    #expect(count.withLock { $0 } == ModelList.pageLimit)
  }
}

/// The request steps down for a model that refuses one of its parts (plan 42, research model-list.md §3). Each test
/// has a model of its own, as what a model takes is kept for the whole run.
@Suite(.timeLimit(.minutes(1)))
struct RequestFitTests {
  private static let refused = FakeMessages.Reply.status(
    400, body: #"{"type":"error","error":{"type":"invalid_request_error","message":"speed"}}"#)

  private func brain(_ transport: FakeMessages, model: String, fast: Bool) -> ClaudeAPIBrain {
    ClaudeAPIBrain(
      configuration: .init(model: model, fast: fast, retryDelays: [.zero]), host: APITestHost(),
      systemPrompt: "Be brief.", key: { "test-key" }, transport: transport)
  }

  private func hasToolset(_ body: JSONValue) -> Bool {
    (body["tools"]?.array ?? []).contains { $0["type"] == "computer_toolset_20260801" }
  }

  @Test func fastModeIsDroppedForAModelThatRefusesIt() async throws {
    let model = "claude-test-fit-fast"
    let transport = FakeMessages([Self.refused, .ok(SSE.reply("Hi.")), .ok(SSE.reply("Again."))])
    #expect(
      await collect(brain(transport, model: model, fast: true).send(TurnInput(text: "Hello"))).last
        == .done(.completed))
    let bodies = transport.bodies
    #expect(bodies.count == 2)
    #expect(bodies[0]["speed"] == "fast")
    #expect(bodies[1].object?["speed"] == nil)
    #expect(bodies[1]["fallbacks"] == "default")
    #expect(hasToolset(bodies[1]))
    #expect(RequestFit.start(for: model) == .normalSpeed)
    #expect(RequestFit.dropsFast(model))
    // A later brain for the same model starts without it.
    _ = await collect(brain(transport, model: model, fast: true).send(TurnInput(text: "Again")))
    #expect(transport.bodies[2].object?["speed"] == nil)
  }

  @Test func aModelThatRefusesTheExtrasGetsAPlainRequestWithSosiasOwnTools() async throws {
    let model = "claude-test-fit-plain"
    let transport = FakeMessages([Self.refused, .ok(SSE.reply("Hi."))])
    #expect(
      await collect(brain(transport, model: model, fast: false).send(TurnInput(text: "Hello"))).last
        == .done(.completed))
    let bodies = transport.bodies
    #expect(bodies.count == 2)
    #expect(hasToolset(bodies[0]))
    #expect(bodies[1].object?["fallbacks"] == nil)
    #expect(bodies[1]["thinking"] == ["type": "adaptive"])
    #expect(!hasToolset(bodies[1]))
    let names = (bodies[1]["tools"]?.array ?? []).compactMap { $0["name"]?.string }
    for own in ["screenshot", "click", "type", "key", "scroll"] { #expect(names.contains(own), "\(own)") }
    // The prompt says Sosia's own tools stand in; the full request's prompt doesn't.
    #expect(bodies[1]["system"]?.array?.first?["text"]?.string == "Be brief." + ClaudeAPIBrain.plainNote)
    #expect(bodies[0]["system"]?.array?.first?["text"] == "Be brief.")
    #expect(RequestFit.start(for: model) == .plain)
    // Fast mode was never sent, so it isn't counted as refused.
    #expect(!RequestFit.dropsFast(model))
  }

  @Test func aModelThatRefusesOnlyTheExtrasKeepsFastMode() async throws {
    let model = "claude-test-fit-extras"
    let transport = FakeMessages([Self.refused, Self.refused, .ok(SSE.reply("Hi."))])
    _ = await collect(brain(transport, model: model, fast: true).send(TurnInput(text: "Hello")))
    let bodies = transport.bodies
    #expect(bodies.count == 3)
    #expect(bodies[1].object?["speed"] == nil)
    #expect(bodies[2]["speed"] == "fast")
    #expect(!hasToolset(bodies[2]))
    #expect(RequestFit.start(for: model) == .plain)
    #expect(!RequestFit.dropsFast(model))
  }

  @Test func whenEvenTheLastStepFailsNothingIsKept() async throws {
    let model = "claude-test-fit-none"
    let transport = FakeMessages([Self.refused, Self.refused, Self.refused, Self.refused, .ok(SSE.reply("Hi."))])
    let events = await collect(brain(transport, model: model, fast: true).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(APIWords.failure(status: 400))))
    #expect(transport.bodies.count == 4)
    #expect(RequestFit.start(for: model) == .full)
    #expect(!RequestFit.dropsFast(model))
  }

  @Test func aFailedStepDownLeavesTheBrainWhereItWas() async throws {
    // Say the account was out of credit: every step fails. Topped up, the next turn goes with everything again.
    let model = "claude-test-fit-restored"
    let transport = FakeMessages([Self.refused, Self.refused, .ok(SSE.reply("Hi."))])
    let brain = brain(transport, model: model, fast: false)
    _ = await collect(brain.send(TurnInput(text: "Hello")))
    #expect(await collect(brain.send(TurnInput(text: "Again"))).last == .done(.completed))
    let bodies = transport.bodies
    #expect(bodies.count == 3)
    #expect(hasToolset(bodies[2]))
    #expect(bodies[2]["fallbacks"] == "default")
    #expect(RequestFit.start(for: model) == .full)
  }

  @Test func onceTheModelHasAnsweredARefusalIsNotAboutTheRequest() async throws {
    let model = "claude-test-fit-later"
    let transport = FakeMessages([.ok(SSE.reply("Hi.")), Self.refused, .ok(SSE.reply("Again."))])
    let brain = brain(transport, model: model, fast: true)
    _ = await collect(brain.send(TurnInput(text: "Hello")))
    let events = await collect(brain.send(TurnInput(text: "Again")))
    #expect(events.last == .done(.failed(APIWords.failure(status: 400))))
    #expect(transport.bodies.count == 2)
    #expect(RequestFit.start(for: model) == .full)
  }

  @Test func anotherKindOfBadRequestDoesNotStepDown() async throws {
    let model = "claude-test-fit-other"
    let transport = FakeMessages([
      .status(400, body: #"{"type":"error","error":{"type":"not_found_error"}}"#), .ok(SSE.reply("Hi.")),
    ])
    let events = await collect(brain(transport, model: model, fast: true).send(TurnInput(text: "Hello")))
    #expect(events.last == .done(.failed(APIWords.failure(status: 400))))
    #expect(transport.bodies.count == 1)
  }
}
