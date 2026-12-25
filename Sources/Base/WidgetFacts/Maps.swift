import AppKit
import CoreLocation
import MapKit

/// What Apple's maps do for a trip (plan 58). Tests pass their own.
public struct Maps: Sendable {
  /// The place the words mean, near another when there is one.
  var find: @Sendable (_ words: String, _ near: Place?) async throws -> Place
  /// On foot, by bike or by car.
  var way:
    @Sendable (_ kind: Trip.Way.Kind, _ from: Place, _ to: Place, _ moment: TripTime.Moment?) async throws ->
      Trip.Way
  /// How long public transport takes. Apple gives no steps.
  var transit: @Sendable (_ from: Place, _ to: Place, _ moment: TripTime.Moment?) async throws -> Int
  var picture: @Sendable (_ way: Trip.Way) async throws -> MapPicture
  /// Where the Mac is.
  var here: @Sendable () async throws -> Place
  /// The town at a place, and its country.
  var town: @Sendable (_ place: Place) async throws -> (name: String, country: String?)

  public static let apple = Maps(
    find: { try await AppleMaps.find($0, near: $1) },
    way: { try await AppleMaps.way($0, from: $1, to: $2, moment: $3) },
    transit: { try await AppleMaps.transit(from: $0, to: $1, moment: $2) },
    picture: { try await AppleMaps.picture($0) },
    here: { try await Whereabouts.shared.here() }, town: { try await AppleMaps.town($0) })
}

@MainActor
enum AppleMaps {
  static let source = "Apple Maps"

  /// Towns and places found already. Never one looked for near "here".
  private static var towns: [String: CLLocationCoordinate2D] = [:]
  private static var known: [String: Place] = [:]

  /// "Brandenburg Gate, Berlin" asked whole can find a street of a like name in another town. So the town first, then
  /// the name inside it.
  static func find(_ words: String, near: Place?) async throws -> Place {
    let key = near?.isHere == true ? nil : words.lowercased() + "|" + (near?.point ?? "")
    if let key, let known = known[key] { return known }
    let place = try await look(words, near: near)
    if let key { known[key] = place }
    return place
  }

  private static func look(_ words: String, near: Place?) async throws -> Place {
    let parts = words.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    var middle = near?.spot
    if parts.count == 2 { middle = await town(parts[1]) }
    if let middle, let name = parts.first, let item = try? await search(name, round: middle) {
      return place(item, words)
    }
    try Task.checkCancellation()
    return place(try await search(words, round: nil), words)
  }

  private static func town(_ words: String) async -> CLLocationCoordinate2D? {
    let key = words.lowercased()
    if let known = towns[key] { return known }
    let found = try? await MKGeocodingRequest(addressString: words)?.mapItems.first?.location.coordinate
    towns[key] = found
    return found
  }

  private static func search(_ words: String, round middle: CLLocationCoordinate2D?) async throws -> MKMapItem {
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = words
    if let middle {
      request.region = MKCoordinateRegion(center: middle, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
    }
    guard let item = try await MKLocalSearch(request: request).start().mapItems.first else {
      throw MKError(.placemarkNotFound)
    }
    return item
  }

  private static func place(_ item: MKMapItem, _ words: String) -> Place {
    let spot = item.location.coordinate
    var name = plain(item.name ?? words)
    let town = item.addressRepresentations?.cityName.map { plain($0) }
    // Not in the town asked for, as far as its name says: the card says where it is, so a wrong one is plain.
    let asked = words.split(separator: ",").dropFirst().first?.trimmingCharacters(in: .whitespaces)
    if let town, let asked, !name.localizedCaseInsensitiveContains(town),
      !asked.localizedCaseInsensitiveContains(town), !town.localizedCaseInsensitiveContains(asked)
    {
      name += ", \(town)"
    }
    var place = Place(
      name, area: town,
      latitude: spot.latitude, longitude: spot.longitude, country: item.addressRepresentations?.region?.identifier)
    place.zone = item.timeZone
    return place
  }

  static func town(_ place: Place) async throws -> (name: String, country: String?) {
    let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
    let known = try await MKReverseGeocodingRequest(location: location)?.mapItems.first?.addressRepresentations
    return (known?.cityName.map { plain($0) } ?? "Here", known?.region?.identifier)
  }

  private static func directions(
    _ from: Place, _ to: Place, _ type: MKDirectionsTransportType, _ moment: TripTime.Moment?
  )
    -> MKDirections
  {
    let request = MKDirections.Request()
    let item = { (place: Place) in
      MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil)
    }
    (request.source, request.destination, request.transportType) = (item(from), item(to), type)
    if let moment, moment.isArrival { request.arrivalDate = moment.at } else { request.departureDate = moment?.at }
    return MKDirections(request: request)
  }

