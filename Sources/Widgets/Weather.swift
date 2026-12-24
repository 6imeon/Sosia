import Foundation

/// A place the weather service knows.
struct WeatherPlace: Decodable, Equatable {
  let name: String
  let latitude: Double
  let longitude: Double
  let country: String?
  let region: String?
  let countryCode: String?
  /// What the card calls it, when that has to be more than its name.
  var title: String?

  enum CodingKeys: String, CodingKey {
    case name, latitude, longitude, country
    case region = "admin1"
    case countryCode = "country_code"
  }

  struct Answer: Decodable { let results: [WeatherPlace]? }

  /// The service looks up one name, so what follows a comma ("Paris, Texas") picks among its answers.
  static func url(_ words: String) throws -> URL {
    let name = words.split(separator: ",").first.map(String.init) ?? words
    return try WebFetch.url(
      "https://geocoding-api.open-meteo.com/v1/search",
      [("name", name.trimmingCharacters(in: .whitespaces)), ("count", "10"), ("language", "en"), ("format", "json")])
  }

  /// The first that is where the words say. When none is, the likeliest, with where it is in its title so a wrong one shows.
  static func pick(_ words: String, from places: [WeatherPlace]) -> WeatherPlace? {
    let wanted = words.split(separator: ",").dropFirst().map {
      let word = $0.trimmingCharacters(in: .whitespaces).lowercased()
      return states[word] ?? word
    }
    let right = places.first { place in
      let known = [place.country, place.region, place.countryCode].compactMap { $0?.lowercased() }
      return wanted.allSatisfy { word in
        known.contains(word) || known.contains(where: { word.count > 2 && $0.contains(word) })
          || (word == "uk" && place.countryCode == "GB")
          || (["usa", "united states of america"].contains(word) && place.countryCode == "US")
      }
    }
    if let right { return right }
    guard var likely = places.first else { return nil }
    likely.title = [likely.name, likely.region ?? likely.country].compactMap { $0 }.map { plain($0) }
      .joined(separator: ", ")
    return likely
  }

  /// The service gives American states in full. "DE", "IN" and the like are countries too, but after a town's name
  /// Americans mean the state.
  private static let states: [String: String] = {
    let list =
      "al alabama,ak alaska,az arizona,ar arkansas,ca california,co colorado,ct connecticut,de delaware,fl florida,"
      + "ga georgia,hi hawaii,id idaho,il illinois,in indiana,ia iowa,ks kansas,ky kentucky,la louisiana,me maine,"
      + "md maryland,ma massachusetts,mi michigan,mn minnesota,ms mississippi,mo missouri,mt montana,ne nebraska,"
      + "nv nevada,nh new hampshire,nj new jersey,nm new mexico,ny new york,nc north carolina,nd north dakota,"
      + "oh ohio,ok oklahoma,or oregon,pa pennsylvania,ri rhode island,sc south carolina,sd south dakota,"
      + "tn tennessee,tx texas,ut utah,vt vermont,va virginia,wa washington,wv west virginia,wi wisconsin,wy wyoming"
    return list.split(separator: ",").reduce(into: [:]) { states, pair in
      states[String(pair.prefix(2))] = String(pair.dropFirst(3))
    }
  }()

  /// Degrees and miles as people there use them.
  var units: WeatherUnits {
    switch countryCode {
    case "US", "BS", "BZ", "KY", "PW", "FM", "MH", "LR", "PR", "GU", "VI", "AS", "MP": .fahrenheitMiles
    case "GB": .celsiusMiles
    default: .celsiusKilometres
    }
  }
}

enum WeatherUnits: Equatable {
  case celsiusKilometres, celsiusMiles, fahrenheitMiles

  var temperature: String { self == .fahrenheitMiles ? "fahrenheit" : "celsius" }
  var speed: String { self == .celsiusKilometres ? "kmh" : "mph" }
  var speedWords: String { self == .celsiusKilometres ? "km/h" : "mph" }
}

