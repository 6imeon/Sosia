// The reset time is adapted from Lathe: shell/Sources/LatheCore/ClaudePlanState.swift, spoken as "at 21:30" or
// "on Sat 26 Sep at 08:00".
import Foundation

/// A plan's used-up limit, and when it starts afresh, as Sosia says it.
enum LimitWords {
  /// Never retried: a plan's window resets in hours or days.
  static func usedUp(_ maker: String, _ usage: PlanUsage?, timeZone: TimeZone = .current) -> String {
    let words = "Your \(maker) plan's \(usage?.windowWords ?? "usage") limit is used up."
    guard let reset = usage?.resetsAt else { return words }
    return "\(words) It resets \(spoken(reset, timeZone: timeZone))."
  }

  /// "at 21:30" today, otherwise "on Sat 26 Sep at 08:00".
  static func spoken(_ date: Date, now: Date = Date(), timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_GB")
    formatter.timeZone = timeZone
    formatter.dateFormat = "HH:mm"
    let time = formatter.string(from: date)
    if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
    formatter.dateFormat = "EEE d MMM"
    return "on \(formatter.string(from: date)) at \(time)"
  }
}
