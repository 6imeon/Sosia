import Brain
import WidgetFacts

nonisolated extension SosiaToolHost {
  /// "Make it bigger", "make the camera 60% of my screen" (plan 115).
  func cardSize(_ args: ToolArgs) async throws -> ToolResult {
    let (by, share, usual) = (try args.number("by"), try args.number("screen"), try args.bool("usual") == true)
    let change: CardResize
    switch (by, share, usual) {
    case (let by?, nil, false):
      guard (0.1...10).contains(by) else { throw Failure("bad_args: by is from 0.1 to 10") }
      change = .by(by)
    case (nil, let share?, false):
      guard (5...100).contains(share) else { throw Failure("bad_args: screen is from 5 to 100") }
      change = .to(.screen(share / 100))
    case (nil, nil, true): change = .to(.usual)
    default: throw Failure("bad_args: give one of by, screen or usual")
    }
    let title = try args.string("card")
    let which: WidgetHost.Which =
      if try args.bool("always") == true { .always } else if try args.bool("all") == true { .all } else {
        title.map { .titled($0) } ?? .newest
      }
    // After Stop, nothing changes.
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    guard let now = await parts.screen.resizeCards(which, change) else {
      return .notDone(title.map { "there is no card called \($0) on the screen" } ?? "there is no card on the screen")
    }
    return .text("ok: \(now)")
  }
}