/// A forecast from Open-Meteo, and the widgets made from it (plan 57). Its times are the place's own, as written.
struct Forecast: Decodable, Equatable {
  struct Now: Decodable, Equatable {
    let time: String
    let temperature: Double
    let feels: Double
    let code: Int
    let wind: Double
    let isDay: Int

    private enum CodingKeys: String, CodingKey {
      case time
      case temperature = "temperature_2m"
      case feels = "apparent_temperature"
      case code = "weather_code"
      case wind = "wind_speed_10m"
      case isDay = "is_day"
    }
  }
  struct Hours: Decodable, Equatable {
    let time: [String]
    let temperature: [Double?]
    let rain: [Double?]

    private enum CodingKeys: String, CodingKey {
      case time
      case temperature = "temperature_2m"
      case rain = "precipitation_probability"
    }
  }
  struct Days: Decodable, Equatable {
    let time: [String]
    let code: [Int?]
    let high: [Double?]
    let low: [Double?]
    let rain: [Double?]
    let wind: [Double?]

    private enum CodingKeys: String, CodingKey {
      case time
      case code = "weather_code"
      case high = "temperature_2m_max"
      case low = "temperature_2m_min"
      case rain = "precipitation_probability_max"
      case wind = "wind_speed_10m_max"
    }
  }

  let current: Now
  let hourly: Hours
  let daily: Days

  static let source = "Weather by Open-Meteo"

  static func url(_ place: WeatherPlace) throws -> URL {
    try WebFetch.url(
      "https://api.open-meteo.com/v1/forecast",
      [
        ("latitude", String(format: "%.2f", place.latitude)), ("longitude", String(format: "%.2f", place.longitude)),
        ("current", "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"),
        ("hourly", "temperature_2m,precipitation_probability"),
        (
          "daily",
          "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max"
        ),
        ("forecast_days", "8"), ("timezone", "auto"), ("temperature_unit", place.units.temperature),
        ("wind_speed_unit", place.units.speed),
      ])
  }

  // MARK: - Its hours

  struct Hour: Equatable {
    /// Its place in the list, so hours past midnight keep counting.
    let index: Int
    let clock: Int
    let temperature: Double
    let rain: Double
  }

  var hours: [Hour] {
    let count = min(hourly.time.count, hourly.temperature.count, hourly.rain.count)
    return (0..<count).compactMap { index in
      guard let clock = Self.clock(hourly.time[index]), let temperature = hourly.temperature[index] else {
        return nil
      }
      return Hour(
        index: index, clock: clock, temperature: temperature, rain: hourly.rain[index] ?? 0)
    }
  }

  /// From this hour on.
  var coming: [Hour] {
    let now = hourly.time.firstIndex { $0.prefix(13) == current.time.prefix(13) } ?? 0
    return hours.filter { $0.index >= now }
  }

  private static func clock(_ time: String) -> Int? {
    guard time.count >= 13 else { return nil }
    return Int(time.dropFirst(11).prefix(2))
  }

  // MARK: - Its days

  /// Which day the owner means: "today", "tomorrow morning", "this weekend", a weekday or a date. Nil for one it doesn't
  /// cover.
  func day(_ words: String?) throws(WidgetTrouble) -> Int {
    guard let words = words?.lowercased(), !words.isEmpty else { return 0 }
    let said = words.split { !$0.isLetter && !$0.isNumber }
    if said.contains("tomorrow"), daily.time.count > 1 { return 1 }
    if said.contains(where: { ["today", "now", "tonight"].contains($0) }) { return 0 }
    let found = daily.time.firstIndex { date in
      let weekday = Self.weekday(date, wide: true).lowercased()
      if words.contains(date) { return true }
      if said.contains("weekend") { return ["saturday", "sunday"].contains(weekday) }
      if said.contains(where: { $0.count >= 3 && weekday.hasPrefix($0) }) { return true }
      // "26 December", "December 26th".
      let parts = date.split(separator: "-").compactMap { Int($0) }
      guard parts.count == 3 else { return false }
      let month = Self.months[(parts[1] - 1) % 12]
      return said.contains { $0.count >= 3 && month.hasPrefix($0) }
        && said.contains { Int($0.prefix(while: \.isNumber)) == parts[2] }
    }
    guard let found else { throw WidgetTrouble("The forecast doesn’t cover that day.") }
    return found
  }

