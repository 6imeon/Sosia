import Foundation

/// The time in other places, from the Mac's clock (plan 57).
public enum WorldTime {
  /// `unknown` are places asked for whose time zone it can't tell.
  static func widget(_ cities: [WidgetCard.City], unknown: [String] = [], now: Date = .now) -> WidgetCard {
    let missing = unknown.isEmpty ? nil : "I don’t know the time in \(list(unknown))."
    let said = cities.map { "\(clock(now, in: $0.zone)) on \(weekday(now, in: $0.zone)) in \($0.name)" }
    return WidgetCard(
      cities.count == 1 ? "Right now in \(cities[0].name)" : "Right now",
      blocks: [.cities(cities)] + (missing.map { [.words($0)] } ?? []),
      spoken: "It’s \(list(said.prefix(3)))." + (missing.map { " \($0)" } ?? ""),
      summary: "a clock that keeps time. When it opened it was " + said.joined(separator: "; ")
        + (missing.map { ". \($0)" } ?? ""))
  }

  private static func list(_ words: some Sequence<String>) -> String {
    Array(words).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
  }

  public static func clock(_ date: Date, in zone: TimeZone) -> String {
    var style = Date.FormatStyle(date: .omitted, time: .shortened)
    style.timeZone = zone
    return date.formatted(style)
  }

  public static func weekday(_ date: Date, in zone: TimeZone) -> String {
    var style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide)
    style.timeZone = zone
    return date.formatted(style)
  }
}
