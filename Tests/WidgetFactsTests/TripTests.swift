import AppKit
import Foundation
import MapKit
import Synchronization
import Testing

@testable import WidgetFacts

private let kingsCross = Place("King's Cross", area: "London", latitude: 51.5308, longitude: -0.1238, country: "GB")
private let towerBridge = Place("Tower Bridge", area: "London", latitude: 51.5055, longitude: -0.0754, country: "GB")
private let louvre = Place("Louvre Museum", area: "Paris", latitude: 48.8606, longitude: 2.3376, country: "FR")
private let gareDuNord = Place("Gare du Nord", area: "Paris", latitude: 48.8809, longitude: 2.3553, country: "FR")

private let tflTrip = """
  {"journeys":[{"duration":81,"arrivalDateTime":"2026-12-24T01:20:00","legs":[{"duration":81,"mode":{"id":"walking"},
  "arrivalPoint":{"commonName":"50 SHAD THAMES, LONDON"}}]},{"duration":31,"startDateTime":"2026-12-23T23:15:00","arrivalDateTime":"2026-12-23T23:46:00",
  "fare":{"totalCost":300},"legs":[{"duration":6,"mode":{"id":"walking"},"arrivalPoint":{"commonName":
  "King's Cross St. Pancras Underground Station"},"path":{"lineString":"[[51.53,-0.12],[51.53,-0.124]]","stopPoints":
  []}},{"duration":14,"mode":{"id":"tube"},"arrivalPoint":{"commonName":"Tower Hill Underground Station"},"path":{
  "lineString":"[[51.53,-0.124],[51.51,-0.077]]","stopPoints":[{},{},{},{},{},{}]},"routeOptions":[{"name":"Circle"}],
  "disruptions":[{"description":"Circle Line: Minor delays\\nwhile we fix a signal."}]},{"duration":11,"mode":
  {"id":"walking"},"arrivalPoint":{"commonName":"50 SHAD THAMES, LONDON"}}]}]}
  """

private let transitousTrip = """
  {"itineraries":[{"duration":1500,"startTime":"2026-12-24T10:06:00Z","endTime":"2026-12-24T10:31:00Z","legs":[{"mode":"WALK","duration":240,"to":{"name":
  "Louvre - Rivoli","tz":"Europe/Paris"}},{"mode":"SUBWAY","duration":600,"to":{"name":"Châtelet","tz":"Europe/Paris"},
  "displayName":"1","routeColor":"FFCD00","intermediateStops":[{"name":"x"}],"legGeometry":{"points":
  "_p~iF~ps|U_ulLnnqC_mqNvxq`@","precision":5}},{"mode":"WALK","duration":20,"to":{"name":"Châtelet"}},{"mode":
  "SUBURBAN","duration":480,"to":{"name":"Gare du Nord"},"displayName":"RER B","routeColor":"003CA6"},{"mode":"WALK",
  "duration":180,"to":{"name":"END","tz":"Europe/Paris"}}]}],"direct":[]}
  """

private struct Offline: Error {}

/// Answers for TfL and Transitous, and Apple's part made up.
private final class World: Sendable {
  let asked = Mutex<[URL]>([])
  let answers: [String: String]
  let isDriveFound: Bool

  init(
    _ answers: [String: String] = ["api.tfl.gov.uk": tflTrip, "api.transitous.org": transitousTrip], drive: Bool = true
  ) { (self.answers, isDriveFound) = (answers, drive) }

  var hosts: [String] { asked.withLock { $0.compactMap { $0.host() } } }

  func fetch(_ url: URL) async throws -> Data {
    asked.withLock { $0.append(url) }
    guard let answer = answers[url.host() ?? ""] else { throw URLError(.resourceUnavailable) }
    return Data(answer.utf8)
  }

  var maps: Maps {
    Maps(
      find: { words, _ in
        guard let place = [kingsCross, towerBridge, louvre, gareDuNord].first(where: { words.hasPrefix($0.name) })
        else {
          throw MKError(.placemarkNotFound)
        }
        return place
      },
      way: { kind, _, to, _ in
        if kind == .drive, !self.isDriveFound { throw Offline() }
        var way = Trip.Way(kind, minutes: 22)
        let line = [Trip.Spot(latitude: 51.5, longitude: 0), Trip.Spot(latitude: 51.6, longitude: 0)]
        way.legs = [Trip.Leg(name: kind.title, minutes: 22, words: "to \(to.name)", colour: 1, line: line)]
        return way
      }, transit: { _, _, _ in 40 }, picture: { _ in MapPicture(image: dot) },
      here: {
        Place("Here", latitude: 51.503399, longitude: -0.127456, isHere: true)
      }, town: { _ in ("London", "GB") })
  }

