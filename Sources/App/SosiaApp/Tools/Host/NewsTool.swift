import Brain
import Foundation
import WidgetFacts

nonisolated enum NewsAction: String, CaseIterable, Sendable { case open, read }

nonisolated extension SosiaToolHost {
  /// "Open the second one", "read them to me" (plan 114). The model has none of the headlines, and no answer here gives it
  /// any.
  func news(_ args: ToolArgs) async throws -> ToolResult {
    let action = try args.required("action", of: NewsAction.self)
    let (number, words, because) = (try args.number("number"), try args.string("words"), try args.because())
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    guard let paper = await parts.screen.paper(try args.string("from")) else {
      return .notDone("there are no such headlines on the screen: ask for them with a news card first")
    }
    let count = paper.stories.count
    let story: WidgetCard.Story?
    if let number {
      guard let place = Int(exactly: number), (1...count).contains(place) else {
        return .notDone("the card has \(count) headlines: which number?")
      }
      story = paper.stories[place - 1]
    } else if let words {
      guard let found = paper.stories.first(where: { $0.has(words) }) else {
        return .notDone("no headline on the card has those words: ask for its number")
      }
      story = found
    } else {
      story = nil
    }
    switch action {
    case .open:
      guard let story, let place = paper.stories.firstIndex(of: story) else {
        throw Failure("bad_args: open needs number or words")
      }
      // A link the owner didn't ask for themselves waits for them, as `open`'s does.
      if because == .screen,
        let refused = await refused(
          "news", "From the screen, not from you. Open headline \(place + 1) from the card in your browser?",
          button: "Open",
          reason: "the screen suggested it", hash: [story.page.absoluteString])
      {
        return refused
      }
      await parts.screen.openStory(story.page)
      return .text("ok: it is open in their browser. Say nothing about what it says unless they ask you to look")
    case .read:
      guard await parts.screen.readAloud(paper.aloud(story)) else {
        return .notDone("replies are shown, not said, and the headlines are on the card")
      }
      return .text("ok: Sosia is reading aloud what the card says. Add no words")
    }
  }
}