  private static let months = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
    "december",
  ]

  /// "tomorrow", or "on Saturday".
  private func when(_ day: Int) -> String {
    day == 1 ? "tomorrow" : "on \(Self.weekday(daily.time[day], wide: true))"
  }

  static func weekday(_ date: String, wide: Bool) -> String {
    let parse = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
    guard let day = try? Date(String(date.prefix(10)), strategy: parse) else { return "" }
    var style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(wide ? .wide : .abbreviated)
    style.timeZone = .gmt
    return day.formatted(style)
  }

  // MARK: - Widgets

  func widget(_ place: WeatherPlace, day word: String?, clock hour: HourWords) throws(WidgetTrouble) -> WidgetCard {
    let day = try day(word)
    return day == 0 ? today(place, hour) : later(place, day, hour)
  }

  private func today(_ place: WeatherPlace, _ hour: HourWords) -> WidgetCard {
    let name = place.title ?? plain(place.name)
    let sky = Sky(code: current.code, isDay: current.isDay == 1)
    let (now, feels) = (degrees(current.temperature), degrees(current.feels))
    let coming = coming
    // Until eight tomorrow morning: the night ahead, or the rest of this one.
    let night = coming.prefix(while: { $0.index == coming.first?.index || $0.clock != 8 })
    let low = night.map(\.temperature).min().map(degrees)
    let rain = coming.prefix(12).map(\.rain).max() ?? 0
    var facts = [
      WidgetCard.Fact("Wind", "\(whole(current.wind)) \(place.units.speedWords)"),
      WidgetCard.Fact("Rain", "\(whole(rain))%"),
    ]
    if let low { facts.append(WidgetCard.Fact("Low tonight", "\(low)°")) }
    let points = stride(from: 0, to: min(coming.count, 13), by: 3).map {
      WidgetCard.Point(hour.words(coming[$0].clock), coming[$0].temperature.rounded() + 0)
    }
    let ahead = days(from: 1, count: 4)
    var blocks: [WidgetCard.Block] = [
      .figure("\(now)°", words: "\(sky.words)\nFeels like \(feels)°", symbol: sky.symbol), .facts(facts),
    ]
    if points.count > 1 { blocks.append(.line(points, unit: "°")) }
    if !ahead.isEmpty { blocks.append(.days(ahead)) }
    var card = WidgetCard(
      name, blocks: blocks, buttons: Self.buttons, source: Self.source,
      spoken: "It’s \(now) degrees and \(sky.words.lowercased()) in \(name).",
      summary: "weather in \(fullName(place)) now: \(now)°, feels like \(feels)°, \(sky.words.lowercased()), "
        + facts.map { "\($0.name.lowercased()) \($0.value)" }.joined(separator: ", ")
        + ". Next days: " + ahead.map(Self.words).joined(separator: "; "))
    card.subject = .sky(sky.scene, isDay: current.isDay == 1)
    return card
  }

  private func later(_ place: WeatherPlace, _ day: Int, _ hour: HourWords) -> WidgetCard {
    let name = place.title ?? plain(place.name)
    let date = daily.time[day]
    let when = when(day)
    let sky = Sky(code: value(daily.code, day) ?? 3, isDay: true)
    let high = value(daily.high, day).map(degrees)
    let low = value(daily.low, day).map(degrees)
    let rain = whole(value(daily.rain, day) ?? 0)
    let its = hours.filter { hourly.time[$0.index].hasPrefix(date) }
    let points = its.filter { [6, 9, 12, 15, 18, 21].contains($0.clock) }.map {
      WidgetCard.Point(hour.words($0.clock), $0.temperature.rounded() + 0)
    }
    var facts = [WidgetCard.Fact("Rain", "\(rain)%")]
    if let wind = value(daily.wind, day) {
      facts.insert(WidgetCard.Fact("Wind", "\(whole(wind)) \(place.units.speedWords)"), at: 0)
    }
    if let low { facts.append(WidgetCard.Fact("Low", "\(low)°")) }
    var blocks: [WidgetCard.Block] = [
      .figure(high.map { "\($0)°" } ?? "–", words: sky.words, symbol: sky.symbol), .facts(facts),
    ]
    if points.count > 1 { blocks.append(.line(points, unit: "°")) }
    let said = high.map { "\($0) degrees and " } ?? ""
    var card = WidgetCard(
      "\(name), \(day == 1 ? "tomorrow" : Self.weekday(date, wide: true))", blocks: blocks, buttons: Self.buttons,
      source: Self.source, spoken: "\(said)\(sky.words.lowercased()) in \(name) \(when).".capitalisedFirst,
      summary: "weather in \(fullName(place)) \(when): high \(high.map(String.init) ?? "unknown"), "
        + "\(sky.words.lowercased()), "
        + facts.map { "\($0.name.lowercased()) \($0.value)" }.joined(separator: ", "))
    card.subject = .sky(sky.scene, isDay: true)
    return card
  }

  /// Whether to take an umbrella: a plain answer first.
  func rain(_ place: WeatherPlace, day word: String?, clock hour: HourWords) throws(WidgetTrouble) -> WidgetCard {
    let day = try day(word)
    let tonight = day == 0 && word?.lowercased().contains("night") == true
    let asked =
      day == 0
      ? Array(
        tonight
          ? coming.drop { (6..<18).contains($0.clock) }.prefix { !(6..<18).contains($0.clock) } : coming.prefix(14))
      : hours.filter { hourly.time[$0.index].hasPrefix(daily.time[day]) && (7...20).contains($0.clock) }
    guard let wettest = asked.max(by: { $0.rain < $1.rain }), let first = asked.first else {
      throw WidgetTrouble("I couldn’t get the forecast.")
    }
    let answer: String
    if let wet = asked.first(where: { $0.rain >= 50 }) {
      answer =
        wet == first && day == 0
        ? "Yes, it’s likely to rain now" : "Yes, from about \(hour.words(wet.clock))"
    } else if wettest.rain >= 30 {
      answer = "Perhaps, around \(hour.words(wettest.clock))"
    } else {
      answer = "No, it looks dry"
    }
    // Two hours to a bar, the wetter of the two.
    let bars = stride(from: 0, to: asked.count, by: 2).map { start in
      let pair = asked[start..<min(start + 2, asked.count)]
      return WidgetCard.Point(hour.words(asked[start].clock), pair.map(\.rain).max() ?? 0)
    }
    let when = tonight ? " tonight" : day == 0 ? "" : " " + when(day)
    var card = WidgetCard(
      answer, blocks: [.chances(bars)],
      source: "Chance of rain in \(place.title ?? plain(place.name))\(when). \(Self.source)",
      spoken: answer + ".",
      summary: "chance of rain in \(fullName(place))\(when): "
        + bars.map { "\($0.label) \(whole($0.value))%" }.joined(separator: ", "))
    card.subject = .sky(
      Self.sky(wettest.rain, Sky(code: day == 0 ? current.code : value(daily.code, day) ?? 3, isDay: true).scene),
      isDay: day == 0 ? !tonight && current.isDay == 1 : true)
    return card
  }

  /// The sky for a chance of rain: wet when rain is likely, whatever it is like now, and dry when it isn't.
  private static func sky(_ chance: Double, _ symbol: WidgetCard.Symbol) -> WidgetCard.Symbol {
    let isWet = [.drizzle, .rain, .snow, .storm].contains(symbol)
    return chance >= 50 ? (isWet ? symbol : .rain) : isWet || chance >= 30 ? .cloud : symbol
  }

  private static var buttons: [WidgetCard.Button] {
    URL(string: "weather://").map { [WidgetCard.Button("Open Weather", .open($0))] } ?? []
  }

  private func days(from first: Int, count: Int) -> [WidgetCard.Day] {
    (first..<min(first + count, max(first, daily.time.count))).compactMap { day in
      guard let high = value(daily.high, day), let low = value(daily.low, day) else {
        return nil
      }
      let sky = Sky(code: value(daily.code, day) ?? 3, isDay: true)
      return WidgetCard.Day(
        Self.weekday(daily.time[day], wide: false), sky.symbol, high: degrees(high), low: degrees(low))
    }
  }

  private static func words(_ day: WidgetCard.Day) -> String {
    "\(day.name) \(day.symbol.rawValue) \(day.high)°/\(day.low)°"
  }

  private func fullName(_ place: WeatherPlace) -> String {
    [place.name, place.region, place.country].compactMap { $0 }.map { plain($0, limit: 40) }
      .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
  }

  private func value<T>(_ list: [T?], _ index: Int) -> T? { list.indices.contains(index) ? list[index] : nil }
  private func degrees(_ value: Double) -> Int { whole(value) }
  private func whole(_ value: Double) -> Int { value.isFinite ? Int(max(-999, min(9999, value.rounded()))) : 0 }
}

