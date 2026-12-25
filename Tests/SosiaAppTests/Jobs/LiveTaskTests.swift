import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// A background task that looks something up, with a made-up page: does it tell the answer, and how long until it opens the
/// page? One turn on the owner's plan, so only by hand:
///   SOSIA_LIVE_TASK=1 swift test --filter LiveTask
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE_TASK"] == "1"), .timeLimit(.minutes(3)))
struct LiveTask {
  private nonisolated final class Desk: ToolHost {
    let calls = Mutex<[ToolCall]>([])
    var tools: [ToolSpec] { ToolSchemas.forTask }
    func call(_ call: ToolCall) async -> ToolResult {
      let isOpened = calls.withLock { calls in
        calls.append(call)
        return calls.contains { $0.name == "open" }
      }
      let page =
        "window \"British Museum opening hours - Google Search - Google Chrome\" Google Chrome\n"
        + "e4 field \"Address and search bar\" =google.com/search [200,60,900,30]\n"
        + "e9 text \"British Museum · Opening hours · Friday 25 December Closed · Saturday 26 December 10:00–17:00 · "
        + "Friday late opening until 20:30\" [200,200,700,80]"
      let blank =
        "window \"New Tab - Google Chrome\" Google Chrome\ne4 field \"Address and search bar\" [200,60,900,30]"
      switch call.name {
      case "report": return .text("ok: end your turn")
      case "finish": return .text("shown: that is there")
      default: return .text("ok\n" + (isOpened ? page : blank))
      }
    }
  }

  @Test func itTellsTheAnswer() async throws {
    let desk = Desk()
    let brain = try await ClaudeCodeBrain.live(
      configuration: .init(model: "claude-opus-5-6"), host: desk, prompt: "task")
    try await brain.prepare()
    let spec = JobSpec(
      id: 1, title: "British Museum opening times", app: "Google Chrome", bundleID: "com.google.Chrome",
      words: "In the background, look up in Chrome when the British Museum opens on Saturday.")
    let start = ContinuousClock.now
    for await event in brain.send(TurnInput(text: JobWords.first(spec, said: spec.words))) {
      if case .toolStarted(let call, _) = event {
        print("LIVE \((ContinuousClock.now - start).formatted(.units(allowed: [.milliseconds]))) \(call.name)")
      }
    }
    await brain.shutdown()
    let last = desk.calls.withLock { $0.last { $0.name == "report" } }
    let tell = last?.arguments["tell"]?.string ?? ""
    print("LIVE tell: \(tell)")
    #expect(last?.arguments["state"]?.string == "done")
    #expect(tell.localizedCaseInsensitiveContains("ten") || tell.contains("10"))
  }
}
