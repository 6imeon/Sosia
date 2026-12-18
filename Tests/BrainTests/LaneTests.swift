import Foundation
import Synchronization
import Testing

@testable import Brain

/// A host whose `step` takes a moment and records when it starts and ends, and whose `fail` doesn't go through.
private final class LaneHost: ToolHost {
  private let seen = Mutex<[String]>([])

  var tools: [ToolSpec] {
    [ToolSpec(name: "step", description: "A step."), ToolSpec(name: "fail", description: "A step that fails.")]
  }

  var log: [String] { seen.withLock { $0 } }

  func call(_ call: ToolCall) async -> ToolResult {
    seen.withLock { $0.append("start \(call.id)") }
    try? await Task.sleep(for: .milliseconds(60))
    seen.withLock { $0.append("end \(call.id)") }
    return call.name == "fail" ? .notDone("not done") : .text("done")
  }

  func summary(for call: ToolCall) -> String { call.name }
}

private func reply(_ fake: FakeClaude?, _ id: String) -> JSONValue? {
  fake?.written.first { $0["response"]?["request_id"]?.string == id }?["response"]?["response"]?["mcp_response"]?[
    "result"]
}

private func isAnswer(_ frame: JSONValue, _ id: String) -> Bool {
  frame["type"]?.string == "control_response" && frame["response"]?["request_id"]?.string == id
}

struct LaneTests {
  @Test func toolCallsRunOneAtATimeInTheOrderTheyCame() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "step", toolUseID: "a"))
        fake.emit(FakeClaude.toolCall(requestID: "cli-2", name: "step", toolUseID: "b"))
      } else if isAnswer(frame, "cli-2") {
        fake.emit(FakeClaude.result())
      }
    }
    let host = LaneHost()
    let events = await collect(launches.brain(host: host).send(TurnInput(text: "Go")))
    #expect(host.log == ["start a", "end a", "start b", "end b"])
    let order = events.compactMap { event -> String? in
      switch event {
      case .toolStarted(let call, _): "started \(call.id)"
      case .toolFinished(let id, _): "finished \(id)"
      default: nil
      }
    }
    // Each step is announced when it starts, not when it arrives.
    #expect(order == ["started a", "finished a", "started b", "finished b"])
    #expect(events.last == .done(.completed))
  }

  @Test func aStepThatDoesNotGoThroughSkipsTheRestOfItsBatch() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.messageStart())
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "fail", toolUseID: "a"))
        fake.emit(FakeClaude.toolCall(requestID: "cli-2", name: "step", toolUseID: "b"))
        fake.emit(FakeClaude.toolCall(requestID: "cli-3", name: "step", toolUseID: "c"))
      } else if isAnswer(frame, "cli-3") {
        // The model has seen the failure and looks again: a new response, so its call runs.
        fake.emit(FakeClaude.messageStart())
        fake.emit(FakeClaude.toolCall(requestID: "cli-4", name: "step", toolUseID: "d"))
      } else if isAnswer(frame, "cli-4") {
        fake.emit(FakeClaude.result())
      }
    }
    let host = LaneHost()
    let brain = launches.brain(host: host)
    let events = await collect(brain.send(TurnInput(text: "Go")))
    #expect(host.log == ["start a", "end a", "start d", "end d"])
    let fake = launches.fakes.first
    func text(_ id: String) -> String? { reply(fake, id)?["content"]?.array?.first?["text"]?.string }
    #expect(text("cli-1") == "not done")
    #expect(text("cli-2")?.hasPrefix("skipped") == true)
    #expect(text("cli-3")?.hasPrefix("skipped") == true)
    #expect(text("cli-4") == "done")
    let started = events.compactMap { if case .toolStarted(let call, _) = $0 { call.id } else { nil } }
    #expect(started == ["a", "d"])
    #expect(events.last == .done(.completed))
  }

  /// The CLI may hold a batch's next call until the one before is answered.
  @Test func aBatchSentOneCallAtATimeIsSkippedToo() async throws {
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.messageStart())
        fake.emit(FakeClaude.toolCall(requestID: "cli-1", name: "fail", toolUseID: "a"))
      } else if isAnswer(frame, "cli-1") {
        fake.emit(FakeClaude.toolCall(requestID: "cli-2", name: "step", toolUseID: "b"))
      } else if isAnswer(frame, "cli-2") {
        fake.emit(FakeClaude.messageStart())
        fake.emit(FakeClaude.toolCall(requestID: "cli-3", name: "step", toolUseID: "c"))
      } else if isAnswer(frame, "cli-3") {
        fake.emit(FakeClaude.result())
      }
    }
    let host = LaneHost()
    let events = await collect(launches.brain(host: host).send(TurnInput(text: "Go")))
    #expect(host.log == ["start a", "end a", "start c", "end c"])
    let fake = launches.fakes.first
    #expect(reply(fake, "cli-2")?["content"]?.array?.first?["text"]?.string?.hasPrefix("skipped") == true)
    #expect(events.last == .done(.completed))
  }

  @Test func anErrorEndsTheBatchHoweverItWasMade() {
    var result = ToolResult.text("failed: the text didn't go in")
    #expect(!result.endsBatch)
    result.isError = true
    #expect(result.endsBatch)
    #expect(ToolResult.notDone("no").endsBatch)
    #expect(!ToolResult.notDone("no").isError)
  }
}
