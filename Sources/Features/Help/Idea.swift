import WidgetFacts

/// Something to say to Sosia, for "what can you do?" (plan 96).
nonisolated struct Idea: Equatable, Sendable {
  /// What a click does when nothing has to be turned on first.
  enum Click: Equatable, Sendable {
    /// Just as if they had said it.
    case say
    /// Opens the box to type in with its beginning, for the owner to finish.
    case begin(String)
  }

  var topic: HelpTopic
  var words: String
  var click = Click.say
  var needs: Need?

  /// What has to be turned on, allowed or connected first: as the card says it, and where that is.
  struct Need: Equatable, Sendable {
    var words: String
    var topic: HelpTopic
  }

  /// One for each thing Sosia is good for, what works now first. A click on any does something on every Mac, so none is about
  /// files or people the owner may not have.
  static func picks(_ now: HelpNow) -> [Idea] {
    func allowed(_ topic: HelpTopic) -> Need? {
      now.blocked[topic].map { Need(words: "Allow \($0)", topic: .permissions) }
    }
    func on(_ topic: HelpTopic, _ words: String) -> Need? { now.isOff(topic) ? Need(words: words, topic: topic) : nil }
    let all = [
      Idea(topic: .explain, words: "What am I looking at?", needs: allowed(.explain)),
      Idea(topic: .operate, words: "Open Notes and start a list.", needs: allowed(.operate)),
      Idea(topic: .codingAgents, words: "Make me an app that…", click: .begin("Make me an app that ")),
      Idea(topic: .review, words: "Review this with me.", needs: allowed(.explain)),
      Idea(topic: .weather, words: "Will it rain tomorrow?", needs: on(.weather, "Turn on Weather")),
      now.isOff(.home)
        // Few have Home Assistant, and everyone has a tomorrow.
        ? Idea(topic: .reminders, words: "What’s on tomorrow?", needs: on(.reminders, "Turn on your calendar"))
        : Idea(topic: .home, words: "Turn the lights down."),
    ]
    return all.filter { $0.needs == nil } + all.filter { $0.needs != nil }
  }
}

/// The card with things to say, round Sosia's orb.
final class IdeaCards {
  private let screen: CardScreen
  private let now: () -> HelpNow
  /// False when it can't be taken now, as while a question waits: the card stays.
  private let say: (Idea.Click, String) -> Bool
  private let go: (HelpPlace) -> Void
  private var card: (id: Int, ideas: [Idea])?

  init(
    screen: CardScreen, now: @escaping () -> HelpNow, say: @escaping (Idea.Click, String) -> Bool,
    go: @escaping (HelpPlace) -> Void
  ) {
    (self.screen, self.now, self.say, self.go) = (screen, now, say, go)
  }

  /// Shows it, in place of one already up. `first`: for somebody's first wake, only a few, and only what works. False when it
  /// couldn't be shown.
  @discardableResult
  func show(first: Bool = false) -> Bool {
    if let old = card { screen.close(old.id) }
    var ideas = Idea.picks(now())
    if first { ideas = Array(ideas.filter { $0.needs == nil }.prefix(3)) }
    let id = screen.start()
    card = (id, ideas)
    let shown = screen.show(
      id,
      WidgetCard(
        "", blocks: [.ideas(ideas.map { .init(id: $0.topic.rawValue, words: $0.words, needs: $0.needs?.words) })],
        spoken: "\(ideas.count) things to say to Sosia"))
    if !shown { closed(id) }
    return shown
  }

  func clicked(_ id: Int, _ row: String) {
    guard let card, card.id == id, let idea = card.ideas.first(where: { $0.topic.rawValue == row }) else { return }
    if let needs = idea.needs {
      screen.close(id)
      if let place = Handbook.entry(needs.topic)?.place { go(place) }
    } else if say(idea.click, idea.words) {
      screen.close(id)
    }
  }

  func closed(_ id: Int) { if card?.id == id { card = nil } }
}
