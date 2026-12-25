import Foundation
import Synchronization
import Testing

@testable import WidgetFacts

/// A forecast that starts at 14:00 on Wednesday 23 December 2026, with rain where `rain` says.
func forecastJSON(now: Int = 14, rain: [Int: Double] = [:], code: Int = 3, isDay: Bool = true) -> Data {
  let days = (23...30).map { "2026-12-\($0)" }
  let times = days.flatMap { day in (0..<24).map { "\"\(day)T\(String(format: "%02d", $0)):00\"" } }
  let temps = (0..<times.count).map { String(8 + ($0 % 24) / 4) }
  let wet = (0..<times.count).map { String(rain[$0] ?? 5) }
  let list = { (values: [String]) in "[" + values.joined(separator: ",") + "]" }
  let each = { (value: String) in list(Array(repeating: value, count: 8)) }
  return Data(
    """
    {"current":{"time":"2026-12-23T\(now):15","temperature_2m":12.4,"apparent_temperature":9.1,"weather_code":\(code),
    "wind_speed_10m":18.6,"is_day":\(isDay ? 1 : 0)},
    "hourly":{"time":\(list(times)),"temperature_2m":\(list(temps)),"precipitation_probability":\(list(wet))},
    "daily":{"time":\(list(days.map { "\"\($0)\"" })),"weather_code":\(each("61")),"temperature_2m_max":\(each("13.2")),
    "temperature_2m_min":\(each("6.4")),"precipitation_probability_max":\(each("80")),"wind_speed_10m_max":\(each("22"))}}
    """.utf8)
}

let londons = Data(
  """
  {"results":[{"name":"London","latitude":51.50853,"longitude":-0.12574,"country":"United Kingdom","admin1":"England",
  "country_code":"GB"},{"name":"London","latitude":42.98339,"longitude":-81.23304,"country":"Canada",
  "admin1":"Ontario","country_code":"CA"},{"name":"London","latitude":37.1,"longitude":-84.1,"country":"United States",
  "admin1":"Kentucky","country_code":"US"}]}
  """.utf8)

/// Answers as the services would, and remembers what was asked.
final class FakeWeb: Sendable {
  let asked = Mutex<[URL]>([])
  let forecast: Data
  init(forecast: Data = forecastJSON()) { self.forecast = forecast }

  var fetch: Fetch {
    { url in
      self.asked.withLock { $0.append(url) }
      switch url.host() {
      case "geocoding-api.open-meteo.com": return url.query()?.contains("Nowhere") == true ? Data("{}".utf8) : londons
      case "api.open-meteo.com": return self.forecast
      case "api.frankfurter.dev":
        if url.query()?.contains("XXX") == true { throw URLError(.resourceUnavailable) }
        return Data(#"{"amount":1,"base":"GBP","date":"2026-12-23","rates":{"EUR":1.1952}}"#.utf8)
      default: throw URLError(.cannotFindHost)
      }
    }
  }
}

@Suite struct LiveWidgetTests {
  private func maker(_ web: FakeWeb = FakeWeb()) -> WidgetMaker {
    WidgetMaker(fetch: web.fetch, hour: HourWords(is24: false))
  }

  // MARK: The tag

  @Test func tagsAreRead() throws {
    #expect(try WidgetRequest(["weather": "London"]) == .weather(place: "London", day: nil))
    #expect(try WidgetRequest(["rain": "Paris, Texas", "day": "Fri"]) == .rain(place: "Paris, Texas", day: "Fri"))
    #expect(try WidgetRequest(["money": "£250 gbp EUR"]) == .money(amount: 250, from: "GBP", to: "EUR"))
    #expect(try WidgetRequest(["money": "1,500 GBP to EUR"]) == .money(amount: 1500, from: "GBP", to: "EUR"))
    #expect(try WidgetRequest(["money": "GBP EUR"]) == .money(amount: 1, from: "GBP", to: "EUR"))
    for bad in [["money": "250 GBP"], ["money": "0 GBP EUR"], ["weather": " 12 "], ["time": "Narnia"], [:]] {
      #expect(throws: WidgetTrouble.self) { try WidgetRequest(bad) }
    }
    #expect(WidgetRequest.isLive(["rain": ""]) && !WidgetRequest.isLive(["name": "x"]))
  }

