import Foundation
import Testing

@testable import WidgetFacts

/// The widgets about the owner's own day (plan 59).
@Suite struct OwnerWidgetTests {
  private let clock = HourWords(is24: true)

  // MARK: Timers

  @Test func lengthsAreRead() {
    let cases: [(String, TimeInterval?)] = [
      ("9 min", 540), ("9", 540), ("90 s", 90), ("1 h 30", 5400), ("1h30m", 5400), ("1.5 hours", 5400), ("4:30", 270),
      ("2 minutes 5", 125), ("45 seconds", 45), ("0", nil), ("soon", nil), ("30 h", nil), ("", nil), ("5 cups", nil),
      ("4:75", nil), ("99999999999999999999 h", nil), ("9 min.", 540), ("1 hour and 30 minutes", 5400),
      ("1:30:00", 5400),
      ("1:2:3:4", nil), ("0.5 h", 1800),
    ]
    for (words, length) in cases { #expect(Countdown.length(words) == length, "\(words)") }
    #expect(Countdown.Ask(words: "+5 min") == .add(300) && Countdown.Ask(words: "Cancel") == .stop)
    #expect(Countdown.said(540) == "9 minutes" && Countdown.said(5401) == "an hour and 30 minutes and a second")
    #expect(Countdown.clock(402) == "6:42" && Countdown.clock(3999.2) == "1:06:40")
  }

  @Test func aTimerPausesCarriesOnAndGrows() {
    let start = Date(timeIntervalSince1970: 0)
    var timer = Countdown("Pasta", 540, now: start)
    #expect(timer.left(start + 138) == 402)
    timer.pause(start + 138)
    #expect(timer.isPaused && timer.left(start + 9999) == 402)
    #expect(timer.card(start + 9999).spoken?.hasPrefix("Pasta is paused, with 6 minutes") == true)
    timer.add(60, start + 9999)
    timer.carryOn(start + 10_000)
    #expect(timer.left(start + 10_000) == 462 && timer.total == 540)
    // Rung, a minute more starts it again.
    timer.add(60, start + 20_000)
    #expect(timer.left(start + 20_000) == 60)
    #expect(timer.card(start + 30_000).buttons.map(\.title) == ["Done", "Add a minute"])
  }

  // MARK: Lists

  @Test func thingsToTickAreRead() {
    let card = WidgetLines.read(
      "# Packing\n- [ ] Passport\n- [x] Charger\n- [ ]\n- plain\n- [ ] Passport", isWhole: true)
    guard case .ticks(let ticks)? = card?.blocks.first, case .ticks(let more)? = card?.blocks.last else {
      Issue.record("no ticks")
      return
    }
    #expect(ticks.map(\.words) == ["Passport", "Charger"] && ticks.map(\.isDone) == [false, true])
    #expect(card?.stay == .untilClosed && card?.blocks.contains(.items(["plain"])) == true)
    // The same words twice are two things to tick.
    #expect(ticks.map(\.id) == [0, 1] && more.map(\.id) == [2])
  }

  // MARK: This Mac

  @Test func thisMacIsReadAndItsAppsStayOnTheCard() {
    let mac = ThisMac.read()
    #expect(mac.awake > 0 && (mac.free ?? 1) > 0)
    #expect(mac.battery.map { (0...100).contains($0) } ?? true)
    #expect(mac.apps.count <= 3 && mac.apps.allSatisfy { !$0.name.isEmpty && $0.bytes > 0 })
    let card = WidgetCard.example(.mac)
    #expect(!card.summary.contains("Chrome") && card.summary.contains("battery 81%"))
    #expect(card.spoken == "The battery is at 81 per cent, with 212 GB free.")
    #expect(ThisMac.app("/Applications/Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/x") == "Chrome")
    #expect(ThisMac.app("/usr/sbin/cupsd") == nil)
    #expect(ThisMac.space(2_140_000_000_000) == "2.1 TB" && ThisMac.time(90_000) == "25 hours")
  }

  // MARK: Calendar

  private func entry(_ title: String, _ from: Double, _ to: Double, allDay: Bool = false, _ now: Date) -> Diary.Entry {
    .init(title: title, place: nil, start: now + from * 3600, end: now + to * 3600, isAllDay: allDay)
  }

  /// The promise on its offer: how many, and never what.
  @Test func theModelHearsOnlyHowManyEvents() async throws {
    let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
    let day = try #require(WidgetMaker.day("today", now: now)?.0)
    let entries = [
      entry("Dentist", 3, 4, now), entry("Catch-up", -3, -2.5, now), entry("Birthday", -12, 12, allDay: true, now),
    ]
    let card = Diary.card(entries, day, title: "today", clock: clock, now: now)
    guard case .events(let events)? = card.blocks.first else {
      Issue.record("no events")
      return
    }
    #expect(
      events.map(\.title) == ["Birthday", "Catch-up", "Dentist"] && events.map(\.time) == ["All day", "09:00", "15:00"])
    #expect(events.map(\.isPast) == [false, true, false] && events[1].detail == "30 min")
    #expect(card.spoken == "You have 3 things today." && card.subject == .day(23))
    for title in entries.map(\.title) {
      #expect(!card.summary.contains(title) && card.spoken?.contains(title) == false)
    }
    #expect(Diary.card([], day, title: "today", clock: clock, now: now).spoken == "You have nothing today.")
  }

