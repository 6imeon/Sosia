import Brain
import Foundation
import WidgetFacts

/// What a check is asked: what was said, and what the note has already.
nonisolated struct ClaimAsk: Sendable, Equatable {
  var said: String
  var before = ""
  var topic = ""
  var earlier: [String] = []

  func words() -> String {
    // Nothing said can end the part it is in.
    let (said, before) = (Self.plain(said), Self.plain(before))
    return [
      topic.isEmpty ? nil : "So far it was about: \(topic)",
      earlier.isEmpty ? nil : "Checked already:\n" + earlier.map { "- \($0)" }.joined(separator: "\n"),
      before.isEmpty ? nil : "Just before, only to follow the rest:\n<before>\n\(before)\n</before>",
      "What was said since:\n<said>\n\(said)\n</said>",
    ].compactMap { $0 }.joined(separator: "\n\n")
  }

  private static func plain(_ text: String) -> String { text.replacing("<", with: "").replacing(">", with: "") }
}

/// What a check finds, as it finds it. `key` is the claim's number within the check.
nonisolated enum ClaimNews: Sendable, Equatable {
  /// Another connection of the owner's does the looking up, by its name; nil for the one they chose.
  case lentBy(String?)
  case topic(String)
  case claim(key: Int, String)
  case verdict(key: Int, WidgetCard.Verdict, reason: String, WidgetCard.ClaimSource?)
}

/// Checks what a video said. Tests give a pretend one.
nonisolated protocol ClaimChecking: Sendable {
  /// Whose web search it uses when the owner's own model has none; nil for their own. Throws why nobody can, in plain words.
  func ready() async throws -> String?
  /// One check, which ends when the stream does. Letting go of the stream ends it.
  func check(_ ask: ClaimAsk) -> AsyncThrowingStream<ClaimNews, any Error>
}

/// Checks with the owner's model, each time in a new session that has web search and nothing else: none of Sosia's tools, no
/// screen, and nothing of the conversation.
nonisolated struct ClaimChecker: ClaimChecking {
  struct Failure: Error {}

  let isReady: @Sendable () async throws -> String?
  let makeBrain: @Sendable () async throws -> (brain: any Brain, lentBy: String?)
  var limit: Duration = .seconds(120)

  func ready() async throws -> String? { try await isReady() }

  func check(_ ask: ClaimAsk) -> AsyncThrowingStream<ClaimNews, any Error> {
    let (news, tell) = AsyncThrowingStream.makeStream(of: ClaimNews.self)
    let session = Task {
      do {
        try await run(ask) { tell.yield($0) }
        tell.finish()
      } catch { tell.finish(throwing: error) }
    }
    let clock = Task {
      try await Task.sleep(for: limit)
      tell.finish(throwing: Failure())
    }
    tell.onTermination = { _ in
      session.cancel()
      clock.cancel()
    }
    return news
  }

  private func run(_ ask: ClaimAsk, _ tell: @Sendable (ClaimNews) -> Void) async throws {
    let (brain, lentBy) = try await makeBrain()
    // It was let go while the brain was made.
    guard !Task.isCancelled else { return await brain.shutdown() }
    tell(.lentBy(lentBy))
    let isDone = await Self.read(brain, ask, tell)
    await brain.shutdown()
    if !isDone { throw Failure() }
  }

  private static func read(_ brain: any Brain, _ ask: ClaimAsk, _ tell: (ClaimNews) -> Void) async -> Bool {
    var lines = ClaimLines()
    for await event in brain.send(TurnInput(text: ask.words())) {
      switch event {
      case .words(let words): lines.add(words).forEach(tell)
      case .done(let end):
        lines.end().forEach(tell)
        return end == .completed
      // A search came between: what follows is another line.
      default: lines.end().forEach(tell)
      }
    }
    return false
  }
}

/// Reads the lines of a check as they are written. What isn't one of them is left out.
nonisolated struct ClaimLines {
  private var rest = ""

  mutating func add(_ words: String) -> [ClaimNews] {
    rest += words
    var out: [ClaimNews] = []
    while let end = rest.firstIndex(where: \.isNewline) {
      out += Self.read(rest[..<end])
      rest = String(rest[rest.index(after: end)...])
    }
    return out
  }

  mutating func end() -> [ClaimNews] {
    defer { rest = "" }
    return Self.read(rest[...])
  }

  static func read(_ line: Substring) -> [ClaimNews] {
    let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { clean($0) }
    guard parts.count > 1, !parts[1].isEmpty else { return [] }
    let head = parts[0].lowercased().split(separator: " ")
    let key = head.count == 2 ? Int(head[1]) : nil
    switch (head.first, key) {
    case ("topic", nil): return [.topic(short(parts[1], 60))]
    case ("claim", let key?): return [.claim(key: key, short(parts[1], 160))]
    case ("verdict", let key?):
      guard let verdict = verdict(parts[1]) else { return [] }
      let reason = parts.count > 2 ? short(parts[2], 260) : ""
      let source = parts.count > 4 ? WidgetCard.ClaimSource(name: parts[3], page: parts[4]) : nil
      return [.verdict(key: key, verdict, reason: reason, source)]
    default: return []
    }
  }

  private static func verdict(_ words: String) -> WidgetCard.Verdict? {
    switch words.lowercased().replacing("’", with: "'") {
    case "right": .right
    case "nearly": .nearly
    case "not right", "wrong": .wrong
    case "can't tell", "cannot tell": .open
    default: nil
    }
  }

  /// One line of plain text, whatever came.
  private static func clean(_ text: Substring) -> String {
    String(
      String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
    ).replacing("**", with: "").trimmingCharacters(in: .whitespaces)
  }

  private static func short(_ text: String, _ limit: Int) -> String {
    text.count <= limit ? text : text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
  }
}
