import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import WidgetFacts

@MainActor
@Suite struct WidgetDrawingTests {
  /// One of each block, with example facts.
  static let examples: [WidgetCard] = [
    sky(.example(.weather), .cloud), sky(.example(.location), .rain),
    WidgetCard(
      "Pounds to euros", blocks: [.exchange(.init(amount: 250, from: "GBP", to: "EUR", rate: 1.1952))],
      source: "1 GBP is 1.1952 EUR. Daily rate by Frankfurter"),
    WidgetCard(
      "Right now",
      blocks: [
        .cities([
          .init("London", TimeZone(identifier: "Europe/London") ?? .gmt),
          .init("Tokyo", TimeZone(identifier: "Asia/Tokyo") ?? .gmt),
        ])
      ]),
    WidgetLines.read(
      "# Five tallest buildings\n! 828 m | Burj Khalifa, the tallest since 2010 | star\n~ bars | Burj Khalifa 828 | "
        + "Merdeka 118 679 | Shanghai Tower 632 | Makkah Clock Tower 601\n| | Swift | Rust\n| Best for | Apple apps | "
        + "Systems, servers\n| Packages | Swift Package Manager | Cargo\n- Pick Swift for Mac apps\n- 0:00 | Hardest "
        + "topic first\n- 0:25 | Break: stand up, get some water and look out of the window", isWhole: true),
    WidgetCard.offer(.weather), WidgetCard.offer(.trip), .example(.timer), .example(.list), .example(.mac),
    .example(.day), .example(.flight), .example(.fares), WidgetCard.offer(.fares),
    WidgetCard.offer(.flight, hasKey: false), WidgetCard.offer(.day),
    trip(),
    WidgetCard(
      "King’s Cross",
      blocks: [
        .departures([
          departure("63", "Honor Oak", 3, 0xDC241F), departure("Northern", "Morden", 4, 0x000000),
          departure("Circle", "Edgware Road (Circle Line)", 7, 0xFFD300),
          departure("Hammersmith & City", "Barking", 12, 0xF3A9BB), departure("RE1", "Magdeburg Hauptbahnhof", -2, nil),
        ])
      ], source: "Powered by TfL Open Data"),
    WidgetCard("Front Door", blocks: [.camera(.init(.live))]),
    WidgetCard(
      "Front Door", blocks: [.camera(.init(.words("The picture stopped."), shape: 0.75))],
      buttons: [.init("Show again", .camera, isMain: true)]),
  ].compactMap { $0 }

  /// With a button, as a real one has, under another sky.
  static func sky(_ card: WidgetCard, _ symbol: WidgetCard.Symbol, isDay: Bool = true) -> WidgetCard {
    var card = card
    card.subject = .sky(symbol, isDay: isDay)
    card.buttons = [.init("Open Weather", .open(URL(filePath: "/")))]
    return card
  }

  /// The shortest calendar card.
  static let emptyDay: WidgetCard = {
    var card = WidgetCard.example(.day)
    card.blocks = [.words("Nothing in your calendar.")]
    return card
  }()

  /// One that has rung, with a long name.
  static let rung: WidgetCard = {
    var timer = Countdown("Take the sourdough out of the big oven", 60)
    timer.pause()
    timer.pausedLeft = 0
    return timer.card()
  }()

  /// The other skies, to look at.
  static let skies: [WidgetCard] = [
    (WidgetCard.Symbol.sun, true), (.moon, false), (.partly, true), (.partly, false), (.cloud, false), (.fog, true),
    (.rain, false), (.snow, true), (.snow, false), (.storm, true), (.fog, false),
  ].map { sky(.example(.weather), $0, isDay: $1) }

  private static func departure(_ line: String, _ to: String, _ minutes: Double, _ colour: UInt32?) -> Departure {
    Departure(
      line: line, to: to, platform: "King’s Cross Station, stop D", at: .now.addingTimeInterval(minutes * 60 + 5),
      colour: colour)
  }

  /// A trip with its map: SOSIA_WIDGET_MAP=<png> to see a real one.
  private static func trip() -> WidgetCard {
    let card = WidgetCard.example(.trip)
    guard case .trip(var trip) = card.blocks.first else { return card }
    let picture = ProcessInfo.processInfo.environment["SOSIA_WIDGET_MAP"].flatMap { NSImage(contentsOfFile: $0) }
    if let real = picture?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      trip.ways[0].map = MapPicture(image: real)
    }
    trip.ways[0].notice = "Circle line: minor delays while we fix a signal at Edgware Road."
    trip.ways[0].buttons = [
      .init("Google Maps", .open(URL(filePath: "/")), isMain: true), .init("Apple Maps", .open(URL(filePath: "/"))),
    ]
    return WidgetCard(card.title, blocks: [.trip(trip)])
  }

  /// Every block takes room, and none is wider than the card.
  @Test func everyBlockDraws() {
    for widget in Self.examples + Self.skies {
      let host = NSHostingView(rootView: WidgetPicture(widget))
      #expect(host.fittingSize.width == (widget.camera == nil ? Tokens.Widget.width : Tokens.Widget.cameraWidth))
      #expect((90...700).contains(host.fittingSize.height), "\(widget.title): \(host.fittingSize)")
      for block in widget.blocks {
        let one = NSHostingView(rootView: WidgetPicture(WidgetCard("", blocks: [block])))
        #expect(one.fittingSize.height > 40, "\(block)")
      }
    }
  }

  /// Writes them to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder>.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"]))
    let plain = (Self.examples + Self.skies).map { AnyView(WidgetPicture($0)) }
    // As on the screen, with their ×, and then with more contrast.
    let real = [false, true].flatMap { isContrasty in
      [Self.trip(), Self.emptyDay, Self.rung, .example(.list), .example(.timer), .example(.weather)].map { card in
        let model = WidgetModel(card)
        model.increaseContrast = isContrasty
        return AnyView(WidgetView(model: model, close: {}).frame(width: Tokens.Widget.width))
      }
    }
    for (index, view) in (plain + real).enumerated() {
      let host = NSHostingView(rootView: view.padding(16).background(Color(white: 0.45)))
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: picture)
      try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "w\(index).png"))
    }
  }
}
