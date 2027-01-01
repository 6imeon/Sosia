import Foundation

/// A live widget the model asks for in a tag's attributes (plan 57): `<card weather="London" day="tomorrow"/>`.
public enum WidgetRequest: Sendable, Equatable {
  case weather(place: String, day: String?)
  case rain(place: String, day: String?)
  case money(amount: Double, from: String, to: String)
  /// The cities, and the ones whose time zone isn’t known.
  case time([WidgetCard.City], unknown: [String] = [])
  case trip(from: String, to: String, by: Trip.Way.Kind?, time: TripTime? = nil)
  case departures(place: String, by: Trip.Way.Kind?)
  case timer(Countdown.Ask, name: String?)
  case mac
  /// "today", "tomorrow", a weekday or a date.
  case calendar(day: String)
  /// `BA117`, and the date it leaves as 2027-02-10.
  case flight(String, day: String?)
  case fares(FareAsk)
  case news(NewsAsk)

  private static let names = [
    "weather", "rain", "money", "time", "to", "departures", "timer", "mac", "calendar", "flight", "fares", "news",
  ]

  /// Whether a tag with these attributes is live, so has no words of its own.
  public static func isLive(_ attributes: [String: String]) -> Bool { names.contains { attributes[$0] != nil } }

  public init(_ attributes: [String: String]) throws(WidgetTrouble) {
    let day = attributes["day"].map { plain($0) }
    if let source = attributes["news"] {
      self = .news(NewsAsk(source: source, about: attributes["about"]))
    } else if let place = attributes["weather"] {
      self = .weather(place: try Self.place(place), day: day)
    } else if let place = attributes["rain"] {
      self = .rain(place: try Self.place(place), day: day)
    } else if let words = attributes["money"] {
      self = try Self.money(words)
    } else if let words = attributes["time"] {
      self = try Self.time(words)
    } else if let words = attributes["timer"] {
      guard let ask = Countdown.Ask(words: words) else { throw WidgetTrouble("How long should the timer be?") }
      self = .timer(ask, name: attributes["name"].map { plain($0, limit: 40) }.flatMap { $0.isEmpty ? nil : $0 })
    } else if attributes["mac"] != nil {
      self = .mac
    } else if let when = attributes["calendar"] {
      self = .calendar(day: plain(when).isEmpty ? "today" : plain(when))
    } else if let flight = attributes["flight"] {
      let code = flight.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.uppercased()
      guard (3...8).contains(code.count), code.contains(where: \.isNumber), code.contains(where: \.isLetter) else {
        throw WidgetTrouble("Which flight do you mean?")
      }
      self = .flight(code, day: day)
    } else if let from = attributes["fares"] {
      guard let to = attributes["to"] else { throw WidgetTrouble("Where would you fly to?") }
      self = .fares(
        try FareAsk(
          from: try Self.place(from), to: try Self.place(to), out: plain(attributes["out"] ?? ""),
          back: attributes["back"].map { plain($0) }))
    } else if let to = attributes["to"] {
      guard let from = attributes["from"] else { throw WidgetTrouble("Where does the trip start?") }
      let (start, end) = (try Self.place(from), try Self.place(to))
      guard start.lowercased() != end.lowercased() else { throw WidgetTrouble("That starts and ends in one place.") }
      self = .trip(
        from: start, to: end, by: attributes["by"].flatMap { Trip.Way.Kind(words: $0) }, time: try TripTime(attributes))
    } else if let place = attributes["departures"] {
      self = .departures(place: try Self.place(place), by: attributes["by"].flatMap { Trip.Way.Kind(words: $0) })
    } else {
      throw WidgetTrouble("I couldn’t make that widget.")
    }
  }

  public var kind: WidgetKind {
    switch self {
    case .weather, .rain: .weather
    case .news: .news
    case .money: .money
    case .time: .time
    case .trip, .departures: .trip
    case .timer: .timer
    case .mac: .mac
    case .calendar: .day
    case .flight: .flight
    case .fares: .fares
    }
  }

  /// Every kind that has to be on for it: "here" needs My location too.
  public var needs: [WidgetKind] {
    let places: [String] =
      switch self {
      case .weather(let place, _), .rain(let place, _), .departures(let place, _): [place]
      case .trip(let from, let to, _, _): [from, to]
      case .money, .time, .timer, .mac, .calendar, .flight, .fares, .news: []
      }
    return [kind] + (places.contains(where: Place.isHere) ? [.location] : [])
  }

  /// What Sosia is doing while it fetches, for the pill.
  public var doing: String {
    switch self {
    case .weather, .rain: "Getting the weather"
    case .news: "Getting the headlines"
    case .money: "Getting the rate"
    case .time: "Checking the time"
    case .trip: "Finding the way"
    case .departures: "Checking departures"
    case .timer: "Setting the timer"
    case .mac: "Checking this Mac"
    case .calendar: "Reading your calendar"
    case .flight: "Checking the flight"
    case .fares: "Looking for fares"
    }
  }

  private static func place(_ words: String) throws(WidgetTrouble) -> String {
    let place = plain(words)
    guard place.contains(where: \.isLetter) else { throw WidgetTrouble("Which place do you mean?") }
    return place
  }

  /// `250 GBP EUR`, or `GBP EUR` for one.
  private static func money(_ words: String) throws(WidgetTrouble) -> WidgetRequest {
    let parts = words.split { $0.isWhitespace || $0 == "," && !words.contains(" ") }.map { $0.uppercased() }
    let codes = parts.filter { $0.count == 3 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
    guard codes.count == 2, codes[0] != codes[1] else { throw WidgetTrouble("Which two currencies do you mean?") }
    let amount = parts.lazy.compactMap { WidgetLines.number($0[...]) }.first ?? 1
    guard amount > 0 else { throw WidgetTrouble("I can only change an amount above nothing.") }
    return .money(amount: amount, from: codes[0], to: codes[1])
  }

  /// `Tokyo Asia/Tokyo; San Francisco America/Los_Angeles`. A city the Mac knows needs no zone.
  private static func time(_ words: String) throws(WidgetTrouble) -> WidgetRequest {
    var unknown: [String] = []
    let asked = words.split(separator: ";").prefix(6).map { $0.trimmingCharacters(in: .whitespaces) }
    let cities = asked.filter { !$0.isEmpty }.compactMap { part -> WidgetCard.City? in
      let parts = part.split(separator: " ")
      if parts.count > 1, let last = parts.last, last.contains("/"), let zone = TimeZone(identifier: String(last)) {
        return WidgetCard.City(plain(parts.dropLast().joined(separator: " ")), zone)
      }
      if let city = known(part) { return city }
      unknown.append(plain(part))
      return nil
    }
    guard !cities.isEmpty else { throw WidgetTrouble("I don’t know the time there.") }
    return .time(cities, unknown: unknown)
  }

  private static func known(_ city: String) -> WidgetCard.City? {
    let ending = "/" + city.replacing(" ", with: "_").lowercased()
    let identifier = TimeZone.knownTimeZoneIdentifiers.first {
      ("/" + $0.lowercased()).hasSuffix(city.contains("/") ? "/" + city.lowercased() : ending)
    }
    guard !city.isEmpty, let identifier, let zone = TimeZone(identifier: identifier) else { return nil }
    let name = identifier.split(separator: "/").last.map { String($0).replacing("_", with: " ") } ?? city
    return WidgetCard.City(name, zone)
  }
}
