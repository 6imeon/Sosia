import Foundation
import Synchronization

/// Makes live widgets (plan 57). It asks a service only for a request it is given: whether the owner allows that kind is
/// checked before it gets here.
public actor WidgetMaker {
  private let fetch: Fetch
  private let hour: HourWords
  private let maps: Maps
  /// Places found and rates fetched already, so asking again is quicker and sends less.
  private var places: [String: WeatherPlace] = [:]
  private var rates: [String: (rate: Double, at: ContinuousClock.Instant)] = [:]
  private static let rateLife: Duration = .seconds(3600)
  /// Routes just asked for: the same trip again, soon, asks TfL and Transitous nothing.
  private var routes: [URL: Data] = [:]
  private static let routeLife: Duration = .seconds(60)

  public init(fetch: @escaping Fetch = WebFetch.live, hour: HourWords = .mac, maps: Maps = .apple) {
    (self.fetch, self.hour, self.maps) = (fetch, hour, maps)
  }

  /// The card, then again each time more of it comes. The first with a spoken line has the answer. It ends early when
  /// nobody is reading it any more.
  public nonisolated func steps(_ request: WidgetRequest) -> AsyncThrowingStream<WidgetCard, any Error> {
    AsyncThrowingStream { steps in
      let work = Task {
        do {
          if case .trip(let from, let to, let by) = request {
            try await trip(from, to, by) { steps.yield($0) }
          } else {
            steps.yield(try await make(request))
          }
          steps.finish()
        } catch { steps.finish(throwing: error) }
      }
      steps.onTermination = { _ in work.cancel() }
    }
  }

  private func trip(
    _ from: String, _ to: String, _ by: Trip.Way.Kind?, show: @escaping @Sendable (WidgetCard) -> Void
  ) async throws(WidgetTrouble) {
    let planner = TripPlanner(fetch: { try await self.route($0) }, maps: maps, clock: hour)
    do {
      let (start, end) = try await planner.places(from, to)
      try await planner.plan(from: start, to: end, by: by, show: show)
    } catch let trouble as WidgetTrouble { throw trouble } catch { throw WidgetTrouble(Self.words(error, "the way")) }
  }

  private func route(_ url: URL) async throws -> Data {
    if let known = routes[url] { return known }
    let data = try await fetch(url)
    routes[url] = data
    // Its address can say where the Mac is, so it goes on time, asked for again or not.
    Task { [weak self] in
      try? await Task.sleep(for: Self.routeLife)
      await self?.forget(url)
    }
    return data
  }

  private func forget(_ url: URL) { routes[url] = nil }

  /// The town is on the card, and the model isn't told it.
  private func hidden(_ card: WidgetCard, _ words: String, _ place: WeatherPlace) -> WidgetCard {
    guard Place.isHere(words) else { return card }
    var card = card
    card.toldTitle = "Here"
    card.summary = card.summary.replacing(place.name, with: "the place where the user is")
    return card
  }

  public func make(_ request: WidgetRequest) async throws(WidgetTrouble) -> WidgetCard {
    switch request {
    case .weather(let words, let day):
      let (place, forecast) = try await forecast(words)
      return hidden(try forecast.widget(place, day: day, clock: hour), words, place)
    case .rain(let words, let day):
      let (place, forecast) = try await forecast(words)
      return hidden(try forecast.rain(place, day: day, clock: hour), words, place)
    case .money(let amount, let from, let to):
      return Rate.widget(amount: amount, from: from, to: to, rate: try await rate(from: from, to: to))
    case .time(let cities, let unknown): return WorldTime.widget(cities, unknown: unknown)
    case .departures(let words, let kind):
      let planner = TripPlanner(fetch: fetch, maps: maps, clock: hour)
      do { return try await planner.departures(try await planner.place(words), by: kind) } catch let trouble
        as WidgetTrouble
      { throw trouble } catch { throw WidgetTrouble(Self.words(error, "the times")) }
    case .trip(let from, let to, let by):
      let last = Mutex<WidgetCard?>(nil)
      try await trip(from, to, by) { card in last.withLock { $0 = card } }
      guard let card = last.withLock({ $0 }) else { throw WidgetTrouble("I couldn’t find the way.") }
      return card
    }
  }

  private func forecast(_ words: String) async throws(WidgetTrouble) -> (WeatherPlace, Forecast) {
    do {
      let place = try await place(words)
      return (place, try await decode(Forecast.self, Forecast.url(place)))
    } catch let trouble as WidgetTrouble { throw trouble } catch {
      throw WidgetTrouble(Self.words(error, "the weather"))
    }
  }

  private func place(_ words: String) async throws -> WeatherPlace {
    let key = words.lowercased()
    if Place.isHere(words) { return try await hereabouts() }
    if let known = places[key] { return known }
    let found = try await decode(WeatherPlace.Answer.self, WeatherPlace.url(words)).results ?? []
    guard let place = WeatherPlace.pick(words, from: found) else {
      throw WidgetTrouble("I couldn’t find \(words).")
    }
    places[key] = place
    return place
  }

  /// Where the Mac is, to the nearest kilometre, before anything is sent.
  private func hereabouts() async throws -> WeatherPlace {
    var here = try await maps.here()
    (here.latitude, here.longitude) = ((here.latitude * 100).rounded() / 100, (here.longitude * 100).rounded() / 100)
    let town = try? await maps.town(here)
    return WeatherPlace(
      name: town?.name ?? "Here", latitude: here.latitude, longitude: here.longitude, country: nil, region: nil,
      countryCode: town?.country)
  }

  private func rate(from: String, to: String) async throws(WidgetTrouble) -> Double {
    let key = from + to
    if let known = rates[key], .now - known.at < Self.rateLife { return known.rate }
    do {
      let answer = try await decode(Rate.self, Rate.url(from: from, to: to))
      guard let rate = answer.rates[to], rate > 0, rate.isFinite else { throw URLError(.resourceUnavailable) }
      rates[key] = (rate, .now)
      return rate
    } catch let error as URLError where error.code == .resourceUnavailable {
      throw WidgetTrouble("I don’t have a rate for \(from) and \(to).")
    } catch {
      throw WidgetTrouble(Self.words(error, "the rate"))
    }
  }

  private func decode<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
    try JSONDecoder().decode(type, from: try await fetch(url))
  }

  static func words(_ error: any Error, _ what: String) -> String {
    switch (error as? URLError)?.code {
    case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: "I can’t get \(what): the Mac is offline."
    case .timedOut: "I couldn’t get \(what): the service took too long."
    default: "I couldn’t get \(what) just now."
    }
  }
}
