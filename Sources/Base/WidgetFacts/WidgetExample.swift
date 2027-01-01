import Foundation

extension WidgetCard {
  /// A widget of this kind with made-up facts, for Settings.
  public static func example(_ kind: WidgetKind) -> WidgetCard {
    var card = parts(kind)
    switch kind {
    case .weather: card.subject = .sky(.cloud, isDay: true)
    case .location: card.subject = .sky(.rain, isDay: true)
    case .day: card.subject = .day(24)
    default: break
    }
    return card
  }

  private static func parts(_ kind: WidgetKind) -> WidgetCard {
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
    case .news:
      // Made up, so it is nobody's paper.
      WidgetCard(
        "Your morning paper",
        blocks: [
          .paper(
            .init(
              name: "Your morning paper", day: .now,
              stories: [
                ("Night trains are back, and nearly full", "Seats to Vienna sold out in a day.", 12),
                ("Wind farms sell power a year ahead", "", 40), ("A third chip plant for Wales", "", 65),
                ("First-time buyers return", "", 130), ("The otters have moved in upstream", "", 190),
              ].compactMap { title, line, minutes in
                URL(string: "https://example.com").map {
                  Story(title: title, line: line, at: .now.addingTimeInterval(-60 * Double(minutes)), page: $0)
                }
              }))
        ], source: "Stories open in your browser")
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
    case .flight:
      WidgetCard(
        "SO 204 to New York",
        blocks: [
          .flight(
            .init(
              status: "35 minutes late", isTrouble: true, from: .init(code: "LHR", time: "15:40", was: "15:05"),
              to: .init(code: "JFK", time: "18:45", was: "18:10"))),
          .facts([Fact("Terminal", "5"), Fact("Gate", "B36"), Fact("Lands in", "4 h 20")]),
        ], source: FlightAware.source)
    case .fares:
      WidgetCard(
        "London to New York, 10 to 17 February",
        blocks: [
          .fares([
            Fare(price: "£361", airline: "Aer Lingus", detail: "One stop, return, 10 to 17 February", site: "Kayak"),
            Fare(
              price: "£412", airline: "British Airways", detail: "Direct, return, 8 to 15 February", site: "Skyscanner"),
            Fare(
              price: "£438", airline: "Virgin Atlantic", detail: "Direct, return, 10 to 17 February", site: "Expedia"),
          ])
        ],
        buttons: URL(string: "https://www.google.com/travel/flights").map {
          [.init("Google Flights", .open($0), isMain: true)]
        }
          ?? [], source: Fares.source)
    case .timer:
      {
        var timer = Countdown("Pasta", 540)
        timer.pause()
        timer.pausedLeft = 402
        var card = timer.card()
        card.buttons[0] = .init("Pause", .timer(.pause))
        return card
      }()
    case .list:
      WidgetCard(
        "Packing for two nights",
        blocks: [
          .ticks([
            Tick(id: 0, words: "Passport", isDone: true), Tick(id: 1, words: "Charger and adaptor", isDone: true),
            Tick(id: 2, words: "Two shirts", isDone: false), Tick(id: 3, words: "Rain jacket", isDone: false),
            Tick(id: 4, words: "Headphones", isDone: false),
          ])
        ])
    case .mac:
      ThisMac(
        battery: 81, free: 212_000_000_000, awake: 6 * 86400,
        apps: [("Chrome", 6_549_825_126), ("Code", 3_435_973_837), ("Spotify", 858_993_459)]
      ).card
    case .day:
      WidgetCard(
        "Today",
        blocks: [
          .events([
            Event(time: "09:30", title: "Team catch-up", detail: "30 min", colour: 0x8FB8FF, isPast: true),
            Event(time: "13:00", title: "Lunch with Sam", detail: "Borough Market", colour: 0x7FDDA0, isPast: false),
            Event(time: "15:30", title: "Dentist", detail: "1 h", colour: 0xFFB86B, isPast: false),
          ])
        ], buttons: [.init("Open Calendar", .open(URL(filePath: "/System/Applications/Calendar.app")))])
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
  /// Made up, and its map too: a real one would ask Apple.
  static var example: Trip {
    var tube = Way(.tube, minutes: 31)
    tube.details = ["23:15 to 23:46", "£3.00"]
    tube.legs = [
      Leg(name: "Walk", minutes: 6, words: "to King’s Cross St. Pancras"),
      Leg(name: "Circle line", minutes: 14, words: "6 stops, to Tower Hill", colour: 0xFFD300),
      Leg(name: "Walk", minutes: 11, words: "to Tower Bridge"),
    ]
    let points = [
      [CGPoint(x: 96, y: 146), CGPoint(x: 106, y: 142)],
      [(106, 142), (150, 98), (176, 88), (214, 84), (244, 72), (256, 54)].map { CGPoint(x: $0.0, y: $0.1) },
      [CGPoint(x: 256, y: 54), CGPoint(x: 262, y: 24)],
    ]
    // Only so that it has lines: the picture is drawn from the points.
    for index in tube.legs.indices {
      tube.legs[index].line = Array(repeating: Spot(latitude: 0, longitude: 0), count: 2)
    }
    tube.map = AppleMaps.sketch(zip(tube.legs, points).map { (leg: $0, points: $1) })
    tube.source = TfL.source
    let place = Place("King’s Cross", latitude: 0, longitude: 0)
    return Trip(
      from: place, to: Place("Tower Bridge", latitude: 0, longitude: 0),
      ways: [tube, Way(.bus, minutes: 45), Way(.cycle, minutes: 22), Way(.walk, minutes: 81)], chosen: .tube)
  }
}
