import Foundation
import MapKit

/// Asks for every way to travel at once, and gives the card as each comes (plan 58).
struct TripPlanner: Sendable {
  let fetch: Fetch
  let maps: Maps
  let clock: HourWords

  private enum Part: Sendable {
    case way(Trip.Way.Kind, Result<Trip.Way?, any Error>)
    case map(Trip.Way.Kind, MapPicture?)
  }

  /// Both places. One that doesn't say its town is looked for near the other.
  func places(_ from: String, _ to: String) async throws -> (Place, Place) {
    if !from.contains(","), !Place.isHere(from) {
      let end = try await place(to)
      return (try await place(from, near: end), end)
    }
    if !to.contains(",") {
      let start = try await place(from)
      return (start, try await place(to, near: start))
    }
    async let start = place(from)
    async let end = place(to)
    return try await (start, end)
  }

  func place(_ words: String, near: Place? = nil) async throws -> Place {
    if Place.isHere(words) { return try await maps.here() }
    do { return try await maps.find(words, near) } catch let error as MKError where error.code == .placemarkNotFound {
      throw WidgetTrouble("I couldn’t find \(words).")
    }
  }

  // MARK: - A trip

  /// The ways worth asking for: nobody walks forty kilometres.
  static func kinds(_ from: Place, _ to: Place, by wanted: Trip.Way.Kind?) -> [Trip.Way.Kind] {
    let far = from.distance(to: to)
    let isLondon = from.isInLondon && to.isInLondon
    return Trip.Way.Kind.allCases.filter { kind in
      switch kind {
      // Elsewhere all public transport is one way, unless the owner asks for the bus or the train.
      case .tube, .bus: isLondon || wanted == kind
      case .transit: !isLondon && wanted != .tube && wanted != .bus
      case .walk: far < 12 || wanted == .walk
      case .cycle: far < 40 || wanted == .cycle
      case .drive: true
      }
    }
  }

  /// The way shown first when the owner named none.
  static func likely(_ from: Place, _ to: Place, _ kinds: [Trip.Way.Kind], by wanted: Trip.Way.Kind?) -> Trip.Way.Kind {
    // "By public transport" in London is the tube until the bus is asked for.
    if let wanted { return kinds.contains(wanted) ? wanted : kinds.first ?? .drive }
    return (from.distance(to: to) < 1.2 ? .walk : kinds.first ?? .drive)
  }

  func plan(
    from: Place, to: Place, by wanted: Trip.Way.Kind?, time: TripTime? = nil,
    show: @Sendable (WidgetCard) -> Void
  ) async throws {
    let moment = try time?.moment(in: (time?.isArrival == true ? to : from).zone ?? .current, now: .now)
    let kinds = Self.kinds(from, to, by: wanted)
    var trip = Trip(
      from: from, to: to, ways: kinds.map { Trip.Way($0) }, chosen: Self.likely(from, to, kinds, by: wanted))
    var trouble: (any Error)?
    try await withThrowingTaskGroup(of: Part.self) { group in
      for kind in kinds {
        group.addTask {
          do { return .way(kind, .success(try await way(kind, from, to, moment))) } catch {
            return .way(kind, .failure(error))
          }
        }
      }
      var undrawn: [Trip.Way] = []
      var isDrawing = false
      /// One map at a time, the one in view first.
      func draw() {
        guard !isDrawing, trip.way?.minutes != nil else { return }
        let next = undrawn.firstIndex { $0.kind == trip.chosen } ?? undrawn.indices.first
        guard let next else { return }
        let way = undrawn.remove(at: next)
        isDrawing = true
        group.addTask { .map(way.kind, try? await maps.picture(way)) }
      }
      while let part = try await group.next() {
        try Task.checkCancellation()
        switch part {
        case .way(let kind, let answer):
          guard let index = trip.ways.firstIndex(where: { $0.kind == kind }) else { continue }
          if case .failure(let error) = answer { trouble = error }
          if var way = (try? answer.get()) ?? nil {
            // Asked for the train or the bus, and only Apple's total of everything came.
            if kind == wanted, way.isOnlyTotal { trip.missing = kind }
            way.buttons = kind.buttons(from: from, to: to)
            trip.ways[index] = way
            if way.legs.contains(where: { $0.line.count > 1 }) { undrawn.append(way) }
          } else {
            trip.ways.remove(at: index)
            if kind == wanted { trip.missing = kind }
            // The next best, when the one in view can't be had.
            if kind == trip.chosen, let next = trip.ways.first(where: { $0.minutes != nil }) ?? trip.ways.first {
              trip.chosen = next.kind
            }
          }
        case .map(let kind, let picture):
          isDrawing = false
          guard let picture, let index = trip.ways.firstIndex(where: { $0.kind == kind }) else { break }
          trip.ways[index].map = picture
        }
        draw()
        if trip.ways.contains(where: { $0.minutes != nil }) { show(trip.card()) }
      }
    }
    guard trip.ways.isEmpty else { return }
    if let trouble = trouble as? URLError { throw trouble }
    throw WidgetTrouble("I couldn’t find a way from \(from.name) to \(to.name).")
  }

