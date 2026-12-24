import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import Widgets

@MainActor
@Suite struct WidgetDrawingTests {
  /// One of each block, with example facts.
  static let examples: [WidgetCard] = [
    WidgetCard(
      "London",
      blocks: [
        .figure("12°", words: "Overcast\nFeels like 9°", symbol: .cloud),
        .facts([.init("Wind", "12 mph"), .init("Rain", "40%"), .init("Low tonight", "6°")]),
        .line([.init("9am", 7), .init("12pm", 10), .init("3pm", 12), .init("6pm", 11), .init("9pm", 9)], unit: "°"),
        .days([
          .init("Thu", .rain, high: 13, low: 10), .init("Fri", .cloud, high: 14, low: 12),
          .init("Sat", .partly, high: 12, low: 6), .init("Sun", .sun, high: 8, low: 5),
        ]),
      ], buttons: [.init("Open Weather", .open(URL(filePath: "/")))], source: "Weather by Open-Meteo"),
    WidgetCard(
      "Yes, from about 3pm",
      blocks: [
        .chances([
          .init("12pm", 10), .init("2pm", 15), .init("4pm", 60), .init("6pm", 80), .init("8pm", 70),
          .init("10pm", 35), .init("12am", 0),
        ])
      ], source: "Chance of rain in Manchester. Weather by Open-Meteo"),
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
          departure("63", "Honor Oak", 3, 0xED382E), departure("Circle", "Edgware Road (Circle Line)", 7, 0xFFD300),
          departure("Hammersmith & City", "Barking", 12, 0xF3A9BB), departure("RE1", "Magdeburg Hauptbahnhof", -2, nil),
        ])
      ], source: "Powered by TfL Open Data"),
  ].compactMap { $0 }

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
    trip.ways[0].legs[0].line = [.init(latitude: 0, longitude: 0), .init(latitude: 1, longitude: 1)]
    trip.ways[0].map = picture?.cgImage(forProposedRect: nil, context: nil, hints: nil).map(MapPicture.init)
    trip.ways[0].notice = "Circle line: minor delays while we fix a signal at Edgware Road."
    trip.ways[0].buttons = [
      .init("Google Maps", .open(URL(filePath: "/")), isMain: true), .init("Apple Maps", .open(URL(filePath: "/"))),
    ]
    return WidgetCard(card.title, blocks: [.trip(trip)])
  }

  /// Every block takes room, and none is wider than the card.
  @Test func everyBlockDraws() {
    for widget in Self.examples {
      let host = NSHostingView(rootView: WidgetPicture(widget))
      #expect(host.fittingSize.width == Tokens.Widget.width)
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
    for (index, widget) in Self.examples.enumerated() {
      let host = NSHostingView(rootView: WidgetPicture(widget).padding(16).background(Color(white: 0.45)))
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: picture)
      try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "w\(index).png"))
    }
  }
}
