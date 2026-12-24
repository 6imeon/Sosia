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
    case .trip:
      WidgetCard("King’s Cross to Tower Bridge", blocks: [.trip(.example)])
    case .location:
      WidgetCard(
        "Yes, from about 3pm",
        blocks: [
          .chances([
            Point("12pm", 10), Point("1pm", 15), Point("2pm", 30), Point("3pm", 60), Point("4pm", 80), Point("5pm", 70),
          ])
        ], source: "Chance of rain here. Weather by Open-Meteo")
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

extension Trip {
  /// Made up, and with no map: drawing one would ask Apple.
  static var example: Trip {
    var tube = Way(.tube, minutes: 31)
    tube.details = ["23:15 to 23:46", "£3.00"]
    tube.legs = [
      Leg(name: "Walk", minutes: 6, words: "to King’s Cross St. Pancras"),
      Leg(name: "Circle line", minutes: 14, words: "6 stops, to Tower Hill", colour: 0xFFD300),
      Leg(name: "Walk", minutes: 11, words: "to Tower Bridge"),
    ]
    tube.source = TfL.source
    let place = Place("King’s Cross", latitude: 0, longitude: 0)
    return Trip(
      from: place, to: Place("Tower Bridge", latitude: 0, longitude: 0),
      ways: [tube, Way(.bus, minutes: 45), Way(.cycle, minutes: 22), Way(.walk, minutes: 81)], chosen: .tube)
  }
}
