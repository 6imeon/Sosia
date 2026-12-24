import Foundation

/// London's public transport, from Transport for London's open data (plan 58). No key: it is for light use.
enum TfL {
  static let source = "Powered by TfL Open Data"

  struct Answer: Decodable { let journeys: [Journey]? }

  struct Journey: Decodable {
    let duration: Int
    let startDateTime: String?
    let arrivalDateTime: String
    let fare: Fare?
    let legs: [Leg]

    struct Fare: Decodable { let totalCost: Int? }
  }

  struct Leg: Decodable {
    let duration: Int
    let mode: Mode
    let arrivalPoint: Stop
    let path: Path?
    let routeOptions: [Option]?
    let disruptions: [Disruption]?

    struct Mode: Decodable { let id: String }
    struct Stop: Decodable { let commonName: String? }
    struct Path: Decodable {
      let lineString: String?
      let stopPoints: [Point]?
      struct Point: Decodable {}
    }
    struct Option: Decodable { let name: String? }
    struct Disruption: Decodable { let description: String? }
  }

  static func url(_ from: Place, _ to: Place, _ kind: Trip.Way.Kind, _ moment: TripTime.Moment? = nil) throws -> URL {
    let modes = kind == .bus ? "bus" : "tube,dlr,elizabeth-line,overground,tram,national-rail"
    return try WebFetch.url(
      "https://api.tfl.gov.uk/Journey/JourneyResults/", path: "\(from.point)/to/\(to.point)",
      [("mode", modes + ",walking"), ("journeyPreference", "LeastTime")]
        + (moment.map(when) ?? []))
  }

  static func way(
    _ kind: Trip.Way.Kind, _ answer: Answer, to: Place, moment: TripTime.Moment?, clock: HourWords, now: Date
  ) -> Trip.Way? {
    // One that is all walking isn't this way.
    let journeys = (answer.journeys ?? []).filter { $0.legs.contains { $0.mode.id != "walking" } }
    let times = { (one: Journey) -> (start: Date, end: Date)? in
      date(one.arrivalDateTime).map { (one.startDateTime.flatMap(date) ?? $0 - Double(one.duration * 60), $0) }
    }
    guard let (best, start, end) = TripTime.best(journeys, moment, times: times) else { return nil }
    var way = Trip.Way(kind, minutes: best.duration)
    let modes = Set(best.legs.map(\.mode.id))
    if kind == .tube, modes.isDisjoint(with: ["tube", "dlr", "elizabeth-line"]) {
      way.title = modes.contains("tram") ? "Tram" : "Train"
    }
    way.legs = best.legs.enumerated().map { index, leg in
      let stop = index == best.legs.count - 1 ? to.name : short(leg.arrivalPoint.commonName ?? "")
      let line = plain(leg.routeOptions?.first?.name ?? "")
      let stops = leg.path?.stopPoints?.count ?? 0
      let isWalk = leg.mode.id == "walking"
      return Trip.Leg(
        name: isWalk ? "Walk" : name(line, leg.mode.id), minutes: leg.duration,
        words: !isWalk && stops > 1 ? "\(stops) stops, to \(stop)" : "to \(stop)",
        colour: isWalk ? nil : colour(line, leg.mode.id), line: spots(leg.path?.lineString))
    }
    way.set(from: start, in: zone, to: end, in: zone, clock: clock, now: now)
    if let cost = best.fare?.totalCost, cost > 0 {
      way.details.append("£" + String(format: "%d.%02d", cost / 100, cost % 100))
    }
    way.notice = best.legs.lazy.flatMap { $0.disruptions ?? [] }.compactMap(\.description).first
      .map { plain($0, limit: 140) }
    way.source = source + ". Map by Apple"
    return way
  }

  private static let zone = TimeZone(identifier: "Europe/London") ?? .gmt

