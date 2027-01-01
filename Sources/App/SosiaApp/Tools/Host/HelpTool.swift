import Brain

extension SosiaToolHost {
  static let helpWordsLimit = 120

  /// It opens Sosia's window, which takes the front: not while a task types, or asks something.
  static func opensHelp(_ call: ToolCall) -> Bool { call.name == "help" && call.arguments["show"] != nil }

  /// The `help` tool: what Sosia can do and where it is, from its handbook, and the way there (plan 95).
  func help(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: a task can't ask about Sosia") }
    if let name = try args.string("how") { return try howTo(name) }
    if try args.bool("card") == true { return try await helpCard() }
    guard let name = try args.string("show") else {
      let now = await parts.screen.helpNow()
      guard let words = try args.string("about"), !Handbook.terms(in: words).isEmpty else { return .text(now.overview) }
      return .text(now.told(for: String(words.prefix(Self.helpWordsLimit))))
    }
    guard let entry = HelpTopic(rawValue: name).flatMap(Handbook.entry) else {
      throw Failure("not_found: show takes a name in brackets from the handbook; look it up with about first")
    }
    guard let place = entry.place(ofRow: try args.string("row")) else {
      return .text("There is no place for this in Sosia's windows: tell them how instead. \(entry.what)")
    }
    if let no = await refusal() { return no }
    await parts.screen.showHelp(place)
    return .text(Self.shown(place))
  }

  /// What opens is seen, so it waits for the turn, and after Stop nothing new appears.
  private func refusal() async -> ToolResult? {
    let isConfirmed = await parts.turnConfirmed()
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    return isConfirmed ? nil : .notDone(Self.superseded)
  }

  /// The card with things to say (plan 96).
  private func helpCard() async throws -> ToolResult {
    if let no = await refusal() { return no }
    let now = await parts.screen.helpNow()
    guard await parts.screen.helpCard() else { return .text(now.overview) }
    return .text(
      "ok: a card with things to say is on their screen. Say one short sentence, such as \"I can see your screen, work your apps "
        + "and answer you; here are some things to try\", and don't read the card out. If they ask for more:\n"
        + now.overview)
  }

  private static func shown(_ place: HelpPlace) -> String {
    switch place {
    case .settings(let tab, let spot):
      "ok: Settings is open at \(tab.title)"
        + (spot.map {
          ", with a ring of light round \"\($0.name)\" for some seconds (if it isn't there now, only the tab is open)"
        } ?? "")
        + ". You can't see or click it: the user does. Say in a few words what to click."
    case .connectors:
      "ok: the Connectors window is open. You can't see or click it: the user does. Say in a few words what to click."
    }
  }
}