  var maker: WidgetMaker { WidgetMaker(fetch: fetch, hour: HourWords(is24: true), maps: maps) }
}

private let dot: CGImage = {
  let canvas = CGContext(
    data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  return canvas!.makeImage()!
}()

private func trip(_ card: WidgetCard) throws -> Trip {
  guard case .trip(let trip) = card.blocks.first else { throw Offline() }
  return trip
}

@Suite struct TripTests {
  // MARK: The tag

  @Test func tagsAreRead() throws {
    #expect(
      try WidgetRequest(["from": "King's Cross", "to": "Tower Bridge, London", "by": "underground"])
        == .trip(from: "King's Cross", to: "Tower Bridge, London", by: .tube))
    #expect(
      try WidgetRequest(["departures": "Oxford Circus", "by": "rocket"]) == .departures(place: "Oxford Circus", by: nil)
    )
    for bad in [["to": "Paris"], ["from": "Paris", "to": "paris"], ["from": "", "to": "Paris"], ["departures": ""]] {
      #expect(throws: WidgetTrouble.self) { try WidgetRequest(bad) }
    }
  }

  @Test func hereNeedsMyLocationToo() throws {
    #expect(try WidgetRequest(["from": "Here", "to": "Paris"]).needs == [.trip, .location])
    #expect(try WidgetRequest(["departures": "here"]).needs == [.trip, .location])
    #expect(try WidgetRequest(["weather": "here"]).needs == [.weather, .location])
    #expect(try WidgetRequest(["from": "Hereford", "to": "Paris"]).needs == [.trip])
  }

  // MARK: Which way, and who is asked

  @Test func inLondonTfLIsAskedAndTransitousIsNot() async throws {
    let world = World()
    let card = try await world.maker.make(.trip(from: "King's Cross", to: "Tower Bridge", by: nil))
    let trip = try trip(card)
    #expect(Set(world.hosts) == ["api.tfl.gov.uk"] && world.hosts.count == 2)
    #expect(card.title == "King's Cross to Tower Bridge")
    #expect(trip.chosen == .tube && trip.ways.map(\.kind) == [.tube, .bus, .cycle, .walk, .drive])
    #expect(trip.ways.allSatisfy { $0.map != nil && $0.buttons.count == 2 })
    #expect(card.spoken == "It’s about 31 minutes by tube, on the Circle line.")
  }

  @Test func elsewhereTransitousIsAskedAndTfLIsNot() async throws {
    let world = World()
    let card = try await world.maker.make(.trip(from: "Louvre Museum, Paris", to: "Gare du Nord, Paris", by: .bus))
    let trip = try trip(card)
    #expect(world.hosts == ["api.transitous.org"])
    #expect(trip.chosen == .bus && trip.ways.map(\.kind) == [.bus, .cycle, .walk, .drive])
    #expect(card.spoken?.hasPrefix("It’s about 25 minutes by bus, on the Metro 1 and RER B") == true)
    #expect(world.asked.withLock { $0[0].query()?.contains("transitModes=BUS,COACH") } == true)
  }

  /// Transitous refuses a most below the number it looks for, so both are said.
  @Test func transitousIsAskedForAsManyAsItMayGive() throws {
    let place = Place("A", latitude: 1, longitude: 2)
    let query = try #require(Transitous.url(place, place, nil).query())
    #expect(query.contains("numItineraries=3") && query.contains("maxItineraries=3"))
  }

  @Test func aTrainKnownByItsNumberGoesByWhoRunsIt() throws {
    let times = try JSONDecoder().decode(
      Transitous.Times.self,
      from: Data(
        """
        {"stopTimes":[{"place":{"name":"Piccadilly","departure":"2026-12-24T09:00:00Z"},"mode":"REGIONAL_RAIL",
        "headsign":"Manchester Airport","displayName":"NT064600","routeShortName":"","agencyName":"Northern"}]}
        """.utf8))
    #expect(Transitous.departures(times).map(\.line) == ["Northern"])
  }

  @Test func withNoRouteThereIsStillApplesTotal() async throws {
    let world = World(["api.transitous.org": #"{"itineraries":[]}"#])
    let trip = try trip(try await world.maker.make(.trip(from: "Louvre Museum", to: "Gare du Nord", by: nil)))
    #expect(trip.way?.minutes == 40 && trip.way?.legs.isEmpty == true)
  }

  /// A way that can't be had goes, and the next one takes its place in view.
  @Test func aWayThatFailsGivesWayToAnother() async throws {
    let world = World([:], drive: false)
    let card = try await world.maker.make(.trip(from: "King's Cross", to: "Tower Bridge", by: .bus))
    #expect(try trip(card).ways.map(\.kind) == [.cycle, .walk])
    #expect(card.spoken?.hasPrefix("I couldn’t find a way by bus. It’s about 22 minutes ") == true)
  }

  @Test func aPlaceNobodyKnowsIsSaidPlainly() async {
    await #expect(throws: WidgetTrouble("I couldn’t find Narnia.")) {
      try await World().maker.make(.trip(from: "King's Cross", to: "Narnia", by: nil))
    }
  }

  @Test func theSameTripTwiceIsAskedOnce() async throws {
    let world = World()
    let maker = world.maker
    for _ in 0..<2 { _ = try await maker.make(.trip(from: "Louvre Museum", to: "Gare du Nord", by: nil)) }
    #expect(world.hosts.count == 1)
  }

  @Test func nobodyIsOfferedAFortyKilometreWalk() {
    let brighton = Place("Brighton", latitude: 50.82, longitude: -0.14)
    #expect(TripPlanner.kinds(kingsCross, brighton, by: nil) == [.transit, .drive])
    #expect(TripPlanner.kinds(kingsCross, brighton, by: .walk).contains(.walk))
    let nextDoor = Place("St Pancras", latitude: 51.5314, longitude: -0.1261)
    #expect(TripPlanner.likely(kingsCross, nextDoor, [.tube, .walk], by: nil) == .walk)
  }

  /// The card shows as soon as anything is known, and has its line once the way asked for is.
  @Test func theCardFillsInAsAnswersCome() async throws {
    var cards: [WidgetCard] = []
    for try await card in World().maker.steps(.trip(from: "King's Cross", to: "Tower Bridge", by: .tube)) {
      cards.append(card)
    }
    #expect(cards.count > 2)
    let first = try #require(cards.firstIndex { $0.spoken != nil })
    #expect(cards[first...].allSatisfy { $0.spoken == cards[first].spoken })
    #expect(try trip(cards[cards.count - 1]).ways.allSatisfy { $0.map != nil })
  }

  // MARK: When

  private static let now = Date(timeIntervalSince1970: 1_798_074_000)  // Thursday 24 December 2026, 01:00 in London

  private func moment(_ tag: [String: String]) throws -> TripTime.Moment? {
    try TripTime(tag)?.moment(in: try #require(TimeZone(identifier: "Europe/London")), now: Self.now)
  }

  @Test func aTimeIsRead() throws {
    let hour = 3600.0
    #expect(try moment([:]) == nil && moment(["leave": "today"]) == nil && moment(["leave": "now"]) == nil)
    #expect(try moment(["leave": "today 09:30"])?.at == Self.now + 8.5 * hour)
    #expect(try moment(["leave": "2026-12-24T09:30"])?.at == Self.now + 8.5 * hour)
    #expect(try moment(["leave": "09:00", "day": "tomorrow"])?.at == Self.now + 32 * hour)
    // A day with no hour leaves at eight, and an hour gone by today is tomorrow's.
    #expect(try moment(["day": "tomorrow"])?.at == Self.now + 31 * hour)
    #expect(try moment(["leave": "00:00"])?.at == Self.now + 23 * hour)
    #expect(try moment(["arrive": "Saturday 17:30"]) == .init(at: Self.now + 64.5 * hour, isArrival: true))
    // Every weekday, written as the model writes it.
    for (ahead, day) in ["Thursday", "Friday", "Saturday", "Sunday", "Monday", "Tuesday", "Wednesday"].enumerated() {
      #expect(try moment(["leave": "\(day) 09:00"])?.at == Self.now + (8 + 24 * Double(ahead)) * hour, "\(day)")
    }
    #expect(try moment(["leave": "Today 09:00"])?.at == Self.now + 8 * hour)
    // Just gone is now, and a weekday whose hour has gone is next week's.
    let nine = Self.now + 8 * hour + 20
    let zone = try #require(TimeZone(identifier: "Europe/London"))
    #expect(try TripTime(["leave": "09:00"])?.moment(in: zone, now: nine) == nil)
    #expect(
      try TripTime(["leave": "Thursday 07:30"])?.moment(in: zone, now: nine)?.at == Self.now + (6.5 + 168) * hour)
    #expect(try moment(["leave": "tonight"])?.at == Self.now + 18 * hour)
    #expect(try moment(["leave": "tomorrow afternoon"])?.at == Self.now + 36 * hour)
    // In York on Saturday is no early start.
    #expect(try moment(["arrive": "Saturday"]) == .init(at: Self.now + 55 * hour))
    for bad in [["leave": "25:00"], ["leave": "soon"], ["arrive": "2026-12-20 09:00"], ["arrive": "today 00:30"]] {
      #expect(throws: WidgetTrouble.self, "\(bad)") { try moment(bad) }
    }
  }

  @Test func bothServicesAreToldTheTime() throws {
    let time = TripTime.Moment(at: Self.now + 8.5 * 3600, isArrival: true)
    let tfl = try #require(TfL.url(kingsCross, towerBridge, .tube, time).query())
    #expect(tfl.contains("date=20261224&time=0930&timeIs=Arriving"))
    let other = try #require(Transitous.url(louvre, gareDuNord, .tube, time).query())
    #expect(other.contains("time=2026-12-24T09:30:00Z&arriveBy=true"))
    #expect(try Transitous.url(louvre, gareDuNord, .tube).query()?.contains("time=") == false)
  }

  /// What the owner met: at one in the morning, seven hours of night buses "arrived first" (plan 62).
  @Test func aNightOfBusesLosesToTheMorningsTrain() {
    let hour = 3600.0
    let journeys = [(0.2, 7.6), (0.6, 7.6), (4.5, 8.0), (4.9, 8.6)].map {
      (start: Self.now + $0.0 * hour, end: Self.now + $0.1 * hour)
    }
    #expect(TripTime.best(journeys, nil) { $0 }?.start == Self.now + 4.5 * hour)
    // To be there by a time: the last that is in time, never one that is late.
    let by = TripTime.Moment(at: Self.now + 8.1 * hour, isArrival: true)
    #expect(TripTime.best(journeys, by) { $0 }?.start == Self.now + 4.5 * hour)
    let early = TripTime.Moment(at: Self.now + hour, isArrival: true)
    #expect(TripTime.best(journeys, early) { $0 } == nil)
  }

  @Test func aMissingTrainIsSaidEvenWithApplesTotal() async throws {
    let world = World(["api.transitous.org": #"{"itineraries":[]}"#])
    let card = try await world.maker.make(
      .trip(from: "King's Cross", to: "Gare du Nord", by: .tube, time: try TripTime(["leave": "2099-01-01 09:00"])))
    #expect(card.spoken?.hasPrefix("I couldn’t find a way by train. It’s about 40 minutes by public transport") == true)
    #expect(card.spoken?.contains("leaving on 1 January at 09:00") == true)
    // The model can say when it leaves, and driving is for that day too.
    #expect(card.summary.contains("leaving on 1 January at 09:00") && card.summary.contains("no way by train found"))
    #expect(try trip(card).ways.last?.details.first == "On 1 January")
  }

  @Test func aDriveToArriveByLeavesInTime() {
    var way = Trip.Way(.drive, minutes: 50)
    let clock = HourWords(is24: true)
    var (from, to) = (kingsCross, towerBridge)
    (from.zone, to.zone) = (.gmt, .gmt)
    way.set(.init(at: Self.now + 16 * 3600, isArrival: true), from: from, to: to, clock: clock, now: Self.now)
    #expect(way.details == ["16:10 to 17:00"] && way.later == "leaving at 16:10 and getting there at 17:00")
  }

  @Test func anotherDayIsSaid() throws {
    let zone = try #require(TimeZone(identifier: "Europe/London"))
    var way = Trip.Way(.tube, minutes: 60)
    way.set(
      from: Self.now + 32 * 3600, in: zone, to: Self.now + 33 * 3600,
      in: try #require(TimeZone(identifier: "Europe/Paris")), clock: HourWords(is24: true), now: Self.now)
    #expect(way.details == ["Tomorrow", "09:00 to 11:00"])
    #expect(TripTime.dayWords(Self.now + 60 * 3600, in: zone, now: Self.now) == "on Saturday")
    #expect(TripTime.dayWords(Self.now + 240 * 3600, in: zone, now: Self.now) == "on 3 January")
  }

  // MARK: What the services say

  @Test func aTfLAnswerIsReadInOrder() async throws {
    let trip = try trip(try await World().maker.make(.trip(from: "King's Cross", to: "Tower Bridge", by: .tube)))
    let way = try #require(trip.way)
    #expect(way.details == ["23:15 to 23:46", "£3.00"])
    #expect(way.legs.map(\.name) == ["Walk", "Circle line", "Walk"] && way.legs[1].colour == 0xFFD300)
    #expect(
      way.legs.map(\.words) == ["to King's Cross St. Pancras", "6 stops, to Tower Hill", "to Tower Bridge"])
    #expect(way.notice?.contains("Minor delays") == true && way.notice?.contains("\n") == false)
  }

  @Test func aTransitousAnswerIsReadInOrder() async throws {
    let trip = try trip(try await World().maker.make(.trip(from: "Louvre Museum", to: "Gare du Nord", by: nil)))
    let way = try #require(trip.way)
    // The change of twenty seconds is no step. The time is Paris's own.
    #expect(way.legs.map(\.name) == ["Walk", "Metro 1", "RER B", "Walk"] && way.details == ["11:06 to 11:31"])
    #expect(way.legs[1].words == "2 stops, to Châtelet" && way.legs[3].words == "to Gare du Nord")
    #expect(way.sourcePage != nil && way.legs[1].line.count == 3)
  }

  /// Google's own example of its way of writing a line.
  @Test func linesAreDecoded() {
    let spots = Transitous.spots(.init(points: "_p~iF~ps|U_ulLnnqC_mqNvxq`@", precision: 5))
    #expect(spots.map(\.latitude) == [38.5, 40.7, 43.252] && spots.map(\.longitude) == [-120.2, -120.95, -126.453])
    for bad in ["_p~iF", "\u{1}\u{2}", "", "~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~"] {
      #expect(Transitous.spots(.init(points: bad, precision: 5)).count < 2)
    }
    #expect(Transitous.spots(.init(points: "_p~iF~ps|U", precision: 99)).isEmpty)
    #expect(TfL.spots("[[51.5,-0.1],[1],[51.6,-0.2]]").count == 2 && TfL.spots("nonsense").isEmpty)
  }

  @Test func linesKeepTheirOwnColours() {
    #expect(Transitous.colour("FFCD00") == 0xFFCD00 && Transitous.colour("003CA6") == 0x003CA6)
    #expect(Transitous.colour("000000") == 0 && Transitous.colour(nil) == Trip.Leg.plainColour)
  }

  @Test func transitousIsToldWhoAsks() {
    #expect(Transitous.agent.hasPrefix("Sosia/") && Transitous.agent.contains("https://github.com/6imeon/Sosia"))
  }

  // MARK: Links

  @Test func mapsOpenTheSameTrip() throws {
    let links = Trip.Way.Kind.tube.buttons(from: kingsCross, to: towerBridge).compactMap { button -> String? in
      if case .open(let url) = button.action { url.absoluteString } else { nil }
    }
    #expect(links[0].hasPrefix("https://www.google.com/maps/dir/?api=1&origin=King's%20Cross,%20London&destination="))
    #expect(links[0].hasSuffix("&travelmode=transit") && links[1].hasSuffix("&dirflg=r"))
    let here = Place("Here", latitude: 51.5, longitude: 0, isHere: true)
    #expect(
      Trip.Way.Kind.walk.buttons(from: here, to: towerBridge).allSatisfy {
        if case .open(let url) = $0.action { !url.absoluteString.contains("51.5") } else { false }
      })
  }

  // MARK: Departures

  @Test func departuresAreSortedAndThinned() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let bus = { (line: String, minutes: Double) in
      Departure(line: line, to: "Honor Oak", at: now.addingTimeInterval(minutes * 60))
    }
    let picked = Departure.pick([bus("63", 12), bus("46", 7), bus("63", 3), bus("63", 20)])
    #expect(picked.map(\.line) == ["63", "46", "63"])
    #expect(picked.map { $0.wait(now) } == ["3 min", "7 min", "12 min"])
    #expect(bus("63", 0.5).wait(now) == "Due" && bus("63", -0.5).wait(now) == nil)
    let card = Departure.card("King's Cross", picked, source: "x", page: nil, now: now)
    #expect(card.spoken == "Next is the 63 to Honor Oak in 3 minutes.")
    // It is told, not pieced together: "Tooting min" stays as it is.
    #expect(card.summary.contains("46 to Honor Oak in 7 minutes"))
  }

  @Test func theNearestStopsAreAsked() throws {
    let stops = try JSONDecoder().decode(
      TfL.Stops.self,
      from: Data(
        """
        {"stopPoints":[{"id":"4","commonName":"d","modes":["bus"],"distance":90},{"id":"1","commonName":"a","modes":
        ["bus"],"distance":5},{"id":"2","commonName":"b","modes":["bus"],"distance":6,"lines":[{}]},{"id":"3","commonName":"c","modes":
        ["bus"],"distance":7,"lines":[]},{"id":"5","commonName":"e","modes":["national-rail"],"distance":1},{"id":"6","commonName":
        "f","modes":["tube"],"distance":200}]}
        """.utf8))
    #expect(TfL.nearest(stops).map(\.id) == ["1", "2", "4", "6"])
  }

  // MARK: Here

  /// Weather needs only the nearest kilometre, so that is all that leaves.
  @Test func weatherHereIsToTheNearestKilometre() async throws {
    let web = FakeWeb()
    let maker = WidgetMaker(fetch: web.fetch, hour: HourWords(is24: true), maps: World().maps)
    #expect(try await maker.make(.weather(place: "here", day: nil)).title == "London")
    let asked = web.asked.withLock { $0 }
    #expect(asked.count == 1 && asked[0].query()?.contains("latitude=51.50&longitude=-0.13&") == true)
  }

  /// The owner is told that the model never hears where they are.
  @Test func theModelIsNotToldWhereHereIs() async throws {
    let weather = WidgetMaker(fetch: FakeWeb().fetch, hour: HourWords(is24: true), maps: World().maps)
    for request in [WidgetRequest.weather(place: "here", day: nil), .rain(place: "Here", day: nil)] {
      let card = try await weather.make(request)
      #expect(card.toldTitle == "Here" && !card.summary.contains("London"), "\(card.summary)")
    }
    let card = try await World().maker.make(.trip(from: "here", to: "Tower Bridge", by: .tube))
    #expect(card.summary.contains("Tube 31 min") && !card.summary.contains("St. Pancras"))
    #expect(card.spoken?.contains("Circle line") == true)
  }

  /// A link to "here" would have to say where that is.
  @Test func aTripToHereHasNoLinks() async throws {
    let card = try await World().maker.make(.trip(from: "King's Cross", to: "here", by: .tube))
    #expect(card.title == "King's Cross to here" && card.shownButtons.isEmpty)
  }

  @Test func aTrainThatLeavesLaterSaysSo() {
    let start = Date(timeIntervalSince1970: 5 * 3600)
    var way = Trip.Way(.tube, minutes: 20)
    let clock = HourWords(is24: true)
    way.set(from: start, in: .gmt, to: start + 1200, in: .gmt, clock: clock, now: start - 7200)
    #expect(way.later == "leaving at 05:00 and getting there at 05:20" && way.details == ["05:00 to 05:20"])
    let card = Trip(from: kingsCross, to: towerBridge, ways: [way], chosen: .tube).card()
    #expect(card.spoken == "It’s about 20 minutes by tube, leaving at 05:00 and getting there at 05:20.")
    // In summer London is an hour ahead of what its times would mean as they are written.
    #expect(TfL.date("2026-07-01T12:00:00") == (try? Date("2026-07-01T11:00:00Z", strategy: .iso8601)))
  }

  private let stop = #"""
    {"stopPoints":[{"id":"A","commonName":"Wimbledon Park Underground Station","modes":["tube"],"distance":5},
    {"id":"B","commonName":"Victoria Station","stopLetter":"J","modes":["bus"],"distance":9}]}
    """#

  private func departures(tube: String?) async throws -> WidgetCard {
    let (stop, bus) = (
      stop,
      #"[{"lineName":"185","destinationName":"Victoria","modeName":"bus","timeToStation":60},"#
        + #"{"lineName":"24","destinationName":"Hampstead Heath","modeName":"bus","timeToStation":600}]"#
    )
    let maker = WidgetMaker(
      fetch: { url in
        if url.path().hasSuffix("/A/Arrivals") {
          guard let tube else { throw URLError(.timedOut) }
          return Data(tube.utf8)
        }
        return Data((url.path().hasSuffix("/B/Arrivals") ? bus : stop).utf8)
      }, hour: HourWords(is24: true), maps: World().maps)
    return try await maker.make(.departures(place: "King's Cross", by: nil))
  }

  /// A bus that ends here isn't leaving, but a train to Wimbledon does leave Wimbledon Park.
  @Test func onlyWhatLeavesIsListed() async throws {
    let card = try await departures(
      tube: #"[{"lineName":"District","destinationName":"Wimbledon Underground Station","modeName":"tube","#
        + #""platformName":"Westbound - Platform 1","timeToStation":130}]"#)
    guard case .departures(let list)? = card.blocks.first else { throw Offline() }
    #expect(list.map(\.to) == ["Wimbledon", "Hampstead Heath"])
    #expect(list.map(\.platform) == ["Wimbledon Park, Westbound", "Victoria Station, stop J"])
  }

  @Test func aStopThatDoesNotAnswerLeavesTheOthers() async throws {
    guard case .departures(let list)? = try await departures(tube: nil).blocks.first else { throw Offline() }
    #expect(list.map(\.line) == ["24"])
  }

  @Test func linesOffTheEarthAreLeftOut() {
    #expect(TfL.spots("[[51.5,-0.1],[5150000,-0.2],[1e999,0]]").count < 2)
    #expect(Transitous.spots(.init(points: "_p~iF~ps|U_ulLnnqC_mqNvxq`@", precision: 1)).isEmpty)
  }

  @Test func timesAreWrittenAsTheMacDoes() throws {
    let (day, half) = (HourWords(is24: true), HourWords(is24: false))
    #expect(day.time(in: "2026-12-24T00:05:00") == "00:05" && half.time(in: "2026-12-24T00:05:00") == "12:05am")
    #expect(half.time(in: "2026-12-24T15:46:00") == "3:46pm" && day.time(in: "nonsense") == nil)
    let zone = try #require(TimeZone(identifier: "Europe/Paris"))
    #expect(day.time(Date(timeIntervalSince1970: 0), in: zone) == "01:00")
    #expect(Trip.minutes(60) == "1 h" && Trip.minutes(81) == "1 h 21" && Trip.distance(5490, miles: false) == "5.5 km")
  }
}

/// Apple's maps and TfL, timed (plan 58). Public places only. Run alone: SOSIA_NET=1 swift test --filter LiveTrip
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_NET"] == "1"), .serialized)
struct LiveTripTests {
  @Test func theyAnswer() async throws {
    let trips: [(String, String, Trip.Way.Kind?)] = [
      ("King's Cross, London", "Tower Bridge, London", .tube), ("Oxford Circus", "Greenwich, London", .bus),
      ("Times Square, New York", "JFK Airport, New York", .drive),
      ("Alexanderplatz, Berlin", "Brandenburg Gate, Berlin", .walk), ("King's Cross", "Tower Bridge, London", nil),
    ]
    // Transitous needs a name behind each question, so this leaves it out unless told: SOSIA_TRANSITOUS=1.
    let asksTransitous = ProcessInfo.processInfo.environment["SOSIA_TRANSITOUS"] == "1"
    let maker = WidgetMaker(fetch: { url in
      if url.host() == Transitous.host, !asksTransitous { throw URLError(.resourceUnavailable) }
      return try await WebFetch.live(url)
    })
    for (from, to, by) in trips {
      let start = ContinuousClock.now
      let since = { (ContinuousClock.now - start) / .milliseconds(1) }
      var (first, answer, map, last): (Double?, Double?, Double?, WidgetCard?) = (nil, nil, nil, nil)
      for try await card in maker.steps(.trip(from: from, to: to, by: by)) {
        first = first ?? since()
        if card.spoken != nil { answer = answer ?? since() }
        if try trip(card).way?.map != nil { map = map ?? since() }
        last = card
      }
      let ms = { (time: Double?) in time.map { String(Int($0)) } ?? "none" }
      print("NET \(last?.title ?? ""): first \(ms(first)), answer \(ms(answer)), map \(ms(map)), all \(ms(since())) ms")
      print("NET   \(last?.spoken ?? "")  \(last?.summary ?? "")")
      if let folder = ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"], let last {
        for way in try trip(last).ways {
          guard let map = way.map else { continue }
          try NSBitmapImageRep(cgImage: map.image).representation(using: .png, properties: [:])?
            .write(to: URL(filePath: folder).appending(path: "map-\(to.prefix(5))-\(way.kind.rawValue).png"))
        }
      }
    }
    for (place, by) in [
      ("King's Cross, London", Trip.Way.Kind?.none), ("Victoria Station, London", .bus),
      ("Oxford Circus, London", .tube),
    ] {
      let start = ContinuousClock.now
      let card = try await maker.make(.departures(place: place, by: by))
      print(
        "NET departures \(place): \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms. \(card.spoken ?? "") \(card.summary)"
      )
    }
  }
}

/// Transitous, timed (plan 58). Public places only, and few of them: volunteers run it, and each question carries Sosia's
/// name and page. Run alone, seldom: SOSIA_TRANSITOUS=1 swift test --filter LiveTransitous
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_TRANSITOUS"] == "1"), .serialized)
struct LiveTransitousTests {
  @Test func itAnswers() async throws {
    print("NET as \(Transitous.agent)")
    let maker = WidgetMaker(fetch: { url in
      let start = ContinuousClock.now
      defer {
        print("NET   \(url.host() ?? "") \(url.path()) \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms")
      }
      return try await WebFetch.live(url)
    })
    let trips = [
      ("Gare du Nord, Paris", "Louvre, Paris"), ("Alexanderplatz, Berlin", "Brandenburg Gate, Berlin"),
      ("Manchester Piccadilly, Manchester", "Etihad Stadium, Manchester"),
      ("Grand Central Terminal, New York", "Brooklyn Museum, New York"),
    ]
    for (from, to) in trips {
      let start = ContinuousClock.now
      do {
        var last: WidgetCard?
        for try await card in maker.steps(.trip(from: from, to: to, by: .transit)) { last = card }
        print(
          "NET \(last?.title ?? ""), all \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms: \(last?.spoken ?? "")"
        )
        for way in last?.trip?.ways ?? [] where way.source == Transitous.source {
          print("NET   " + way.legs.map { "\($0.name) \($0.minutes) min \($0.words)" }.joined(separator: " > "))
        }
      } catch { print("NET \(from) to \(to): \(error)") }
    }
    for place in ["Gare du Nord, Paris", "Manchester Piccadilly, Manchester"] {
      do {
        let card = try await maker.make(.departures(place: place, by: nil))
        print("NET departures \(place): \(card.spoken ?? "") \(card.summary)")
      } catch { print("NET departures \(place): \(error)") }
    }
  }

  /// One trip, told whole: SOSIA_TRIP="London; York; train"
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_TRIP"] != nil)) func oneTrip() async throws {
    for trip in ProcessInfo.processInfo.environment["SOSIA_TRIP"]?.split(separator: "|") ?? [] {
      let parts = trip.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
      let start = ContinuousClock.now
      let since = { Int((ContinuousClock.now - start) / .milliseconds(1)) }
      let request = try WidgetRequest([
        "from": parts[0], "to": parts[1], "by": parts[2], "leave": parts.count > 3 ? parts[3] : "today",
      ])
      print("NET == \(trip) \(request)")
      do {
        var last: WidgetCard?
        for try await card in WidgetMaker().steps(request) {
          if last?.spoken == nil, let line = card.spoken { print("NET \(since()) ms: \(line)") }
          last = card
        }
        print("NET \(last?.title ?? "") \(since()) ms: \(last?.summary ?? "")")
        for way in last?.trip?.ways ?? [] {
          print("NET   \(way.title) \(way.minutes ?? -1) \(way.details) \(way.source) map \(way.map != nil)")
        }
      } catch { print("NET \(since()) ms: \(error)") }
    }
  }
}
