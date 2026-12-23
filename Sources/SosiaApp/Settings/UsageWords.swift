import Brain
import Foundation

/// A plan's limit in words: "Weekly limit: 34% used", "Resets Sunday at 08:00".
struct UsageWords: Equatable {
  let title: String
  let detail: String?

  init(title: String, detail: String?) { (self.title, self.detail) = (title, detail) }

  init(_ window: UsageWindow, now: Date = Date(), timeZone: TimeZone = .current) {
    title =
      "\(window.name.prefix(1).uppercased() + window.name.dropFirst()) limit: \(Int((window.used * 100).rounded()))% used"
    detail = window.resetsAt.map { "Resets \(Self.day($0, now: now, timeZone: timeZone))" }
  }

  /// "at 21:30" today, "Sunday at 08:00" this week, otherwise "22 January".
  private static func day(_ date: Date, now: Date, timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_GB")
    formatter.timeZone = timeZone
    if calendar.isDate(date, inSameDayAs: now) {
      formatter.dateFormat = "'at' HH:mm"
    } else if date.timeIntervalSince(now) < 6 * 24 * 3600 {
      formatter.dateFormat = "EEEE 'at' HH:mm"
    } else {
      formatter.dateFormat = "d MMMM"
    }
    return formatter.string(from: date)
  }
}
