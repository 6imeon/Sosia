import Foundation

/// A live widget the model asks for in a tag's attributes (plan 57): `<card weather="London" day="tomorrow"/>`.
public enum WidgetRequest: Sendable, Equatable {
  case weather(place: String, day: String?)
  case rain(place: String, day: String?)
  case money(amount: Double, from: String, to: String)
  /// The cities, and the ones whose time zone isn’t known.
  case time([WidgetCard.City], unknown: [String] = [])

  private static let names = ["weather", "rain", "money", "time"]

  /// Whether a tag with these attributes is live, so has no words of its own.
  public static func isLive(_ attributes: [String: String]) -> Bool { names.contains { attributes[$0] != nil } }

  public init(_ attributes: [String: String]) throws(WidgetTrouble) {
    let day = attributes["day"].map { plain($0) }
    if let place = attributes["weather"] {
      self = .weather(place: try Self.place(place), day: day)
    } else if let place = attributes["rain"] {
      self = .rain(place: try Self.place(place), day: day)
    } else if let words = attributes["money"] {
      self = try Self.money(words)
    } else if let words = attributes["time"] {
      self = try Self.time(words)
    } else {
      throw WidgetTrouble("I couldn’t make that widget.")
    }
  }

  public var kind: WidgetKind {
    switch self {
    case .weather, .rain: .weather
    case .money: .money
    case .time: .time
    }
  }

  /// What Sosia is doing while it fetches, for the pill.
  public var doing: String {
    switch self {
    case .weather, .rain: "Getting the weather"
    case .money: "Getting the rate"
    case .time: "Checking the time"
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
