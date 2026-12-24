import EventKit
import Foundation

/// The owner's reminders and calendar (plan 73): what is on a day, and new ones. It never changes or deletes one.
public struct Planner: Sendable {
  /// A new reminder or event.
  public struct New: Sendable, Equatable {
    public enum Repeats: String, Sendable, CaseIterable { case daily, weekly, monthly, yearly }

    public var title: String
    public var notes: String?
    public var place: String?
    /// The list or calendar, by name. Nil: the owner's usual one.
    public var list: String?
    public var start: Date?
    public var end: Date?
    /// `start` is a day, with no time.
    public var isAllDay: Bool
    public var repeats: Repeats?

    public init(
      _ title: String, notes: String? = nil, place: String? = nil, list: String? = nil, start: Date? = nil,
      end: Date? = nil, isAllDay: Bool = false, repeats: Repeats? = nil
    ) {
      (self.title, self.notes, self.place, self.list) = (title, notes, place, list)
      (self.start, self.end, self.isAllDay, self.repeats) = (start, end, isAllDay, repeats)
    }
  }

  public struct Event: Sendable, Equatable {
    public var title: String
    public var place: String?
    public var start: Date
    public var end: Date
    public var isAllDay: Bool

    public init(title: String, place: String? = nil, start: Date, end: Date, isAllDay: Bool = false) {
      (self.title, self.place, self.start, self.end, self.isAllDay) = (title, place, start, end, isAllDay)
    }
  }

  /// Each gives the name of the list or calendar it went in.
  public var remind: @Sendable (New) async throws(HandsError) -> String
  public var add: @Sendable (New) async throws(HandsError) -> String
  public var events: @Sendable (DateInterval) async throws(HandsError) -> [Event]

  public init(
    remind: @escaping @Sendable (New) async throws(HandsError) -> String,
    add: @escaping @Sendable (New) async throws(HandsError) -> String,
    events: @escaping @Sendable (DateInterval) async throws(HandsError) -> [Event]
  ) {
    (self.remind, self.add, self.events) = (remind, add, events)
  }

  public static let apple = Planner(
    remind: { new async throws(HandsError) in try await saveReminder(new) },
    add: { new async throws(HandsError) in try await saveEvent(new) },
    events: { day async throws(HandsError) in try await read(day) })

  /// "2026-12-25" or "2026-12-25T09:00", on this Mac's clock. Nil: not one of those, or no such day.
  public static func time(_ text: String, calendar: Calendar = .current) -> (date: Date, isDay: Bool)? {
    guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::\d{2})?)?/) else {
      return nil
    }
    let parts = DateComponents(
      year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: match.4.flatMap { Int($0) } ?? 0,
      minute: match.5.flatMap { Int($0) } ?? 0)
    guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
    return (date, match.4 == nil)
  }

  // MARK: Apple's

  /// Has macOS ask the owner, unless it has.
  public static func ask() async {
    let store = EKEventStore()
    _ = try? await store.requestFullAccessToReminders()
    _ = try? await store.requestFullAccessToEvents()
  }

  private static func allowed(_ kind: EKEntityType, _ store: EKEventStore) async throws(HandsError) {
    if EKEventStore.authorizationStatus(for: kind) == .fullAccess { return }
    let isAllowed =
      kind == .reminder ? try? await store.requestFullAccessToReminders() : try? await store.requestFullAccessToEvents()
    guard isAllowed == true else {
      throw .failed(
        "macOS doesn't let Sosia use \(kind == .reminder ? "Reminders" : "the calendar"); the user can allow it in "
          + "System Settings → Privacy & Security")
    }
  }

  /// The list or calendar by its name, or the owner's usual one.
  private static func place(_ name: String?, _ kind: EKEntityType, _ store: EKEventStore) throws(HandsError)
    -> EKCalendar
  {
    let all = store.calendars(for: kind).filter(\.allowsContentModifications)
    guard let name else {
      let usual = kind == .reminder ? store.defaultCalendarForNewReminders() : store.defaultCalendarForNewEvents
      guard let place = usual ?? all.first else { throw .notFound("there is no list to put it in") }
      return place
    }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    guard let place = all.first(where: { $0.title.compare(name, options: options) == .orderedSame }) else {
      throw .notFound("no list called \(name); there are: \(all.map(\.title).joined(separator: ", "))")
    }
    return place
  }

  private static func rule(_ repeats: New.Repeats?) -> EKRecurrenceRule? {
    let often: EKRecurrenceFrequency? =
      switch repeats {
      case .daily: .daily
      case .weekly: .weekly
      case .monthly: .monthly
      case .yearly: .yearly
      case nil: nil
      }
    return often.map { EKRecurrenceRule(recurrenceWith: $0, interval: 1, end: nil) }
  }

  @concurrent private static func saveReminder(_ new: New) async throws(HandsError) -> String {
    let store = EKEventStore()
    try await allowed(.reminder, store)
    let reminder = EKReminder(eventStore: store)
    reminder.calendar = try place(new.list, .reminder, store)
    (reminder.title, reminder.notes) = (new.title, new.notes)
    if let start = new.start {
      let units: Set<Calendar.Component> =
        new.isAllDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
      reminder.dueDateComponents = Calendar.current.dateComponents(units, from: start)
      if !new.isAllDay { reminder.addAlarm(EKAlarm(absoluteDate: start)) }
      if let rule = rule(new.repeats) { reminder.addRecurrenceRule(rule) }
    }
    do { try store.save(reminder, commit: true) } catch { throw .failed("Reminders didn't keep it") }
    return reminder.calendar.title
  }

  @concurrent private static func saveEvent(_ new: New) async throws(HandsError) -> String {
    let store = EKEventStore()
    try await allowed(.event, store)
    guard let start = new.start else { throw .failed("an event needs a time") }
    let event = EKEvent(eventStore: store)
    event.calendar = try place(new.list, .event, store)
    (event.title, event.notes, event.location) = (new.title, new.notes, new.place)
    (event.startDate, event.isAllDay) = (start, new.isAllDay)
    event.endDate = new.end ?? (new.isAllDay ? start : start.addingTimeInterval(3600))
    if let rule = rule(new.repeats) { event.addRecurrenceRule(rule) }
    do { try store.save(event, span: .futureEvents, commit: true) } catch {
      throw .failed("the calendar didn't keep it")
    }
    return event.calendar.title
  }

  @concurrent private static func read(_ day: DateInterval) async throws(HandsError) -> [Event] {
    let store = EKEventStore()
    try await allowed(.event, store)
    // The events are read through their store, so it has to outlast them.
    return withExtendedLifetime(store) {
      store.events(matching: store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil))
        .filter { event in
          event.status != .canceled
            && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true
        }
        .sorted { $0.startDate < $1.startDate }
        .map {
          Event(
            title: $0.title ?? "Busy", place: $0.location, start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay)
        }
    }
  }
}
