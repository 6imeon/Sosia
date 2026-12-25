import CoreGraphics
import Foundation

/// A place on the map (plan 58). `isHere`: where the Mac is.
public struct Place: Sendable, Equatable {
  public var name: String
  /// Its town, to tell it from others of the same name.
  public var area: String?
  public var latitude: Double
  public var longitude: Double
  /// "GB", "US".
  public var country: String?
  public var isHere: Bool
  /// Its own, when Apple says.
  var zone: TimeZone?

  public init(
    _ name: String, area: String? = nil, latitude: Double, longitude: Double, country: String? = nil,
    isHere: Bool = false
  ) {
    (self.name, self.area, self.latitude, self.longitude) = (name, area, latitude, longitude)
    (self.country, self.isHere) = (country, isHere)
  }

  /// The word that stands for where the Mac is, in a tag.
  private static let here = "here"
  static func isHere(_ words: String) -> Bool { words.lowercased() == here }

  var usesMiles: Bool { country == "GB" || country == "US" }

  /// Its name and town, for a link.
  var full: String {
    guard let area, !area.isEmpty, !name.localizedCaseInsensitiveContains(area) else { return name }
    return "\(name), \(area)"
  }

  /// Inside the area Transport for London plans for.
  var isInLondon: Bool { (51.25...51.72).contains(latitude) && (-0.56...0.34).contains(longitude) }

  /// Five decimals is about a metre.
  var point: String { "\(digits.latitude),\(digits.longitude)" }

  var digits: (latitude: String, longitude: String) {
    (String(format: "%.5f", latitude), String(format: "%.5f", longitude))
  }
}

/// How to get somewhere: each way with its steps and its own map (plan 58).
public struct Trip: Sendable, Equatable {
  public var from: Place
  public var to: Place
  public var ways: [Way]
  /// The way shown first.
  public var chosen: Way.Kind
  /// The way asked for by name, once it is known that there is none.
  var missing: Way.Kind?

  public struct Way: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
      case tube, bus, transit, cycle, walk, drive
    }

    public var kind: Kind
    public var title: String
    /// Nil while it is being asked for.
    public var minutes: Int?
    /// When it gets there, and what it costs or how far it is.
    public var details: [String] = []
    /// "leaving tomorrow at 09:00 and getting there at 10:20", if that is a while away.
    var later: String?
    public var legs: [Leg] = []
    /// Apple's total for all public transport, in place of the train or the bus asked for.
    var isOnlyTotal = false
    /// Something wrong on the way, in the service's words.
    public var notice: String?
    public var source = ""
    /// Where the source asks to be credited.
    public var sourcePage: URL?
    public var buttons: [WidgetCard.Button] = []
    public var map: MapPicture?

    public var id: Kind { kind }
    /// There is a line to draw on a map.
    public var hasLine: Bool { legs.contains { $0.line.count > 1 } }

    public init(_ kind: Kind, minutes: Int? = nil) { (self.kind, self.minutes, title) = (kind, minutes, kind.title) }
  }

  public struct Leg: Sendable, Equatable {
    public var name: String
    public var minutes: Int
    public var words: String
    /// The line's own colour, as 0xRRGGBB. Nil for a walk.
    public var colour: UInt32?
    public var line: [Spot] = []

    public var isWalk: Bool { colour == nil }
    /// For a line with no colour of its own.
    static let plainColour: UInt32 = 0x6B7486
  }

  public struct Spot: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double

    /// On the Earth, and where a map can be drawn. Lines come from outside.
    var isReal: Bool { abs(latitude) <= 85 && abs(longitude) <= 180 }
  }

  public var way: Way? { ways.first { $0.kind == chosen } }
}

/// A drawn map. The same picture is the same map.
public struct MapPicture: Sendable, Equatable {
  public let image: CGImage
  /// In points: the card's width. The picture has twice as many dots each way.
  public static let size = CGSize(width: 360, height: 212)
  /// The share of it at the top that the card's title is over, kept clear of the way.
  static let titled = 0.24
  public static func == (one: MapPicture, other: MapPicture) -> Bool { one.image === other.image }
}

