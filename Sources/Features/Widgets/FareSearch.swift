import Brain
import WidgetFacts

/// Finds flight prices with the owner's own model, in a session that has web search and nothing else (plan 60): none of
/// Sosia's tools, no screen, and nothing of the conversation.
nonisolated struct FareSearch: Sendable {
  let makeBrain: @Sendable () async throws -> any Brain
  /// Searches took 9 to 17 seconds.
  var limit: Duration = .seconds(45)

  struct NoTools: ToolHost {
    let tools: [ToolSpec] = []
    func call(_ call: ToolCall) async -> ToolResult { .error("Sosia has no tools here") }
  }

  /// The lines it wrote. The session ends with the answer, the time limit or the caller's cancel. None of them waits for a
  /// brain that is slow to be made: that one is shut down when it comes.
  func find(_ ask: FareAsk) async throws -> String {
    let (answers, answer) = AsyncThrowingStream.makeStream(of: String.self)
    let session = Task {
      do {
        answer.yield(try await search(ask))
      } catch { answer.finish(throwing: error) }
    }
    let clock = Task {
      try await Task.sleep(for: limit)
      answer.finish(throwing: WidgetTrouble("Looking for fares took too long."))
    }
    defer {
      session.cancel()
      clock.cancel()
    }
    for try await lines in answers { return lines }
    throw CancellationError()
  }

  private func search(_ ask: FareAsk) async throws -> String {
    let brain = try await makeBrain()
    let lines: String?
    do {
      try Task.checkCancellation()
      lines = await Self.lines(brain, ask)
    } catch {
      await brain.shutdown()
      throw error
    }
    await brain.shutdown()
    guard let lines else { throw WidgetTrouble("I couldn’t look for fares just now.") }
    return lines
  }

  /// Nil when the turn failed or was ended.
  private static func lines(_ brain: any Brain, _ ask: FareAsk) async -> String? {
    var text = ""
    for await event in brain.send(TurnInput(text: ask.words())) {
      switch event {
      case .words(let words): text += words
      case .done(let end): return end == .completed ? text : nil
      default: break
      }
    }
    return nil
  }
}
