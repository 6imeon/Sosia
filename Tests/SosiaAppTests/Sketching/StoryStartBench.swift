import Foundation
import Testing

@testable import Brain
@testable import SosiaApp

/// How soon a story or an explanation is heard and drawn, with the real model on the owner's plan (plan 100). Each turn
/// is stopped at its first drawing. No screen is sent, and nothing is drawn or opened. By hand, with the owner's yes:
///   SOSIA_USE_MY_PLAN=<a file with the instructions to try> SOSIA_MODEL=… swift test --filter StoryStartBench
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_USE_MY_PLAN"] != nil), .serialized)
struct StoryStartBench {
  private nonisolated struct Host: ToolHost {
    let drew: AsyncStream<ToolCall>.Continuation
    var tools: [ToolSpec] { ToolSchemas.all }
    func call(_ call: ToolCall) async -> ToolResult {
      if ["sketch", "diagram"].contains(call.name) { drew.yield(call) }
      return .text(call.name == "open" ? "ok: opening" : SosiaToolHost.pieceDrawn)
    }
  }

  /// SOSIA_ASK tries one of your own.
  private nonisolated static let asks =
    ProcessInfo.processInfo.environment["SOSIA_ASK"].map { [$0] } ?? [
      "Tell me Goldilocks in one minute, and draw it as you go.", "Draw me how a volcano erupts.",
      "Tell me the tortoise and the hare in thirty seconds while you draw it.",
    ]

  @Test(.timeLimit(.minutes(3)), arguments: asks)
  func start(_ ask: String) async throws {
    let environment = ProcessInfo.processInfo.environment
    let prompt = try String(contentsOfFile: environment["SOSIA_USE_MY_PLAN"] ?? "", encoding: .utf8)
    let root = FileManager.default.temporaryDirectory.appending(path: "story-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = BrainFolder(root: root)
    let cli = try await ClaudeCli.verifiedPath(folder: folder)
    let file = try folder.writeSystemPrompt(prompt)
    let (drew, sink) = AsyncStream.makeStream(of: ToolCall.self)
    let brain = ClaudeCodeBrain(
      configuration: .init(model: environment["SOSIA_MODEL"] ?? ClaudeCli.standardModel), host: Host(drew: sink),
      systemPromptFile: file
    ) { arguments in
      let spec = try ClaudeCli.launch(cli: cli, parent: environment, folder: folder, terminalTools: [])
      return try ChildProcess(
        executable: spec.executable, arguments: arguments, environment: spec.environment, directory: spec.directory)
    }
    try await brain.prepare()
    let start = ContinuousClock.now
    let stop = Task { () -> (Duration, Int)? in
      for await call in drew {
        let drawn = ContinuousClock.now - start
        await brain.interrupt()
        return (drawn, String(describing: call).count)
      }
      return nil
    }
    var (words, first) = ("", Duration?.none)
    let note = "A whiteboard, Excalidraw in Google Chrome, is in front, and it is empty."
    for await event in brain.send(TurnInput(text: ask, note: note)) {
      guard case .words(let more) = event else { continue }
      if first == nil { first = .now - start }
      words += more
    }
    sink.finish()
    let drawn = await stop.value
    await brain.shutdown()
    print(
      "STORY words \(first.map { "\($0)" } ?? "none"), drawn \(drawn.map { "\($0.0), piece \($0.1) letters" } ?? "none")"
        + " | \(ask.prefix(26)) | \(words.prefix(130))")
  }
}
