import Foundation

/// A day in words.
nonisolated enum DayWords {
  /// "Fri 25 Dec 2026", with the time when there is one.
  static func said(_ when: (date: Date, isDay: Bool)) -> String {
    let style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.abbreviated).day().month(.abbreviated)
      .year()
    return when.date.formatted(when.isDay ? style : style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
  }
}
