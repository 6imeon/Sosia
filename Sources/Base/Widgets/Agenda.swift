import EventKit

/// A day's events (plan 59). They are read and drawn on this Mac: the model hears only how many there are.
public struct Diary: Sendable {
  /// The events of a day, from its start to its end.
  var events: @Sendable (_ day: DateInterval) async throws -> [Entry]

  struct Entry: Sendable, Equatable {
    var title: String
    var place: String?
    var start: Date
    var end: Date
    var isAllDay = false
    var colour: UInt32 = 0x8FB8FF
  }

  public static let apple = Diary { try await read($0) }

  /// Off the maker's actor: a big calendar can be slow to read, and other widgets don't wait for it.
  @concurrent private static func read(_ day: DateInterval) async throws -> [Entry] {
    try await ask()
    let store = EKEventStore()
    // The events are read through their store, so it has to outlast them.
    return withExtendedLifetime(store) {
      store.events(matching: store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil))
        .filter { $0.status != .canceled && !isDeclined($0) }.map { event in
          Entry(
            title: event.title ?? "Busy", place: event.location, start: event.startDate, end: event.endDate,
            isAllDay: event.isAllDay, colour: event.calendar.map { rgb($0.cgColor) } ?? 0x8FB8FF)
        }
    }
  }

  private static func isDeclined(_ event: EKEvent) -> Bool {
    event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true
  }

  /// Has macOS ask the owner, unless it has.
  public static func ask() async throws {
    if EKEventStore.authorizationStatus(for: .event) == .fullAccess { return }
    guard (try? await EKEventStore().requestFullAccessToEvents()) == true else {
      throw WidgetTrouble(
        "macOS doesn’t let Sosia see your calendar. You can change that in System Settings, under Privacy & "
          + "Security, Calendars.")
    }
  }

  private static func rgb(_ colour: CGColor?) -> UInt32 {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let parts = colour?.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3
    else { return 0x8FB8FF }
    return parts.prefix(3).reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
  }

  // MARK: - The card

  static func card(_ entries: [Entry], _ day: DateInterval, title: String, clock: HourWords, now: Date) -> WidgetCard {
    let zone = Calendar.current.timeZone
    let sorted = entries.sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    let events = sorted.prefix(most).map { entry in
      WidgetCard.Event(
        time: entry.isAllDay ? "All day" : entry.start < day.start ? "" : clock.time(entry.start, in: zone),
        title: plain(entry.title, limit: 80),
        detail: entry.place.map { plain($0, limit: 60) }.flatMap { $0.isEmpty ? nil : $0 }
          ?? (entry.isAllDay ? nil : Trip.minutes(max(1, Int(entry.end.timeIntervalSince(entry.start) / 60)))),
        colour: entry.colour, isPast: entry.end <= now)
    }
    let count = entries.count == 0 ? "nothing" : entries.count == 1 ? "one thing" : "\(entries.count) things"
    var blocks: [WidgetCard.Block] = events.isEmpty ? [.words("Nothing in your calendar.")] : [.events(Array(events))]
    if entries.count > most { blocks.append(.words("and \(entries.count - most) more")) }
    var card = WidgetCard(
      title.capitalisedFirst, blocks: blocks,
      buttons: [.init("Open Calendar", .open(URL(filePath: "/System/Applications/Calendar.app")))],
      // No times: what is said can reach the model, when the owner cuts in.
      spoken: "You have \(count) \(title).",
      summary: "the user's calendar \(title): \(count), which only the card names")
    card.stay = .glance
    card.subject = .day(Calendar.current.component(.day, from: day.start))
    return card
  }

  private static let most = 8
}