/// Open-Meteo's weather code (WMO 4677, the ones it uses) as words and a picture.
struct Sky: Equatable {
  let words: String
  let symbol: WidgetCard.Symbol
  /// For the card's scene. A small picture has no moon behind a cloud, but a scene has.
  let scene: WidgetCard.Symbol

  init(code: Int, isDay: Bool) {
    (words, symbol) =
      switch code {
      case 0: ("Clear", isDay ? .sun : .moon)
      case 1: ("Mostly clear", isDay ? .sun : .moon)
      case 2: ("Partly cloudy", isDay ? .partly : .cloud)
      case 3: ("Overcast", .cloud)
      case 45, 48: ("Foggy", .fog)
      case 51, 53, 55: ("Drizzle", .drizzle)
      case 56, 57, 66, 67: ("Freezing rain", .rain)
      case 61, 80: ("Light rain", .rain)
      case 63, 81: ("Rain", .rain)
      case 65, 82: ("Heavy rain", .rain)
      case 71, 85: ("Light snow", .snow)
      case 73, 77: ("Snow", .snow)
      case 75, 86: ("Heavy snow", .snow)
      case 95...99: ("Thunderstorms", .storm)
      default: ("Cloudy", .cloud)
      }
    scene = code == 2 ? .partly : symbol
  }
}

