import Foundation

/// Public transport nearly everywhere else, from Transitous, which volunteers run (plan 58). Its rules: open source, not
/// commercial, few questions, and each one says which app asks and where to reach its maker.
enum Transitous {
  static let host = "api.transitous.org"
  static let source = "Routes by Transitous, with OpenStreetMap data. Map by Apple"
  static let page = URL(string: "https://transitous.org/sources/")

  static let agent: String = {
    // A test's main bundle is the test runner, with a version of its own.
    let isApp = Bundle.main.bundleIdentifier == "app.sosia.Sosia"
    let version = isApp ? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String : nil
    return "Sosia/\(version ?? "dev") (+https://github.com/6imeon/Sosia)"
  }()

  struct Answer: Decodable { let itineraries: [Itinerary] }

  struct Itinerary: Decodable {
    let duration: Int
    let startTime: String?
    let endTime: String
    let legs: [Leg]
  }

  struct Leg: Decodable {
    let mode: String
    let duration: Int
    var from: Stop?
    let to: Stop
    let routeShortName: String?
    let displayName: String?
    let routeColor: String?
    let agencyName: String?
    let intermediateStops: [Stop]?
    let legGeometry: Geometry?
  }

  struct Stop: Decodable {
    let name: String
    let tz: String?
    let departure: String?
    let track: String?
  }

  struct Geometry: Decodable {
    let points: String
    let precision: Int
  }

  /// `maxItineraries` below `numItineraries`, which is 5 when left out, is refused.
  static func url(_ from: Place, _ to: Place, _ kind: Trip.Way.Kind?, _ moment: TripTime.Moment? = nil) throws -> URL {
    try WebFetch.url(
      "https://api.transitous.org/api/v6/plan",
      [
        ("fromPlace", from.point), ("toPlace", to.point), ("numItineraries", "3"), ("maxItineraries", "3"),
        ("detailedTransfers", "false"),
        ("transitModes", modes(kind)),
      ] + (moment.map { [("time", $0.at.formatted(.iso8601)), ("arriveBy", String($0.isArrival))] } ?? []))
  }

  static func way(
    _ kind: Trip.Way.Kind, _ answer: Answer, from: Place, to: Place, moment: TripTime.Moment?, clock: HourWords,
    now: Date
  ) -> Trip.Way? {
    let journeys = answer.itineraries.filter { $0.legs.contains { !isWalk($0.mode) } }
    let times = { (one: Itinerary) -> (start: Date, end: Date)? in
      date(one.endTime).map { (one.startTime.flatMap(date) ?? $0 - Double(one.duration), $0) }
    }
    guard let (journey, start, end) = TripTime.best(journeys, moment, times: times) else {
      return nil
    }
    var way = Trip.Way(kind, minutes: max(1, journey.duration / 60))
    if kind == .tube { way.title = "Train" }
    way.legs = journey.legs.enumerated().filter { $0.element.duration >= 60 || !isWalk($0.element.mode) }.map {
      index, leg in
      let isWalk = isWalk(leg.mode)
      let stop = index == journey.legs.count - 1 ? to.name : plain(leg.to.name, limit: 48)
      let stops = (leg.intermediateStops?.count ?? 0) + 1
      return Trip.Leg(
        name: isWalk ? "Walk" : name(leg), minutes: max(1, leg.duration / 60),
        words: !isWalk && stops > 1 ? "\(stops) stops, to \(stop)" : "to \(stop)",
        colour: isWalk ? nil : colour(leg.routeColor), line: leg.legGeometry.map(spots) ?? [])
    }
    // Either end may be a street, which has no zone of its own.
    let there = journey.legs.compactMap(\.to.tz).last.flatMap(TimeZone.init(identifier:)) ?? to.zone ?? .current
    let here = from.zone ?? journey.legs.compactMap { $0.from?.tz }.first.flatMap(TimeZone.init(identifier:)) ?? there
    way.set(from: start, in: here, to: end, in: there, clock: clock, now: now)
    way.source = source
    way.sourcePage = page
    return way
  }

  private static func isWalk(_ mode: String) -> Bool { mode == "WALK" }