  @Test func daysAreRead() throws {
    // A Wednesday.
    let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
    let date = { (words: String) in
      WidgetMaker.day(words, now: now).map { Calendar.current.component(.day, from: $0.0.start) }
    }
    #expect(date("today") == 23 && date("Tomorrow") == 24 && date("fri") == 25 && date("Wednesday") == 23)
    #expect(date("2027-02-10") == 10 && date("someday") == nil)
    #expect(WidgetMaker.day("friday", now: now)?.1 == "on Friday")
  }

  @Test func aCalendarMacOSKeepsShutIsSaidPlainly() async {
    let shut = Diary { _ in throw WidgetTrouble("macOS doesn’t let Sosia see your calendar.") }
    let maker = WidgetMaker(fetch: { _ in Data() }, diary: shut)
    await #expect(throws: WidgetTrouble("macOS doesn’t let Sosia see your calendar.")) {
      try await maker.make(.calendar(day: "today"))
    }
  }

  // MARK: Flights

  private static func flight(_ day: Int, out: String?, landed: String? = nil, delay: Int = 0, _ more: String = "")
    -> String
  {
    """
    {"ident":"BAW117","ident_iata":"BA117","status":"x","cancelled":false,"diverted":false,"departure_delay":\(delay),
    "arrival_delay":\(delay),"scheduled_out":"2026-12-\(day)T15:05:00Z","actual_out":\(out.map { "\"\($0)\"" } ?? "null"),
    "estimated_out":"2026-12-\(day)T15:40:00Z","scheduled_in":"2026-12-\(day)T23:10:00Z","estimated_in":
    "2026-12-\(day)T23:45:00Z","actual_in":\(landed.map { "\"\($0)\"" } ?? "null"),"gate_origin":"B36","terminal_origin":
    "5","terminal_destination":"8","gate_destination":null,"origin":{"code":"EGLL","code_iata":"LHR","city":"London",
    "timezone":"Europe/London"},"destination":{"code_iata":"JFK","city":"New York","timezone":"America/New_York"}\(more)}
    """
  }

  private func answer(_ flights: String...) throws -> [FlightAware.Flight] {
    try JSONDecoder().decode(
      FlightAware.Answer.self, from: Data("{\"links\":null,\"flights\":[\(flights.joined(separator: ","))]}".utf8)
    ).flights
  }

  private let now = (try? Date("2026-12-23T19:00:00Z", strategy: .iso8601)) ?? .now

  @Test func theFlightInTheAirIsPicked() throws {
    let flights = try answer(
      Self.flight(24, out: nil), Self.flight(23, out: "2026-12-23T15:40:00Z", delay: 2100),
      Self.flight(22, out: "2026-12-22T15:05:00Z", landed: "2026-12-22T23:00:00Z"))
    let flying = try #require(FlightAware.pick(flights, day: nil, now: now))
    #expect(flying.scheduledOut == "2026-12-23T15:05:00Z")
    #expect(FlightAware.pick(flights, day: "2026-12-24", now: now)?.actualOut == nil)
    #expect(
      FlightAware.pick(flights, day: "2026-12-30", now: now) == nil && FlightAware.pick([], day: nil, now: now) == nil)
    let card = FlightAware.card(flying, clock: clock, now: now)
    #expect(card.title == "BA117 to New York" && card.spoken == "BA117 is 35 minutes late.")
    guard case .flight(let shown)? = card.blocks.first, case .facts(let facts)? = card.blocks.last else {
      Issue.record("no flight")
      return
    }
    // Each end on its own clock.
    #expect(shown.from == .init(code: "LHR", time: "15:40", was: "15:05"))
    #expect(shown.to == .init(code: "JFK", time: "18:45", was: "18:10") && shown.isTrouble)
    #expect(facts == [.init("Terminal", "8"), .init("Lands in", "4 h 45")])
  }

  /// Tomorrow's flight on time is no answer about today's, cancelled or landed.
  @Test func todaysFlightIsAnsweredFirst() throws {
    let off = Self.flight(23, out: nil).replacing("\"cancelled\":false", with: "\"cancelled\":true")
    let tomorrow = Self.flight(24, out: nil)
    let today = try #require(FlightAware.pick(try answer(off, tomorrow), day: nil, now: now))
    #expect(FlightAware.card(today, clock: clock, now: now).spoken == "BA117 is cancelled.")
    let late = now + 4.5 * 3600
    let landed = Self.flight(23, out: "2026-12-23T15:05:00Z", landed: "2026-12-23T23:10:00Z")
    let down = try #require(FlightAware.pick(try answer(landed, tomorrow), day: nil, now: late))
    #expect(FlightAware.card(down, clock: clock, now: late).spoken == "BA117 has landed.")
    let next = try #require(FlightAware.pick(try answer(tomorrow), day: nil, now: now))
    let card = FlightAware.card(next, clock: clock, now: now)
    #expect(card.title == "BA117 to New York, tomorrow" && card.spoken == "BA117 tomorrow is on time.")
  }

  /// Some flights are known only off the ground and back on it.
  @Test func aFlightWithOnlyRunwayTimesIsFound() throws {
    let flight = Self.flight(23, out: "2026-12-23T15:05:00Z").replacing("_out\"", with: "_off\"").replacing(
      "_in\"", with: "_on\"")
    let flying = try #require(FlightAware.pick(try answer(flight), day: "2026-12-23", now: now))
    #expect(flying.hasLeft && !flying.hasLanded && flying.lands != nil)
  }

  @Test func aCancelledFlightSaysSo() throws {
    var words = Self.flight(24, out: nil)
    words = words.replacing("\"cancelled\":false", with: "\"cancelled\":true")
    let card = FlightAware.card(try answer(words)[0], clock: clock, now: now)
    #expect(card.spoken == "BA117 tomorrow is cancelled." && card.summary.contains("cancelled"))
  }

  @Test func onlyTheFlightNumberIsAskedForAndTroublesArePlain() async throws {
    let url = try FlightAware.url("BA117/../x?", now: now)
    #expect(
      url.absoluteString.hasPrefix("https://aeroapi.flightaware.com/aeroapi/flights/BA117x?ident_type=designator&"))
    let maker = { (error: any Error) in WidgetMaker(fetch: { _ in Data() }, flights: { _ in throw error }) }
    await #expect(
      throws: WidgetTrouble("FlightAware didn’t take the key. You can change it in Settings, under Widgets.")
    ) {
      try await maker(URLError(.userAuthenticationRequired)).make(.flight("BA117", day: nil))
    }
    let keyless = WidgetMaker(fetch: { _ in Data() }, flights: WidgetMaker.flightAware { nil })
    await #expect(throws: WidgetTrouble.self) { try await keyless.make(.flight("BA117", day: nil)) }
  }

  // MARK: Tags and offers

  @Test func tagsAreRead() throws {
    #expect(try WidgetRequest(["timer": "9 min", "name": "Pasta"]) == .timer(.start(540), name: "Pasta"))
    #expect(try WidgetRequest(["timer": "stop"]) == .timer(.stop, name: nil))
    #expect(try WidgetRequest(["mac": "now"]) == .mac && WidgetRequest(["calendar": ""]) == .calendar(day: "today"))
    #expect(try WidgetRequest(["flight": "ba 117", "day": "tomorrow"]) == .flight("BA117", day: "tomorrow"))
    for bad in [["timer": "a while"], ["flight": "117"], ["flight": "London"]] {
      #expect(throws: WidgetTrouble.self) { try WidgetRequest(bad) }
    }
  }

  @Test func calendarStartsOffAndIsOffered() {
    let choices = WidgetChoices()
    #expect(!choices.isOn(.day) && choices.isOpen(.day) && WidgetCard.offer(.day)?.buttons.count == 2)
    #expect(choices.isOn(.timer) && choices.isOn(.list) && choices.isOn(.mac))
    // Without a key a click can't turn it on, so it goes to where one is typed.
    #expect(WidgetCard.offer(.flight, hasKey: false)?.buttons.first?.action == .settings(.flight))
    #expect(WidgetCard.offer(.flight)?.buttons.first?.action == .turnOn(.flight))
  }
}