  private func way(_ kind: Trip.Way.Kind, _ from: Place, _ to: Place, _ moment: TripTime.Moment?) async throws
    -> Trip.Way?
  {
    switch kind {
    case .tube, .bus, .transit:
      if from.isInLondon, to.isInLondon {
        let answer = try await decode(TfL.Answer.self, TfL.url(from, to, kind, moment))
        return TfL.way(kind, answer, to: to, moment: moment, clock: clock, now: .now)
      }
      if let answer = try? await decode(Transitous.Answer.self, Transitous.url(from, to, kind, moment)),
        let way = Transitous.way(kind, answer, from: from, to: to, moment: moment, clock: clock, now: .now)
      {
        return way
      }
      try Task.checkCancellation()
      var way = Trip.Way(kind, minutes: try await maps.transit(from, to, moment))
      way.isOnlyTotal = kind != .transit
      way.title = Trip.Way.Kind.transit.title
      way.details = ["Apple gives only the total.", "The steps are in Maps."]
      way.source = "Apple Maps"
      way.set(moment, from: from, to: to, clock: clock, now: .now)
      return way
    case .walk, .cycle, .drive:
      var way = try await maps.way(kind, from, to, moment)
      way.set(moment, from: from, to: to, clock: clock, now: .now)
      return way
    }
  }

  // MARK: - Departures

  func departures(_ place: Place, by kind: Trip.Way.Kind?, now: Date = .now) async throws -> WidgetCard {
    let (found, source, page): ([Departure], String, URL?) =
      place.isInLondon
      ? (try await london(place, kind, now), TfL.source, nil)
      : (
        Transitous.departures(try await decode(Transitous.Times.self, Transitous.timesURL(place, kind))),
        "Times by Transitous, with OpenStreetMap data", Transitous.page
      )
    let next = Departure.pick(found.filter { $0.at >= now })
    let name = place.isHere ? "Near here" : place.name
    guard !next.isEmpty else {
      throw WidgetTrouble("I couldn’t find anything leaving \(place.isHere ? "near here" : place.name) soon.")
    }
    var card = Departure.card(name, next, source: source, page: page, now: now)
    // The stops would say where the Mac is.
    if place.isHere { card.summary = "the next departures near the user, which only the card names" }
    return card
  }

  private func london(_ place: Place, _ kind: Trip.Way.Kind?, _ now: Date) async throws -> [Departure] {
    let stops = TfL.nearest(try await decode(TfL.Stops.self, TfL.stopsURL(place, kind)))
    return try await withThrowingTaskGroup(of: Result<[Departure], any Error>.self) { group in
      for stop in stops {
        group.addTask {
          do {
            let arrivals = try await decode([TfL.Arrival].self, TfL.arrivalsURL(stop))
            return .success(TfL.departures(arrivals, at: stop, now: now))
          } catch { return .failure(error) }
        }
      }
      // One stop that doesn't answer leaves the others.
      let answers = try await group.reduce(into: []) { $0.append($1) }
      let found = answers.compactMap { try? $0.get() }
      if found.isEmpty, let first = answers.first { return try first.get() }
      return found.flatMap { $0 }
    }
  }

  private func decode<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
    try JSONDecoder().decode(type, from: try await fetch(url))
  }
}