  /// A line's name. A train known only by its running number, such as NT064600, goes by who runs it.
  private static func line(_ name: String?, by agency: String?) -> String {
    let line = plain(name ?? "", limit: 24)
    return line.count(where: \.isNumber) < 5 ? line : plain(agency ?? "", limit: 24)
  }

  private static func name(_ leg: Leg) -> String {
    let line = line(leg.displayName ?? leg.routeShortName, by: leg.agencyName)
    let kind = kind(leg.mode)
    if line.isEmpty { return kind }
    // "Bus 42", but "RE 1" and "Red Line" say what they are.
    return line.contains(where: \.isLetter) && line.count > 2 ? line : "\(kind) \(line)"
  }

  private static func kind(_ mode: String) -> String {
    switch mode {
    case "BUS", "COACH": "Bus"
    case "TRAM": "Tram"
    case "SUBWAY", "METRO": "Metro"
    case "FERRY": "Ferry"
    case "AIRPLANE": "Flight"
    case "FUNICULAR", "AERIAL_LIFT", "AREAL_LIFT", "CABLE_CAR": "Cable car"
    default: "Train"
    }
  }

  /// A colour too dark for a dark card is lifted.
  static func colour(_ hex: String?) -> UInt32 {
    guard let hex, hex.count == 6, let value = UInt32(hex, radix: 16) else { return Trip.Leg.plainColour }
    let parts = [value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF]
    guard let most = parts.max(), most < 0xA0 else { return value }
    let lift = 0xA0 - most
    return parts.reduce(0) { $0 << 8 | min(0xFF, $1 + lift) }
  }

  static func date(_ words: String) -> Date? {
    (try? Date(words, strategy: .iso8601))
      ?? (try? Date(words, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
  }

  /// Google's way of writing a line, with as many decimals as the answer says.
  static func spots(_ geometry: Geometry) -> [Trip.Spot] {
    guard (1...8).contains(geometry.precision) else { return [] }
    let scale = pow(10, Double(geometry.precision))
    var spots: [Trip.Spot] = []
    var (latitude, longitude) = (0, 0)
    var bytes = Array(geometry.points.utf8)[...]
    func next() -> Int? {
      var (result, shift) = (0, 0)
      while let byte = bytes.popFirst() {
        guard byte >= 63, shift < 60 else { return nil }
        result |= ((Int(byte) - 63) & 0x1F) << shift
        shift += 5
        if byte - 63 < 0x20 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
      }
      return nil
    }
    while let up = next(), let along = next() {
      (latitude, longitude) = (latitude &+ up, longitude &+ along)
      spots.append(Trip.Spot(latitude: Double(latitude) / scale, longitude: Double(longitude) / scale))
    }
    return spots.filter(\.isReal)
  }

  // MARK: - Departures

  struct Times: Decodable {
    let stopTimes: [Time]
    let place: Stop?
    struct Time: Decodable {
      let place: Stop
      let mode: String
      let headsign: String?
      let displayName: String?
      let routeShortName: String?
      let agencyName: String?
      let routeColor: String?
      let cancelled: Bool?
      let tripCancelled: Bool?
    }
  }

  private static func modes(_ kind: Trip.Way.Kind?) -> String {
    switch kind {
    case .bus: "BUS,COACH"
    case .tube: "SUBWAY,TRAM,RAIL"
    default: "TRANSIT"
    }
  }

  static func timesURL(_ place: Place, _ kind: Trip.Way.Kind?) throws -> URL {
    return try WebFetch.url(
      "https://api.transitous.org/api/v6/stoptimes",
      [("center", place.point), ("radius", "300"), ("n", "20"), ("mode", modes(kind))])
  }

  static func departures(_ times: Times) -> [Departure] {
    times.stopTimes.compactMap { time in
      guard time.cancelled != true, time.tripCancelled != true, let at = time.place.departure.flatMap(date),
        let to = time.headsign
      else { return nil }
      let line = line(time.displayName ?? time.routeShortName, by: time.agencyName)
      return Departure(
        line: line.isEmpty ? kind(time.mode) : line, to: plain(to, limit: 48),
        platform: [plain(time.place.name, limit: 40), time.place.track.map { "platform \(plain($0, limit: 8))" }]
          .compactMap { $0 }.joined(separator: ", "), at: at, colour: colour(time.routeColor))
    }
  }
}