/// An hour as the owner's Mac writes it: "3pm" or "15:00".
public struct HourWords: Sendable, Equatable {
  let is24: Bool

  public init(is24: Bool) { self.is24 = is24 }

  public static var mac: HourWords {
    let cycle = Locale.autoupdatingCurrent.hourCycle
    return HourWords(is24: cycle == .zeroToTwentyThree || cycle == .oneToTwentyFour)
  }

  func words(_ hour: Int) -> String {
    if is24 { return String(format: "%02d:00", hour) }
    return "\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "am" : "pm")"
  }
}

extension HourWords {
  /// "23:46" or "11:46pm", from a time written as 2026-12-23T23:46:00.
  func time(in stamp: String) -> String? {
    let parts = stamp.split(separator: "T").last?.split(separator: ":").prefix(2).compactMap { Int($0) } ?? []
    return parts.count == 2 && stamp.contains("T") ? words(parts[0], parts[1]) : nil
  }

  func time(_ date: Date, in zone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return words(calendar.component(.hour, from: date), calendar.component(.minute, from: date))
  }

  private func words(_ hour: Int, _ minute: Int) -> String {
    if is24 { return String(format: "%02d:%02d", hour, minute) }
    return String(format: "%d:%02d%@", hour % 12 == 0 ? 12 : hour % 12, minute, hour < 12 ? "am" : "pm")
  }
}

extension String {
  var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
}