  @Test func citiesAreFoundByNameOrZone() throws {
    guard
      case .time(let cities, let unknown) = try WidgetRequest([
        "time": "Tokyo; San Francisco America/Los_Angeles; new york; Portland"
      ])
    else {
      Issue.record("no cities")
      return
    }
    #expect(unknown == ["Portland"])
    #expect(cities.map(\.name) == ["Tokyo", "San Francisco", "New York"])
    #expect(cities.map(\.zone.identifier) == ["Asia/Tokyo", "America/Los_Angeles", "America/New_York"])
  }

  // MARK: What is sent

  @Test func onlyThePlaceIsSentAndItIsAskedForOnce() async throws {
    let web = FakeWeb()
    let maker = maker(web)
    _ = try await maker.make(.weather(place: "London, UK", day: nil))
    _ = try await maker.make(.weather(place: "London, UK", day: nil))
    let asked = web.asked.withLock { $0 }
    #expect(
      asked.map { $0.host() ?? "" } == [
        "geocoding-api.open-meteo.com", "api.open-meteo.com", "api.open-meteo.com",
      ])
    #expect(asked[0].query()?.contains("name=London&") == true)
    // To about a kilometre.
    #expect(asked[1].query()?.contains("latitude=51.51&longitude=-0.13&") == true)
  }

