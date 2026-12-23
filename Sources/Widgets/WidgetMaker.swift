import Foundation

/// Makes live widgets (plan 57). It asks a service only for a request it is given: whether the owner allows that kind is
/// checked before it gets here.
public actor WidgetMaker {
  private let fetch: Fetch
  private let hour: HourWords
  /// Places found and rates fetched already, so asking again is quicker and sends less.
  private var places: [String: WeatherPlace] = [:]
  private var rates: [String: (rate: Double, at: ContinuousClock.Instant)] = [:]
  private static let rateLife: Duration = .seconds(3600)

  public init(fetch: @escaping Fetch = WebFetch.live, hour: HourWords = .mac) {
    (self.fetch, self.hour) = (fetch, hour)
  }

  public func make(_ request: WidgetRequest) async throws(WidgetTrouble) -> WidgetCard {
    switch request {
    case .weather(let words, let day):
      let (place, forecast) = try await forecast(words)
      return try forecast.widget(place, day: day, clock: hour)
    case .rain(let words, let day):
      let (place, forecast) = try await forecast(words)
      return try forecast.rain(place, day: day, clock: hour)
    case .money(let amount, let from, let to):
      return Rate.widget(amount: amount, from: from, to: to, rate: try await rate(from: from, to: to))
    case .time(let cities, let unknown): return WorldTime.widget(cities, unknown: unknown)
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
    if let known = places[key] { return known }
    let found = try await decode(WeatherPlace.Answer.self, WeatherPlace.url(words)).results ?? []
    guard let place = WeatherPlace.pick(words, from: found) else {
      throw WidgetTrouble("I couldn’t find \(words).")
    }
    places[key] = place
    return place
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
