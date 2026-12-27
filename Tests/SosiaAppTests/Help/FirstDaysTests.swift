import Foundation
import Testing
import WidgetFacts

@testable import SosiaApp

/// Things to say, and the few lines in the first days (plan 96).
@MainActor
@Suite struct FirstDaysTests {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private func day(_ number: Double) -> Date { start.addingTimeInterval(number * 24 * 3600) }

  @Test func whatWorksComesFirst() {
    let off = Idea.picks(HelpNow(states: [.weather: "off", .home: "off: not connected", .reminders: "off"]))
    #expect(off.count == 5 && Set(off.map(\.topic)).count == 5)
    #expect(off.prefix(3).allSatisfy { $0.needs == nil })
    #expect(off.suffix(2).map(\.topic) == [.weather, .reminders])
    let on = Idea.picks(HelpNow(states: [.weather: "on", .home: "on"]))
    #expect(on.allSatisfy { $0.needs == nil } && on.contains { $0.topic == .home })
    // An amber one opens its switch: each has a place to open.
    for need in off.compactMap(\.needs) { #expect(Handbook.entry(need.topic)?.place != nil) }
    let blocked = Idea.picks(HelpNow(blocked: [.explain: "Screen Recording"]))
    #expect(blocked.last?.needs == .init(words: "Allow Screen Recording", topic: .permissions))
  }

  @Test func eachLineOnceOneADayAndNoneAfterTheWeek() {
    var days = FirstDays()
    let now = HelpNow()
    #expect(days.isFirstWake && days.next(start, now) == nil)
    days.begin(start)
    #expect(!days.isFirstWake && days.next(start.addingTimeInterval(60), now) == nil)
    let lines = (1...6).compactMap { days.next(day(Double($0)), now) }
    #expect(lines.count == 6 && Set(lines).count == 6)
    #expect(days.next(day(6.5), now) == nil)
    var late = FirstDays()
    late.begin(start)
    #expect(late.next(day(8), now) == nil)
  }

  @Test func theSwitchEndsThem() throws {
    var days = FirstDays()
    days.isOn = false
    #expect(!days.isFirstWake)
    days.isOn = true
    days.begin(start)
    days.isOn = false
    #expect(days.next(day(1), HelpNow()) == nil)
    var settings = SosiaSettings()
    settings.firstDays = days
    let back = try JSONDecoder().decode(SosiaSettings.self, from: JSONEncoder().encode(settings))
    #expect(back.firstDays == days)
  }

  @Test func aLineNeverNamesWhatIsOffOrBroken() {
    var days = FirstDays()
    days.begin(start)
    let now = HelpNow(states: [.timer: "off"], blocked: [.typing: "its shortcut"])
    let lines = (1...6).compactMap { days.next(day(Double($0)), now) }
    #expect(lines.count == 4 && !lines.contains { $0.contains("timer") || $0.contains("⌃⌥W") })
  }

  private final class Seen {
    var cards: [Int: WidgetCard] = [:]
    var said: [(Idea.Click, String)] = []
    var isBusy = false
    var places: [HelpPlace] = []
    var next = 0
  }

  private func cards(_ seen: Seen, _ now: HelpNow) -> IdeaCards {
    IdeaCards(
      screen: CardScreen(
        start: {
          seen.next += 1
          return seen.next
        },
        show: { id, card in
          seen.cards[id] = card
          return true
        }, close: { seen.cards[$0] = nil }),
      now: { now },
      say: {
        if !seen.isBusy { seen.said.append(($0, $1)) }
        return !seen.isBusy
      }, go: { seen.places.append($0) })
  }

  @Test func aClickSaysItOrOpensTheSwitch() {
    let seen = Seen()
    let ideas = cards(seen, HelpNow(states: [.weather: "off", .home: "off"]))
    #expect(ideas.show())
    ideas.clicked(1, HelpTopic.explain.rawValue)
    #expect(seen.said.map(\.1) == ["What am I looking at?"] && seen.cards.isEmpty)
    ideas.show()
    // Another card's click isn't this one's.
    ideas.clicked(1, HelpTopic.explain.rawValue)
    ideas.clicked(2, HelpTopic.weather.rawValue)
    #expect(seen.said.count == 1 && seen.places == [.settings(.widgets, .row("Weather"))])
    ideas.show()
    ideas.show()
    #expect(seen.cards.count == 1)
    ideas.clicked(4, HelpTopic.codingAgents.rawValue)
    #expect(seen.said.last?.0 == .begin("Make me an app that "))
  }

  @Test func whatCantBeTakenNowLeavesTheCard() {
    let seen = Seen()
    let ideas = cards(seen, HelpNow())
    ideas.show()
    seen.isBusy = true
    ideas.clicked(1, HelpTopic.codingAgents.rawValue)
    #expect(seen.said.isEmpty && seen.cards.count == 1)
  }

  @Test func aNameItAnswersToIsInTheLine() {
    var days = FirstDays()
    days.begin(start)
    #expect(days.next(day(1), HelpNow(), name: "Sosia")?.contains("“Sosia. What does this do?”") == true)
  }

  /// Every part that refuses while it is off can be shown. `connector` never does: it offers to connect.
  @Test func everyDoorHasItsPlace() {
    for door in Doors().shut.subtracting(["connector"]) { #expect(SosiaToolHost.topic(door) != nil, "\(door)") }
  }

  @Test func theFirstCardHasThreeThatWork() {
    let seen = Seen()
    cards(seen, HelpNow(states: [.weather: "off", .home: "off"])).show(first: true)
    #expect(seen.cards[1]?.ideas?.count == 3 && seen.cards[1]?.ideas?.contains { $0.needs != nil } == false)
  }
}