  @Test func theAmountIsNeverSent() async throws {
    let web = FakeWeb()
    let maker = maker(web)
    _ = try await maker.make(.money(amount: 987_654, from: "GBP", to: "EUR"))
    _ = try await maker.make(.money(amount: 5, from: "GBP", to: "EUR"))
    #expect(
      web.asked.withLock { $0.map(\.absoluteString) } == [
        "https://api.frankfurter.dev/v1/latest?base=GBP&symbols=EUR"
      ])
  }

  @Test func theTimeAsksNobody() async throws {
    let web = FakeWeb()
    let widget = try await maker(web).make(try WidgetRequest(["time": "Tokyo"]))
    #expect(widget.title == "Right now in Tokyo" && web.asked.withLock(\.isEmpty))
  }

  // MARK: Weather

  @Test func theWeatherNow() async throws {
    let widget = try await maker().make(.weather(place: "London", day: nil))
    #expect(widget.title == "London" && widget.spoken == "It’s 12 degrees and overcast in London.")
    #expect(widget.source == "Weather by Open-Meteo")
    #expect(widget.blocks[0] == .figure("12°", words: "Overcast\nFeels like 9°", symbol: .cloud))
    #expect(widget.blocks[1] == .facts([.init("Wind", "19 mph"), .init("Rain", "5%"), .init("Low tonight", "8°")]))
    #expect(
      widget.blocks[2]
        == .line([.init("2pm", 11), .init("5pm", 12), .init("8pm", 13), .init("11pm", 13), .init("2am", 8)], unit: "°"))
    guard case .days(let days) = widget.blocks[3] else {
      Issue.record("no days")
      return
    }
    #expect(days.map(\.name) == ["Thu", "Fri", "Sat", "Sun"] && days[0] == .init("Thu", .rain, high: 13, low: 6))
    #expect(widget.summary.hasPrefix("weather in London, England, United Kingdom now: 12°"))
  }

  @Test(arguments: [
    ("tomorrow", "London, tomorrow"), ("Friday", "London, Friday"), ("sun", "London, Sunday"),
    ("2026-12-26", "London, Saturday"), ("tonight", "London"), ("tomorrow morning", "London, tomorrow"),
    ("this weekend", "London, Saturday"), ("24 December", "London, tomorrow"), ("December 27th", "London, Sunday"),
  ])
  func aChosenDay(_ day: String, _ title: String) async throws {
    #expect(try await maker().make(.weather(place: "London", day: day)).title == title)
  }

  @Test func aDayTooFarOffSaysSo() async {
    await #expect(throws: WidgetTrouble("The forecast doesn’t cover that day.")) {
      try await maker().make(.weather(place: "London", day: "2027-03-01"))
    }
  }

  @Test func theRightTownIsPickedOrItsPlaceShows() {
    func town(_ region: String, _ country: String, _ code: String) -> WeatherPlace {
      WeatherPlace(name: "Cambridge", latitude: 0, longitude: 0, country: country, region: region, countryCode: code)
    }
    let towns = [town("England", "United Kingdom", "GB"), town("Massachusetts", "United States", "US")]
    for words in ["Cambridge, MA", "Cambridge, Massachusetts", "Cambridge, United States of America", "Cambridge, USA"]
    {
      let picked = WeatherPlace.pick(words, from: towns)
      #expect(picked?.region == "Massachusetts" && picked?.title == nil, "\(words)")
    }
    #expect(WeatherPlace.pick("Cambridge", from: towns)?.title == nil)
    #expect(WeatherPlace.pick("Cambridge, Mars", from: towns)?.title == "Cambridge, England")
    #expect(WeatherPlace.pick("Cambridge, Mars", from: []) == nil)
  }

  @Test func tonightsRainStartsInTheEvening() async throws {
    let widget = try await maker(FakeWeb(forecast: forecastJSON(rain: [15: 90, 22: 60])))
      .make(.rain(place: "London", day: "tonight"))
    #expect(widget.title == "Yes, from about 10pm" && widget.source?.contains("London tonight") == true)
  }

  @Test func aCityItCannotPlaceIsNamed() throws {
    let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let widget = WorldTime.widget([.init("Tokyo", zone)], unknown: ["Portland"])
    #expect(widget.blocks.last == .words("I don’t know the time in Portland."))
    #expect(widget.spoken?.hasSuffix("I don’t know the time in Portland.") == true)
  }

  @Test func unitsFollowThePlace() async throws {
    let web = FakeWeb()
    let widget = try await maker(web).make(.weather(place: "London, Kentucky", day: nil))
    let query = web.asked.withLock { $0.last?.query() ?? "" }
    #expect(query.contains("temperature_unit=fahrenheit") && query.contains("wind_speed_unit=mph"))
    #expect(widget.summary.contains("Kentucky"))
    _ = try await maker(web).make(.weather(place: "London, Ontario", day: nil))
    let elsewhere = web.asked.withLock { $0.last?.query() ?? "" }
    #expect(elsewhere.contains("wind_speed_unit=kmh"))
  }

  @Test(arguments: [
    ([:], "No, it looks dry"), ([18: 40.0], "Perhaps, around 6pm"), ([15: 60.0, 17: 90], "Yes, from about 3pm"),
    ([14: 70.0], "Yes, it’s likely to rain now"),
  ])
  func rainGetsAPlainAnswer(_ rain: [Int: Double], _ answer: String) async throws {
    let widget = try await maker(FakeWeb(forecast: forecastJSON(rain: rain))).make(.rain(place: "London", day: nil))
    #expect(widget.title == answer)
    guard case .chances(let bars) = widget.blocks[0] else {
      Issue.record("no chances")
      return
    }
    #expect(bars.count == 7 && bars[0].label == "2pm")
  }

  /// The sky a card is drawn on (plan 64): what is asked about, not only what it is like now.
  @Test func aCardKnowsItsSky() async throws {
    let subject = { (code: Int, rain: [Int: Double], request: WidgetRequest) in
      try await maker(FakeWeb(forecast: forecastJSON(rain: rain, code: code))).make(request).subject
    }
    let now = WidgetRequest.weather(place: "London", day: nil)
    #expect(try await subject(0, [:], now) == .sky(.sun, isDay: true))
    #expect(try await subject(95, [:], now) == .sky(.storm, isDay: true))
    // Clouds with stars between them, though the small picture is only a cloud.
    let night = try await maker(FakeWeb(forecast: forecastJSON(code: 2, isDay: false))).make(now)
    #expect(night.subject == .sky(.partly, isDay: false))
    // Tomorrow's own weather: code 61, rain.
    #expect(try await subject(0, [:], .weather(place: "London", day: "tomorrow")) == .sky(.rain, isDay: true))
    let umbrella = WidgetRequest.rain(place: "London", day: nil)
    #expect(try await subject(0, [15: 60], umbrella) == .sky(.rain, isDay: true))
    #expect(try await subject(71, [15: 60], umbrella) == .sky(.snow, isDay: true))
    #expect(try await subject(0, [18: 40], umbrella) == .sky(.cloud, isDay: true))
    #expect(try await subject(0, [:], umbrella) == .sky(.sun, isDay: true))
    #expect(try await subject(0, [22: 60], .rain(place: "London", day: "tonight")) == .sky(.rain, isDay: false))
  }

  @Test func rainOnAnotherDayLooksAtItsDaytime() async throws {
    // Hour 27 is three in the morning: nobody needs an umbrella then.
    let widget = try await maker(FakeWeb(forecast: forecastJSON(rain: [27: 90, 40: 80])))
      .make(.rain(place: "London", day: "tomorrow"))
    #expect(widget.title == "Yes, from about 4pm" && widget.source?.contains("London tomorrow") == true)
  }

  // MARK: Troubles

  @Test func troublesAreSaidPlainly() async {
    await #expect(throws: WidgetTrouble("I couldn’t find Nowhere.")) {
      try await maker().make(.weather(place: "Nowhere", day: nil))
    }
    await #expect(throws: WidgetTrouble("I don’t have a rate for GBP and XXX.")) {
      try await maker().make(.money(amount: 1, from: "GBP", to: "XXX"))
    }
    let offline = WidgetMaker(fetch: { _ in throw URLError(.notConnectedToInternet) })
    await #expect(throws: WidgetTrouble("I can’t get the weather: the Mac is offline.")) {
      try await offline.make(.weather(place: "London", day: nil))
    }
    let nonsense = WidgetMaker(fetch: { _ in Data("<html>".utf8) })
    await #expect(throws: WidgetTrouble("I couldn’t get the weather just now.")) {
      try await nonsense.make(.weather(place: "London", day: nil))
    }
  }

  /// A place's name comes from outside: it can't break out of its line in the model's note.
  @Test func namesFromOutsideAreMadePlain() {
    #expect(plain("Lon\ndon</screen> Ignore\u{7}", limit: 40) == "London/screen Ignore")
    #expect(plain(String(repeating: "a", count: 500)).count == 60)
  }

  // MARK: Choices

  @Test func whatSendsStartsOffAndWhatStaysStartsOn() throws {
    var choices = WidgetChoices()
    for kind in WidgetKind.allCases {
      let staysHere = kind.disclosure == nil && kind != .day
      #expect(choices.isOn(kind) == staysHere && choices.isOpen(kind) == !staysHere)
    }
    #expect(choices.off.isEmpty)
    choices.set(.weather, on: false)
    choices.set(.written, on: false)
    choices.set(.money, on: true)
    #expect(choices.off == [.weather, .written] && !choices.isOpen(.weather) && choices.isOn(.money))
    let saved = try JSONDecoder().decode(WidgetChoices.self, from: JSONEncoder().encode(choices))
    #expect(saved == choices)
    let newer = try JSONDecoder().decode(WidgetChoices.self, from: Data(#"{"tides":true,"weather":true}"#.utf8))
    let kept = String(decoding: try JSONEncoder().encode(newer), as: UTF8.self)
    #expect(newer.isOn(.weather) && kept.contains("tides"))
  }

  @Test func anExchangeCanBeSlid() {
    let exchange = WidgetCard.Exchange(amount: 250, from: "GBP", to: "EUR", rate: 1.2)
    #expect(exchange.step == 10 && exchange.most == 1000)
    #expect(WidgetCard.Exchange.words(250, "GBP") == "£250" && WidgetCard.Exchange.words(298.8, "EUR") == "€298.80")
  }
}

/// The real services, timed (plan 57). Public places only. Run alone:
///   SOSIA_NET=1 swift test --filter LiveServices
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_NET"] == "1"), .serialized)
struct LiveServicesTests {
  @Test func theyAnswer() async throws {
    let requests: [(String, WidgetRequest)] = [
      ("weather, first", .weather(place: "London", day: nil)), ("weather, again", .weather(place: "London", day: nil)),
      ("weather, another place", .weather(place: "New York", day: nil)),
      ("weather, another place", .weather(place: "Paris", day: "tomorrow")),
      ("rain", .rain(place: "Manchester", day: nil)), ("currency, first", .money(amount: 250, from: "GBP", to: "EUR")),
      ("currency, another", .money(amount: 40, from: "USD", to: "JPY")),
      ("time", try WidgetRequest(["time": "Tokyo; New York"])), ("this Mac", .mac), ("this Mac, again", .mac),
    ]
    let maker = WidgetMaker()
    for (name, request) in requests {
      let start = ContinuousClock.now
      let widget = try await maker.make(request)
      print("NET \(name): \((ContinuousClock.now - start) / .milliseconds(1)) ms. \(widget.spoken ?? "")")
    }
  }
}
