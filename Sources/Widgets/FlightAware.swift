import Foundation

/// A flight's status, from FlightAware, with the owner's own key (plan 59). The fields are those of its AeroAPI file, read
/// on 24 December 2026.
enum FlightAware {
  static let source = "Flight data by FlightAware"

  struct Answer: Decodable { let flights: [Flight] }

  struct Flight: Decodable {
    let ident: String
    let codeIATA: String?
    let status: String?
    let cancelled: Bool?
    let diverted: Bool?
    let origin: Airport?
    let destination: Airport?
    let departureDelay: Int?
    let arrivalDelay: Int?
    let scheduledOut, estimatedOut, actualOut: String?
    let scheduledIn, estimatedIn, actualIn: String?
    /// Off the ground and back on it. Some flights have only these.
    let scheduledOff, estimatedOff, actualOff: String?
    let scheduledOn, estimatedOn, actualOn: String?
    let gateOrigin, terminalOrigin, gateDestination, terminalDestination: String?

    enum CodingKeys: String, CodingKey {
      case ident, status, cancelled, diverted, origin, destination
      case codeIATA = "ident_iata"
      case departureDelay = "departure_delay"
      case arrivalDelay = "arrival_delay"
      case scheduledOut = "scheduled_out"
      case estimatedOut = "estimated_out"
      case actualOut = "actual_out"
      case scheduledIn = "scheduled_in"
      case estimatedIn = "estimated_in"
      case actualIn = "actual_in"
      case scheduledOff = "scheduled_off"
      case estimatedOff = "estimated_off"
      case actualOff = "actual_off"
      case scheduledOn = "scheduled_on"
      case estimatedOn = "estimated_on"
      case actualOn = "actual_on"
      case gateOrigin = "gate_origin"
      case terminalOrigin = "terminal_origin"
      case gateDestination = "gate_destination"
      case terminalDestination = "terminal_destination"
    }

    struct Airport: Decodable {
      let code: String?
      let codeIATA: String?
      let city: String?
      let timezone: String?

      enum CodingKeys: String, CodingKey {
        case code, city, timezone
        case codeIATA = "code_iata"
      }

      var zone: TimeZone { timezone.flatMap(TimeZone.init(identifier:)) ?? .gmt }
      var short: String { plain(codeIATA ?? code ?? "?", limit: 6) }
      var name: String { plain(city ?? short) }
    }

    var leaves: Date? {
      Transitous.date(actualOut ?? estimatedOut ?? scheduledOut ?? actualOff ?? estimatedOff ?? scheduledOff ?? "")
    }
    var lands: Date? {
      Transitous.date(actualIn ?? estimatedIn ?? scheduledIn ?? actualOn ?? estimatedOn ?? scheduledOn ?? "")
    }
    var plannedLeave: Date? { Transitous.date(scheduledOut ?? scheduledOff ?? "") }
    var plannedLand: Date? { Transitous.date(scheduledIn ?? scheduledOn ?? "") }
    var hasLeft: Bool { actualOut != nil || actualOff != nil }
    var hasLanded: Bool { actualIn != nil || actualOn != nil }

    /// The day it is planned to leave, where it leaves from: 2027-02-10.
    var day: String? { (plannedLeave ?? leaves).map { Self.day($0, origin?.zone ?? .gmt) } }

    static func day(_ date: Date, _ zone: TimeZone) -> String {
      date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
    }

