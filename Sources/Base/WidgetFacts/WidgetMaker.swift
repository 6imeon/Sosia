import Foundation
import Synchronization

/// Makes live widgets (plan 57). It asks a service only for a request it is given: whether the owner allows that kind is
/// checked before it gets here.
public actor WidgetMaker {
  private let fetch: Fetch
  private let hour: HourWords
  private let maps: Maps
  private let diary: Diary
  private let flights: Flights
  private let fares: FareFinder
  private let news: NewsReader
  /// Has the owner's model search the web, and gives the lines it wrote.
  public typealias FareFinder = @Sendable (FareAsk) async throws -> String
  /// Asks FlightAware with the owner's key. Throws when none is saved.
  public typealias Flights = @Sendable (URL) async throws -> Data
  /// Places found and rates fetched already, so asking again is quicker and sends less.
  private var places: [String: WeatherPlace] = [:]
  private var rates: [String: (rate: Double, at: ContinuousClock.Instant)] = [:]
  private static let rateLife: Duration = .seconds(3600)
  /// Routes just asked for: the same trip again, soon, asks TfL and Transitous nothing.
  private var routes: [URL: Data] = [:]
  private static let routeLife: Duration = .seconds(60)

  public init(
    fetch: @escaping Fetch = WebFetch.live, hour: HourWords = .mac, maps: Maps = .apple, diary: Diary = .apple,
    flights: @escaping Flights = { _ in throw URLError(.userAuthenticationRequired) },
    fares: @escaping FareFinder = { _ in throw URLError(.unsupportedURL) }, news: NewsReader? = nil
  ) {
    (self.fetch, self.hour, self.maps, self.diary) = (fetch, hour, maps, diary)
    (self.flights, self.fares, self.news) = (flights, fares, news ?? .none)
  }

  /// `key`: reads the owner's own, each time.
  public static func flightAware(key: @escaping @Sendable () -> String?) -> Flights {
    { url in
      guard let key = key() else {
        throw WidgetTrouble("Flight status needs your FlightAware key. You can add it in Settings, under Widgets.")
      }
      return try await WebFetch.get(url, key: ("x-apikey", key))
    }
  }

  /// The card, then again each time more of it comes. The first with a spoken line has the answer. It ends early when
  /// nobody is reading it any more.
  public nonisolated func steps(_ request: WidgetRequest) -> AsyncThrowingStream<WidgetCard, any Error> {
    AsyncThrowingStream { steps in
      let work = Task {
        do {
          if case .trip(let from, let to, let by, let time) = request {
            try await trip(from, to, by, time) { steps.yield($0) }
          } else if case .fares(let ask) = request {
            // The search takes a while, so the card and its button come first.
            steps.yield(Fares.card(ask, .looking))
            steps.yield(await priced(ask))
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
    _ from: String, _ to: String, _ by: Trip.Way.Kind?, _ time: TripTime?,
    show: @escaping @Sendable (WidgetCard) -> Void
  ) async throws(WidgetTrouble) {
    let planner = TripPlanner(fetch: { try await self.route($0) }, maps: maps, clock: hour)
    do {
      let (start, end) = try await planner.places(from, to)
      try await planner.plan(from: start, to: end, by: by, time: time, show: show)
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
    // A timer is the app's to run: this is only how it looks.
    case .timer(.start(let length), let name): return Countdown(name ?? "Timer", length).card()
    case .timer: throw WidgetTrouble("There’s no timer running.")
    case .mac: return ThisMac.read().card
    case .calendar(let day): return try await calendar(day)
    case .flight(let code, let day): return try await flight(code, day)
    case .fares(let ask): return await priced(ask)
    case .news(let ask): return try await news.card(ask)
    case .departures(let words, let kind):
      let planner = TripPlanner(fetch: fetch, maps: maps, clock: hour)
      do { return try await planner.departures(try await planner.place(words), by: kind) } catch let trouble
        as WidgetTrouble
      { throw trouble } catch { throw WidgetTrouble(Self.words(error, "the times")) }
    case .trip(let from, let to, let by, let time):
      let last = Mutex<WidgetCard?>(nil)
      try await trip(from, to, by, time) { card in last.withLock { $0 = card } }
      guard let card = last.withLock({ $0 }) else { throw WidgetTrouble("I couldn’t find the way.") }
      return card
    }
  }

  /// The card is up already, so a trouble is said on it, beside its button.
  private func priced(_ ask: FareAsk) async -> WidgetCard {
    do {
      let found = Fares.read(try await fares(ask))
      return Fares.card(ask, found.isEmpty ? .none("I couldn’t find a price for that trip.") : .found(found))
    } catch {
      return Fares.card(ask, .none((error as? WidgetTrouble)?.words ?? "I couldn’t look for fares just now."))
    }
  }

  private func calendar(_ words: String, now: Date = .now) async throws(WidgetTrouble) -> WidgetCard {
    guard let (day, title) = Self.day(words, now: now) else { throw WidgetTrouble("Which day do you mean?") }
    do {
      return Diary.card(try await diary.events(day), day, title: title, clock: hour, now: now)
    } catch let trouble as WidgetTrouble { throw trouble } catch {
      throw WidgetTrouble("I couldn’t read your calendar.")
    }
  }

  /// "today", "tomorrow", "Friday" or 2027-02-10, and how it is said.
  static func day(_ words: String, now: Date, in zone: TimeZone? = nil) -> (DateInterval, String)? {
    var calendar = Calendar.current
    if let zone { calendar.timeZone = zone }
    let word = words.lowercased()
    var english = Calendar(identifier: .gregorian)
    english.locale = Locale(identifier: "en_GB")
    let today = calendar.startOfDay(for: now)
    let start: Date?
    var title = word
    if ["today", "now", "tonight"].contains(word) {
      (start, title) = (today, "today")
    } else if word == "tomorrow" {
      start = calendar.date(byAdding: .day, value: 1, to: today)
    } else if word.count > 2,
      let weekday = english.weekdaySymbols.firstIndex(where: { $0.lowercased().hasPrefix(word) })
    {
      let ahead = (weekday + 1 - calendar.component(.weekday, from: today) + 7) % 7
      (start, title) = (calendar.date(byAdding: .day, value: ahead, to: today), "on \(english.weekdaySymbols[weekday])")
    } else {
      let parts = word.split(separator: "-").compactMap { Int($0) }
      guard parts.count == 3 else { return nil }
      // The Mac's own calendar may count years another way.
      var gregorian = Calendar(identifier: .gregorian)
      gregorian.timeZone = calendar.timeZone
      start = gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
      title = "on " + (start?.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB"))) ?? "")
    }
    return start.flatMap { calendar.dateInterval(of: .day, for: $0) }.map { ($0, title) }
  }

  private func flight(_ code: String, _ day: String?, now: Date = .now) async throws(WidgetTrouble) -> WidgetCard {
    do {
      let answer = try JSONDecoder().decode(
        FlightAware.Answer.self, from: try await flights(FlightAware.url(code, now: now)))
      guard let flight = FlightAware.pick(answer.flights, day: day.map { Self.date($0, now: now) }, now: now) else {
        throw WidgetTrouble("I couldn’t find \(code). FlightAware knows from yesterday to two days ahead.")
      }
      return FlightAware.card(flight, clock: hour, now: now)
    } catch let trouble as WidgetTrouble { throw trouble } catch {
      switch (error as? URLError)?.code {
      case .userAuthenticationRequired:
        throw WidgetTrouble("FlightAware didn’t take the key. You can change it in Settings, under Widgets.")
      case .resourceUnavailable: throw WidgetTrouble("I couldn’t find \(code).")
      default: throw WidgetTrouble(Self.words(error, "the flight"))
      }
    }
  }

  /// A day word as 2027-02-10. A date stays as it is.
  private static func date(_ words: String, now: Date) -> String {
    day(words, now: now)?.0.start.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) ?? words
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