extension Trip.Way {
  /// When it leaves and gets there, each on the clock of its own place.
  mutating func set(
    from start: Date, in here: TimeZone, to end: Date, in there: TimeZone, clock: HourWords, now: Date
  ) {
    let day = TripTime.dayWords(start, in: here, now: now)
    details.insert("\(clock.time(start, in: here)) to \(clock.time(end, in: there))", at: 0)
    if !day.isEmpty { details.insert(day.capitalisedFirst, at: 0) }
    guard start.timeIntervalSince(now) > 15 * 60 else { return }
    later =
      "leaving " + (day.isEmpty ? "" : day + " ") + "at \(clock.time(start, in: here)) and getting there at "
      + clock.time(end, in: there)
  }

  /// One whose length is all that is known, for the time asked for.
  mutating func set(_ moment: TripTime.Moment?, from: Place, to: Place, clock: HourWords, now: Date) {
    guard let moment, let minutes else { return }
    let length = Double(minutes * 60)
    let start = moment.isArrival ? moment.at - length : moment.at
    set(
      from: start, in: from.zone ?? .current, to: start + length, in: to.zone ?? .current, clock: clock, now: now)
  }
}

extension Trip.Way.Kind {
  public var title: String {
    switch self {
    case .tube: "Tube"
    case .bus: "Bus"
    case .transit: "Transit"
    case .cycle: "Cycle"
    case .walk: "Walk"
    case .drive: "Drive"
    }
  }

  /// What the model or the owner calls it.
  init?(words: String) {
    switch words.trimmingCharacters(in: .whitespaces).lowercased() {
    case "tube", "underground", "metro", "subway", "train", "rail", "overground", "dlr", "tram": self = .tube
    case "bus", "coach": self = .bus
    case "transit", "public transport", "ferry", "boat": self = .transit
    case "cycle", "bike", "cycling", "bicycle": self = .cycle
    case "walk", "walking", "foot", "on foot": self = .walk
    case "drive", "car", "driving", "taxi", "road": self = .drive
    default: return nil
    }
  }

  /// "It’s 31 minutes" … by this way.
  func said(_ title: String) -> String {
    switch self {
    case .tube, .bus, .transit: title == "Transit" ? "by public transport" : "by \(title.lowercased())"
    case .cycle: "by bike"
    case .walk: "on foot"
    case .drive: "by car"
    }
  }

  private var google: String {
    switch self {
    case .tube, .bus, .transit: "transit"
    case .cycle: "bicycling"
    case .walk: "walking"
    case .drive: "driving"
    }
  }

  private var apple: String {
    switch self {
    case .tube, .bus, .transit: "r"
    case .cycle: "c"
    case .walk: "w"
    case .drive: "d"
    }
  }

  /// The same trip in Google Maps and Apple Maps. Neither hears of it unless the owner clicks.
  func buttons(from: Place, to: Place) -> [WidgetCard.Button] {
    // Only Sosia knows where "here" is as an end, and a link would tell them.
    guard !to.isHere else { return [] }
    // With no start, both begin where the owner is.
    let start = from.isHere ? nil : from.full
    let google = try? WebFetch.url(
      "https://www.google.com/maps/dir/",
      [("api", "1")] + (start.map { [("origin", $0)] } ?? []) + [("destination", to.full), ("travelmode", google)])
    let apple = try? WebFetch.url(
      "https://maps.apple.com/", (start.map { [("saddr", $0)] } ?? []) + [("daddr", to.full), ("dirflg", apple)])
    return [
      google.map { WidgetCard.Button("Google Maps", .open($0), isMain: true) },
      apple.map { WidgetCard.Button("Apple Maps", .open($0)) },
    ].compactMap { $0 }
  }
}