  static func way(_ kind: Trip.Way.Kind, from: Place, to: Place, moment: TripTime.Moment?) async throws -> Trip.Way {
    let type: MKDirectionsTransportType = kind == .walk ? .walking : kind == .cycle ? .cycling : .automobile
    guard let route = try await directions(from, to, type, moment).calculate().routes.first else {
      throw MKError(.directionsNotFound)
    }
    var way = Trip.Way(kind, minutes: max(1, Int((route.expectedTravelTime / 60).rounded())))
    way.details = [Trip.distance(route.distance, miles: from.usesMiles || to.usesMiles)]
    let road = plain(route.name, limit: 40)
    if kind == .drive, !road.isEmpty { way.details.append("by \(road)") }
    var points = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: route.polyline.pointCount)
    route.polyline.getCoordinates(&points, range: NSRange(location: 0, length: points.count))
    let line = points.map { Trip.Spot(latitude: $0.latitude, longitude: $0.longitude) }
    way.legs = [
      Trip.Leg(
        name: kind.title, minutes: way.minutes ?? 0, words: "to \(to.name)", colour: kind == .walk ? nil : 0x1A66E0,
        line: line)
    ]
    way.source = source
    return way
  }

  static func transit(from: Place, to: Place, moment: TripTime.Moment?) async throws -> Int {
    let estimate = try await directions(from, to, .transit, moment).calculateETA()
    return max(1, Int((estimate.expectedTravelTime / 60).rounded()))
  }

  // MARK: - The picture

  nonisolated private static let size = MapPicture.size

  /// The map round the whole way, with the way drawn on it. Light, as the card is (plan 64).
  static func picture(_ way: Trip.Way) async throws -> MapPicture {
    let lines = way.legs.filter { $0.line.count > 1 && $0.line.allSatisfy(\.isReal) }
    var area = MKMapRect.null
    for spot in lines.flatMap(\.line) { area = area.union(MKMapRect(origin: MKMapPoint(spot.spot), size: MKMapSize())) }
    guard !area.isNull else { throw MKError(.directionsNotFound) }
    let options = MKMapSnapshotter.Options()
    // Room round it for the ends, and never closer than a few streets.
    let least = 300 * MKMapPointsPerMeterAtLatitude(lines[0].line[0].latitude)
    var rect = area.insetBy(
      dx: -max(area.width * 0.12, (least - area.width) / 2), dy: -max(area.height * 0.18, (least - area.height) / 2))
    // A map's y goes down from the north, so this is room at the top.
    let title = rect.height * MapPicture.titled / (1 - MapPicture.titled)
    rect = MKMapRect(x: rect.minX, y: rect.minY - title, width: rect.width, height: rect.height + title)
    options.mapRect = rect
    options.size = size
    options.appearance = NSAppearance(named: .aqua)
    options.pointOfInterestFilter = .excludingAll
    let map = try await MKMapSnapshotter(options: options).start()
    guard let image = map.image.cgImage(forProposedRect: nil, context: nil, hints: nil), let canvas = canvas() else {
      throw MKError(.unknown)
    }
    canvas.draw(image, in: CGRect(origin: .zero, size: size))
    // AppKit's points are from the bottom, as this canvas's are.
    let place = { (spot: Trip.Spot) in map.point(for: spot.spot) }
    for leg in lines { stroke(leg, leg.line.map(place), on: canvas) }
    if let start = lines.first?.line.first, let end = lines.last?.line.last {
      for spot in [start, end].map(place) { pin(spot, on: canvas) }
    }
    guard let drawn = canvas.makeImage() else { throw MKError(.unknown) }
    return MapPicture(image: drawn)
  }

  /// A made-up map with this way on it, for an example: it asks nobody. `points` are in the picture's own points, from
  /// the bottom left, a list for each leg.
  nonisolated static func sketch(_ legs: [(leg: Trip.Leg, points: [CGPoint])]) -> MapPicture? {
    guard let canvas = canvas() else { return nil }
    let (wide, high) = (size.width, size.height)
    canvas.setFillColor(UInt32(0xF3F1EA).cgColour)
    canvas.fill(CGRect(origin: .zero, size: size))
    canvas.setFillColor(UInt32(0xCFE5C4).cgColour)
    canvas.fill([CGRect(x: 8, y: 104, width: 66, height: 52), CGRect(x: 248, y: 128, width: 58, height: 38)])
    let white = UInt32(0xFFFFFF).cgColour
    for step in -4..<12 {
      let along = CGFloat(step) * 36
      line([CGPoint(x: along, y: high), CGPoint(x: along + 120, y: 0)], step % 4 == 0 ? 6 : 2.5, white, on: canvas)
      line([CGPoint(x: 0, y: along), CGPoint(x: wide, y: along + 60)], step % 4 == 0 ? 6 : 2.5, white, on: canvas)
    }
    let river = [(0.0, 26.0), (90, 40), (180, 22), (270, 34), (360, 24)].map { CGPoint(x: $0.0, y: $0.1) }
    line(river, 20, UInt32(0xA9D3EA).cgColour, on: canvas)
    for (leg, points) in legs { stroke(leg, points, on: canvas) }
    for spot in [legs.first?.points.first, legs.last?.points.last].compactMap({ $0 }) { pin(spot, on: canvas) }
    return canvas.makeImage().map(MapPicture.init)
  }

  /// A walk's dots, and round the ends.
  nonisolated private static let ink: UInt32 = 0x3B4554

  nonisolated private static func pin(_ spot: CGPoint, on canvas: CGContext) {
    dot(spot, 7, ink, on: canvas)
    dot(spot, 6, 0xFFFFFF, on: canvas)
    dot(spot, 3.5, 0x2E61B5, on: canvas)
  }

  nonisolated private static func canvas() -> CGContext? {
    let scale = 2.0
    let canvas = CGContext(
      data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    canvas?.scaleBy(x: scale, y: scale)
    canvas?.setLineCap(.round)
    canvas?.setLineJoin(.round)
    return canvas
  }

  nonisolated private static func stroke(_ leg: Trip.Leg, _ points: [CGPoint], on canvas: CGContext) {
    guard let colour = leg.colour else {
      canvas.setLineDash(phase: 0, lengths: [0.1, 7])
      line(points, 6.5, CGColor(red: 1, green: 1, blue: 1, alpha: 1), on: canvas)
      line(points, 4, ink.cgColour, on: canvas)
      canvas.setLineDash(phase: 0, lengths: [])
      return
    }
    line(points, 7, CGColor(red: 0, green: 0, blue: 0, alpha: 0.5), on: canvas)
    line(points, 4.5, colour.cgColour, on: canvas)
  }

  nonisolated private static func line(_ points: [CGPoint], _ width: CGFloat, _ colour: CGColor, on canvas: CGContext) {
    canvas.addLines(between: points)
    canvas.setLineWidth(width)
    canvas.setStrokeColor(colour)
    canvas.strokePath()
  }

  nonisolated private static func dot(_ centre: CGPoint, _ radius: CGFloat, _ colour: UInt32, on canvas: CGContext) {
    canvas.setFillColor(colour.cgColour)
    canvas.fillEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
  }
}

extension UInt32 {
  /// 0xRRGGBB.
  fileprivate var cgColour: CGColor {
    CGColor(
      srgbRed: Double(self >> 16 & 0xFF) / 255, green: Double(self >> 8 & 0xFF) / 255, blue: Double(self & 0xFF) / 255,
      alpha: 1)
  }
}

extension Trip.Spot {
  fileprivate var spot: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

extension Place {
  fileprivate var spot: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

  /// As the crow flies, in kilometres.
  func distance(to other: Place) -> Double {
    CLLocation(latitude: latitude, longitude: longitude)
      .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude)) / 1000
  }
}