  /// In London's own time, as `20261224` and `0900`.
  private static func when(_ moment: TripTime.Moment) -> [(String, String)] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let part = { (unit: Calendar.Component) in calendar.component(unit, from: moment.at) }
    return [
      ("date", String(format: "%04d%02d%02d", part(.year), part(.month), part(.day))),
      ("time", String(format: "%02d%02d", part(.hour), part(.minute))),
      ("timeIs", moment.isArrival ? "Arriving" : "Departing"),
    ]
  }

  /// Its times are London's, and don't say so.
  static func date(_ stamp: String) -> Date? {
    guard let asGMT = try? Date(stamp + "Z", strategy: .iso8601) else { return nil }
    return asGMT.addingTimeInterval(-Double(zone.secondsFromGMT(for: asGMT)))
  }

  /// "King's Cross St. Pancras Underground Station" is King's Cross St. Pancras.
  static func short(_ stop: String) -> String {
    var stop = plain(stop, limit: 80)
    for ending in [" Underground Station", " Rail Station", " DLR Station", " Tram Stop", " (London)"] {
      stop = stop.replacing(ending, with: "")
    }
    return String(stop.prefix(48))
  }

  private static func name(_ line: String, _ mode: String) -> String {
    switch mode {
    case "bus": "Bus \(line)"
    case "tube": "\(line) line"
    case "dlr": "DLR"
    case "tram": "Tram"
    default: line.isEmpty ? "Train" : line
    }
  }

  /// Each line's own colour, lighter where the real one is lost on a dark card.
  static func colour(_ line: String, _ mode: String) -> UInt32 {
    switch mode {
    case "bus": 0xED382E
    case "dlr": 0x00AFAD
    case "elizabeth-line": 0x9364CC
    case "overground": 0xEE7C0E
    case "tram": 0x5FB526
    default:
      switch line.lowercased() {
      case "bakerloo": 0xC46A2C
      case "central": 0xE32017
      case "circle": 0xFFD300
      case "district": 0x1F9A47
      case "hammersmith & city": 0xF3A9BB
      case "jubilee": 0xA0A5A9
      case "metropolitan": 0xC0307F
      case "northern": 0xD5D8DE
      case "piccadilly": 0x4A74E8
      case "victoria": 0x0098D4
      case "waterloo & city": 0x95CDBA
      default: Trip.Leg.plainColour
      }
    }
  }

  /// "[[51.5, -0.1],[51.6, -0.1]]"
  static func spots(_ line: String?) -> [Trip.Spot] {
    guard let line, let pairs = try? JSONDecoder().decode([[Double]].self, from: Data(line.utf8)) else { return [] }
    return pairs.compactMap { $0.count == 2 ? Trip.Spot(latitude: $0[0], longitude: $0[1]) : nil }.filter(\.isReal)
  }

  // MARK: - Departures

  struct Stops: Decodable {
    let stopPoints: [Stop]
    struct Stop: Decodable {
      let id: String
      let commonName: String
      let stopLetter: String?
      let modes: [String]
      let distance: Double?
      /// None at a stop where buses only wait or set down.
      let lines: [Line]?
      struct Line: Decodable {}
    }
  }

  struct Arrival: Decodable {
    let lineName: String?
    let destinationName: String?
    let towards: String?
    let platformName: String?
    let modeName: String?
    let timeToStation: Int?
  }

  static func stopsURL(_ place: Place, _ kind: Trip.Way.Kind?) throws -> URL {
    let types = [
      kind == .tube ? nil : "NaptanPublicBusCoachTram", kind == .bus ? nil : "NaptanMetroStation,NaptanRailStation",
    ]
    return try WebFetch.url(
      "https://api.tfl.gov.uk/StopPoint",
      [
        ("lat", place.digits.latitude), ("lon", place.digits.longitude),
        ("stopTypes", types.compactMap { $0 }.joined(separator: ",")), ("radius", "400"),
      ])
  }

  /// The nearest station and the nearest few stops: buses each way leave from different ones.
  static func nearest(_ stops: Stops) -> [Stops.Stop] {
    let near = stops.stopPoints.filter { $0.lines?.isEmpty != true }.sorted { ($0.distance ?? 0) < ($1.distance ?? 0) }
    return Array(near.filter { $0.modes.contains("bus") }.prefix(4))
      + near.filter { !Set($0.modes).isSubset(of: ["bus", "national-rail"]) }.prefix(1)
  }

  static func arrivalsURL(_ stop: Stops.Stop) throws -> URL {
    let id = stop.id.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    return try WebFetch.url("https://api.tfl.gov.uk/StopPoint/", path: "\(id)/Arrivals")
  }

  /// Names too long for a badge.
  private static let initials = ["Hammersmith & City": "H&C", "Waterloo & City": "W&C"]

  /// A stop's name and a bus's destination, so they can be told to be the same.
  private static func bare(_ stop: String) -> String {
    short(stop).lowercased().replacing(" bus station", with: "").replacing(" station", with: "")
  }

  static func departures(_ arrivals: [Arrival], at stop: Stops.Stop, now: Date) -> [Departure] {
    arrivals.compactMap { arrival in
      guard let line = arrival.lineName, let wait = arrival.timeToStation,
        let to = arrival.destinationName ?? arrival.towards, to != "Check Front of Train",
        // One that ends here isn't leaving.
        bare(stop.commonName) != bare(to)
      else { return nil }
      let isBus = arrival.modeName == "bus"
      let platform = arrival.platformName?.split(separator: " - ").first.map { plain(String($0)) }
      let bay = isBus ? stop.stopLetter.map { "stop \(plain($0))" } : platform
      return Departure(
        line: initials[line] ?? plain(line), to: short(to),
        platform: [short(stop.commonName), bay].compactMap { $0 }.joined(separator: ", "),
        at: now.addingTimeInterval(Double(wait)), colour: colour(line, arrival.modeName ?? ""))
    }
  }
}
