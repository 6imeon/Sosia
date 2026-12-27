import Foundation
import Synchronization
import Testing

@testable import Brain
@testable import SosiaApp

/// A story whose page turn is refused, with the real model on the owner's plan (plan 100): how long until it goes on. Nothing is
/// drawn, opened or shown to the model but the words below. By hand, with the owner's yes; about two model replies a run:
///   SOSIA_USE_MY_PLAN=<the instructions' file> SOSIA_MODEL=… swift test --filter RefusedStepBench
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_USE_MY_PLAN"] != nil), .serialized)
struct RefusedStepBench {
  private nonisolated final class Host: ToolHost {
    let start = ContinuousClock.now
    let calls = Mutex<[String]>([])
    let enough: AsyncStream<Void>.Continuation
    init(_ enough: AsyncStream<Void>.Continuation) { self.enough = enough }
    var tools: [ToolSpec] { ToolSchemas.all }

    func call(_ call: ToolCall) async -> ToolResult {
      // The names of what the call was given, never the words.
      let given = call.arguments.object?.keys.sorted().joined(separator: ",") ?? ""
      let place = calls.withLock { calls in
        calls.append("\(call.name)(\(given)) at \(ContinuousClock.now - start)")
        return calls.count
      }
      if place == 1 { return .error("bad_args: that key isn't one Sosia knows; use pagedown") }
      if place == 5 { enough.yield() }
      return .text(call.name == "sketch" ? SosiaToolHost.pieceDrawn : "ok")
    }
  }

  @Test(.timeLimit(.minutes(2))) func goesOn() async throws {
    let environment = ProcessInfo.processInfo.environment
    let prompt = try String(contentsOfFile: environment["SOSIA_USE_MY_PLAN"] ?? "", encoding: .utf8)
    let root = FileManager.default.temporaryDirectory.appending(path: "refused-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = BrainFolder(root: root)
    let cli = try await ClaudeCli.verifiedPath(folder: folder)
    let file = try folder.writeSystemPrompt(prompt)
    let (enough, sink) = AsyncStream.makeStream(of: Void.self)
    let host = Host(sink)
    let brain = ClaudeCodeBrain(
      configuration: .init(model: environment["SOSIA_MODEL"] ?? ClaudeCli.standardModel), host: host,
      systemPromptFile: file
    ) { arguments in
      let spec = try ClaudeCli.launch(cli: cli, parent: environment, folder: folder, terminalTools: [])
      return try ChildProcess(
        executable: spec.executable, arguments: arguments, environment: spec.environment, directory: spec.directory)
    }
    try await brain.prepare()
    let stop = Task {
      for await _ in enough { return await brain.interrupt() }
    }
    let note =
      "A whiteboard, Excalidraw in Google Chrome, is in front. The last story's pictures fill it, so turn the page with a "
      + "key before the first piece."
    var words = ""
    for await event in brain.send(TurnInput(text: "Tell me another story, Goldilocks, as you draw it.", note: note)) {
      if case .words(let more) = event { words += "<\(ContinuousClock.now - host.start)> \(more)" }
      if case .done(let end) = event { words += " | \(end)" }
    }
    sink.finish()
    await stop.value
    await brain.shutdown()
    print("REFUSED " + host.calls.withLock { $0 }.joined(separator: "\n        "))
    print("WORDS \(words.prefix(700))")
  }
}
