import Foundation

/// When a trip leaves or has to be there, as it was asked for: "tomorrow 09:00" (plan 62). The hour is the place's own.
public struct TripTime: Sendable, Equatable {
  var day: String?
  var hour: Int?
  var minute = 0
  var isArrival = false

  /// The same as a moment, for the services.
  struct Moment: Sendable, Equatable {
    var at: Date
    var isArrival = false
  }

  /// `leave="tomorrow 09:00"`, `arrive="2026-12-28 17:30"` or `day="Saturday"`. Nil when none is there: now.
  init?(_ attributes: [String: String]) throws(WidgetTrouble) {
    let arrive = attributes["arrive"]
    guard let words = arrive ?? attributes["leave"] ?? attributes["day"] else { return nil }
    isArrival = arrive != nil
    // "2026-12-24T09:30" too, but the T of Tuesday is its own.
    for part in plain(words).replacing(/(\d)T(\d)/, with: { "\($0.1) \($0.2)" }).split(separator: " ") {
      if part.contains(":") {
        let numbers = part.split(separator: ":").prefix(2).map { Int($0) }
        guard numbers.count == 2, let hour = numbers[0], let minute = numbers[1], (0...23).contains(hour),
          (0...59).contains(minute)
        else { throw Self.unclear }
        (self.hour, self.minute) = (hour, minute)
      } else if let usual = Self.usual[part.lowercased()] {
        hour = hour ?? usual
        if part.lowercased() == "tonight" { day = "today" }
      } else {
        day = String(part)
      }
    }
    // A tag may keep its day apart from its hour.
    if day == nil { day = attributes["day"].map { plain($0) }.flatMap { $0.isEmpty ? nil : $0 } }
    if day == nil, hour == nil { return nil }
  }

  private static let unclear = WidgetTrouble("What time do you mean?")

  /// The hour a part of the day starts at, when no hour is given.
  private static let usual = ["morning": 8, "afternoon": 13, "evening": 18, "tonight": 19]

  /// Nil for now. A day with no hour is for leaving at eight, whatever was said of arriving: "in York on Saturday" is no
  /// early start. An hour with no day is the next one, and a weekday whose hour has gone is next week's.
  func moment(in zone: TimeZone, now: Date) throws(WidgetTrouble) -> Moment? {
    guard let (day, title) = WidgetMaker.day(day ?? "today", now: now, in: zone) else {
      throw WidgetTrouble("Which day do you mean?")
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    if hour == nil, day.start <= now, now < day.end { return nil }
    guard var at = calendar.date(bySettingHour: hour ?? 8, minute: minute, second: 0, of: day.start) else {
      throw Self.unclear
    }
    let isArrival = isArrival && hour != nil
    // Up to an hour ago is now.
    if !isArrival, at <= now, now.timeIntervalSince(at) < 3600 { return nil }
    if at < now {
      let isWeekday = title.hasPrefix("on ") && self.day?.contains(where: \.isNumber) == false
      guard self.day == nil || isWeekday else { throw WidgetTrouble("That time has gone.") }
      at = calendar.date(byAdding: .day, value: isWeekday ? 7 : 1, to: at) ?? at
    }
    return Moment(at: at, isArrival: isArrival)
  }

  /// The best of several, with its times: soon there and not long on the way, so a night of buses loses to the morning's
  /// train. To arrive by a time, it is the one that leaves late and is there in time.
  static func best<Journey>(
    _ journeys: [Journey], _ moment: Moment?, times: (Journey) -> (start: Date, end: Date)?
  ) -> (journey: Journey, start: Date, end: Date)? {
    let timed = journeys.compactMap { journey in
      times(journey).map { (journey: journey, start: $0.start, end: $0.end) }
    }
    let seconds = { (date: Date) in date.timeIntervalSinceReferenceDate }
    guard let moment, moment.isArrival else {
      return timed.min { 2 * seconds($0.end) - seconds($0.start) < 2 * seconds($1.end) - seconds($1.start) }
    }
    return timed.filter { $0.end <= moment.at }.min {
      seconds($0.end) - 2 * seconds($0.start) < seconds($1.end) - 2 * seconds($1.start)
    }
  }

  /// "", "tomorrow", "on Saturday" or "on 28 December": the day a train leaves, when it isn't today.
  static func dayWords(_ date: Date, in zone: TimeZone, now: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
      ).day ?? 0
    if days <= 0 { return "" }
    if days == 1 { return "tomorrow" }
    let style = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: zone)
    return "on " + date.formatted(days < 7 ? style.weekday(.wide) : style.day().month(.wide))
  }
}
