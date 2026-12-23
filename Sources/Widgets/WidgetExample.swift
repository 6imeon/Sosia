import Foundation

extension WidgetCard {
  /// A widget of this kind with made-up facts, for Settings.
  public static func example(_ kind: WidgetKind) -> WidgetCard {
    switch kind {
    case .weather:
      WidgetCard(
        "London",
        blocks: [
          .figure("12°", words: "Overcast\nFeels like 9°", symbol: .cloud),
          .facts([Fact("Wind", "12 mph"), Fact("Rain", "40%"), Fact("Low tonight", "6°")]),
          .line([Point("9am", 7), Point("12pm", 10), Point("3pm", 12), Point("6pm", 11), Point("9pm", 9)], unit: "°"),
          .days([
            Day("Thu", .rain, high: 13, low: 10), Day("Fri", .cloud, high: 14, low: 12),
            Day("Sat", .partly, high: 12, low: 6), Day("Sun", .sun, high: 8, low: 5),
          ]),
        ], source: "Weather by Open-Meteo")
    case .money:
      WidgetCard(
        "Pounds to euros", blocks: [.exchange(Exchange(amount: 250, from: "GBP", to: "EUR", rate: 1.1952))],
        source: "Daily rate by Frankfurter")
    case .written:
      WidgetCard(
        "Tent or van?",
        blocks: [
          .table(
            header: ["", "Tent", "Van"],
            rows: [["Cost a night", "£18", "£95"], ["Packs in", "40 min", "5 min"], ["In rain", "Damp", "Dry"]]),
          .words("Two nights or fewer: take the tent."),
        ])
    case .time:
      WidgetCard(
        "Right now",
        blocks: [
          .cities([
            City("London", TimeZone(identifier: "Europe/London") ?? .gmt),
            City("New York", TimeZone(identifier: "America/New_York") ?? .gmt),
            City("Tokyo", TimeZone(identifier: "Asia/Tokyo") ?? .gmt),
          ])
        ])
    }
  }
}