    /// "yesterday", "tomorrow" or "on Friday", where it leaves from. Nil for today's.
    func dayWords(_ now: Date) -> String? {
      guard let planned = plannedLeave ?? leaves else { return nil }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = origin?.zone ?? .gmt
      let days = calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: planned)
      ).day
      switch days {
      case 0, nil: return nil
      case -1: return "yesterday"
      case 1: return "tomorrow"
      default:
        return "on "
          + planned.formatted(
            Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: calendar.timeZone).weekday(.wide))
      }
    }
  }

  /// From yesterday, for one in the air now, to two days on: as far as it knows.
  static func url(_ flight: String, now: Date) throws -> URL {
    let stamp = { (days: Double) in now.addingTimeInterval(days * 86400).formatted(.iso8601) }
    let ident = flight.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    return try WebFetch.url(
      "https://aeroapi.flightaware.com/aeroapi/flights/", path: ident,
      [("ident_type", "designator"), ("start", stamp(-1)), ("end", stamp(1.99)), ("max_pages", "1")])
  }

  /// The one on that day, where it leaves from. With no day, the one in the air, or today's, even cancelled or landed: only
  /// with none today is it the next, or the last.
  static func pick(_ flights: [Flight], day: String?, now: Date) -> Flight? {
    let known = flights.filter { $0.leaves != nil }.sorted { ($0.leaves ?? now) < ($1.leaves ?? now) }
    if let day {
      let that = known.filter { $0.day == day }
      return that.first { !isOver($0) } ?? that.last
    }
    if let flying = known.first(where: { $0.hasLeft && !isOver($0) && ($0.lands ?? .distantPast) > now }) {
      return flying
    }
    let today = known.filter { $0.dayWords(now) == nil }
    return today.first { !isOver($0) } ?? today.last ?? known.first { !isOver($0) && ($0.leaves ?? now) > now }
      ?? known.last
  }

  private static func isOver(_ flight: Flight) -> Bool { flight.cancelled == true || flight.hasLanded }

  static func card(_ flight: Flight, clock: HourWords, now: Date) -> WidgetCard {
    let name = plain(flight.codeIATA ?? flight.ident, limit: 10)
    let (from, to) = (flight.origin, flight.destination)
    let end = { (airport: Flight.Airport?, scheduled: Date?, now: Date?) in
      let zone = airport?.zone ?? .gmt
      let planned = scheduled.map { clock.time($0, in: zone) }
      let time = now.map { clock.time($0, in: zone) } ?? planned ?? "?"
      return WidgetCard.Flight.End(code: airport?.short ?? "?", time: time, was: planned == time ? nil : planned)
    }
    let state = state(flight, now: now)
    var facts: [WidgetCard.Fact] = []
    let hasLeft = flight.hasLeft
    let (terminal, gate) =
      hasLeft
      ? (flight.terminalDestination, flight.gateDestination) : (flight.terminalOrigin, flight.gateOrigin)
    if let terminal { facts.append(.init("Terminal", plain(terminal, limit: 8))) }
    if let gate { facts.append(.init("Gate", plain(gate, limit: 8))) }
    if let when = hasLeft ? flight.lands : flight.leaves, when > now, !state.isOver {
      facts.append(.init(hasLeft ? "Lands in" : "Leaves in", Trip.minutes(Int(when.timeIntervalSince(now) / 60))))
    }
    let day = flight.dayWords(now)
    let title = "\(name) to \(to?.name ?? "?")" + (day.map { ", \($0)" } ?? "")
    let words = state.words.prefix(1).lowercased() + state.words.dropFirst()
    let times =
      "leaves \(from?.short ?? "?") \(end(from, flight.plannedLeave, flight.leaves).time), lands "
      + "\(to?.short ?? "?") \(end(to, flight.plannedLand, flight.lands).time)"
    return WidgetCard(
      title,
      blocks: [
        .flight(
          .init(
            status: state.words, isTrouble: state.isTrouble, from: end(from, flight.plannedLeave, flight.leaves),
            to: end(to, flight.plannedLand, flight.lands)))
      ] + (facts.isEmpty ? [] : [.facts(facts)]), source: source,
      spoken: "\(name)" + (day.map { " \($0)" } ?? "") + (state.isLanded ? " has " : " is ") + "\(words).",
      summary: "flight \(title): \(words); \(times); " + facts.map { "\($0.name) \($0.value)" }.joined(separator: ", "))
  }

  private static func state(_ flight: Flight, now: Date) -> (
    words: String, isTrouble: Bool, isOver: Bool, isLanded: Bool
  ) {
    if flight.cancelled == true { return ("Cancelled", true, true, false) }
    if flight.diverted == true { return ("Diverted", true, false, false) }
    let late = (!flight.hasLeft ? flight.departureDelay : flight.arrivalDelay) ?? 0
    // A few minutes either way is on time.
    let words = late >= 15 * 60 ? "\(Trip.said(late / 60)) late".capitalisedFirst : "On time"
    if flight.hasLanded {
      return (late >= 15 * 60 ? "Landed, \(Trip.said(late / 60)) late" : "Landed", false, true, true)
    }
    return (words, late >= 15 * 60, false, false)
  }
}