extension Trip {
  public static func minutes(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60)"
  }

  static func distance(_ metres: Double, miles: Bool) -> String {
    let far = metres / (miles ? 1609.344 : 1000)
    return "\(far.formatted(.number.precision(.fractionLength(far < 10 ? 1 : 0)).locale(Locale(identifier: "en_GB")))) "
      + (miles ? "miles" : "km")
  }

  /// The card, with whatever has come.
  func card() -> WidgetCard {
    let title = from.isHere ? "To \(to.name)" : "\(from.name) to \(to.isHere ? "here" : to.name)"
    let isHere = from.isHere || to.isHere
    let known = ways.filter { $0.minutes != nil }
    let summary = known.map { way in
      // The first stop would say where the Mac is, so the model hears only how long it takes.
      let steps =
        isHere ? "" : way.legs.map { "\($0.name) \(Self.minutes($0.minutes)) \($0.words)" }.joined(separator: ", ")
      return "\(way.title) \(Self.minutes(way.minutes ?? 0))" + (way.later.map { ", \($0)" } ?? "")
        + (steps.isEmpty ? "" : " (\(steps))")
    }
    // In London the tube and the trains are one way.
    let none = missing.map {
      "a way \($0.said($0 == .tube && !(from.isInLondon && to.isInLondon) ? "Train" : $0.title))"
    }
    var spoken: String?
    if let way, let minutes = way.minutes {
      let lines = way.legs.filter { !$0.isWalk && $0.name != way.title }.map {
        way.kind == .bus ? $0.name.replacing("Bus ", with: "") : $0.name
      }
      spoken =
        (none.map { "I couldn’t find \($0). " } ?? "") + "It’s about \(Self.said(minutes)) \(way.kind.said(way.title))"
        + (lines.isEmpty || lines.count > 3
          ? "" : ", on the " + lines.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))))
        + (way.later.map { ", \($0)" } ?? "") + "."
    }
    return WidgetCard(
      title, blocks: [.trip(self)], spoken: spoken,
      summary: "the way from \(from.full) to \(to.full): " + (none.map { "no \($0.dropFirst(2)) found; " } ?? "")
        + summary.joined(separator: "; "))
  }

  static func said(_ minutes: Int) -> String {
    let (hours, rest) = (minutes / 60, minutes % 60)
    let words = [
      hours == 0 ? nil : hours == 1 ? "an hour" : "\(hours) hours",
      rest == 0 ? nil : rest == 1 ? "a minute" : "\(rest) minutes",
    ]
    return words.compactMap { $0 }.joined(separator: " and ")
  }
}

/// The next one to leave a stop (plan 58).
public struct Departure: Sendable, Equatable {
  public var line: String
  public var to: String
  /// The stop, and its letter or the platform.
  public var platform: String?
  public var at: Date
  public var colour: UInt32?

  /// "3 min", or nil once it has gone.
  public func wait(_ now: Date) -> String? {
    minutes(now).map { $0 == 0 ? "Due" : Trip.minutes($0) }
  }

  private func minutes(_ now: Date) -> Int? {
    let wait = at.timeIntervalSince(now)
    return wait < 0 ? nil : Int(wait / 60)
  }

  static let most = 7

  /// Soonest first, two of each line and direction at most.
  static func pick(_ all: [Departure]) -> [Departure] {
    var seen: [String: Int] = [:]
    return Array(
      all.sorted { $0.at < $1.at }.filter { departure in
        seen["\(departure.line)>\(departure.to)", default: 0] += 1
        return seen["\(departure.line)>\(departure.to)", default: 0] <= 2
      }.prefix(most))
  }

  static func card(_ stop: String, _ departures: [Departure], source: String, page: URL?, now: Date) -> WidgetCard {
    let said = departures.compactMap { departure in
      departure.minutes(now).map { minutes in
        "\(departure.line) to \(departure.to) " + (minutes == 0 ? "due now" : "in \(Trip.said(minutes))")
      }
    }
    var card = WidgetCard(
      stop, blocks: [.departures(departures)], source: source,
      spoken: said.first.map { "Next is the \($0)." },
      summary: "next departures from \(stop) when it opened: " + said.joined(separator: "; "))
    card.sourcePage = page
    return card
  }
}
