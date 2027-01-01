import SwiftUI
import Testing

@testable import Overlay
@testable import WidgetFacts

/// What each card is drawn on, and whether it can be read there (plan 64).
@Suite struct WidgetSceneTests {
  nonisolated static let skies = WidgetSky.Weather.allCases.flatMap {
    [WidgetSky($0, isDay: true), WidgetSky($0, isDay: false)]
  }
  nonisolated static let all: [WidgetScene] =
    [
      .plain, .graph, .notepad, .map, .board, .clouds, .clock, .banknote, .globe, .metal, .leaf(24),
      .newsprint(isNight: false),
      .newsprint(isNight: true), .watching(isNight: false), .watching(isNight: true),
    ]
    + skies.map { .sky($0) }

  @Test(arguments: [
    (WidgetKind.weather, WidgetScene.sky(.init(.overcast, isDay: true))),
    (.location, .sky(.init(WidgetSky.Weather.rain, isDay: true))),
    (.money, .banknote), (.trip, .map), (.flight, .clouds), (.fares, .clouds), (.written, .graph), (.timer, .clock),
    (.list, .notepad), (.time, .globe), (.mac, .metal), (.day, .leaf(24)),
    (.news, .newsprint(isNight: false)),
  ])
  func eachKindHasItsOwn(_ kind: WidgetKind, _ scene: WidgetScene) {
    #expect(WidgetScene(.example(kind)) == scene)
  }

  @Test func wordsAloneArePlain() {
    #expect(WidgetScene(WidgetCard("Weather", blocks: [.words("Looking…")])) == .plain)
    for offer in WidgetKind.allCases.compactMap({ WidgetCard.offer($0) }) { #expect(WidgetScene(offer) == .plain) }
    // A note first doesn't hide what follows.
    #expect(WidgetScene(WidgetCard("", blocks: [.words("Bring"), .ticks([])])) == .notepad)
  }

  /// The model can put a sun on a card of its own: that is still graph paper, not a sky.
  @Test func theModelsOwnCardsHaveNoSky() {
    #expect(WidgetLines.read("# Holiday\n! 5 days | in Rome | sun", isWhole: true).map { WidgetScene($0) } == .graph)
  }

  @Test func aStormIsDarkAtNoonAndAClearNightIsNotASunnyDay() {
    #expect(
      WidgetSky(WidgetSky.Weather.storm, isDay: true).isDark && !WidgetSky(WidgetSky.Weather.rain, isDay: true).isDark)
    #expect(WidgetSky(.sun, isDay: false) == WidgetSky(.moon, isDay: false) && WidgetSky(.moon, isDay: false).isDark)
  }

  /// Small words need 4.5 to 1 against any colour they can lie on, the palest and darkest of its drawing too.
  @Test(arguments: all) func everyWordCanBeRead(_ scene: WidgetScene) {
    let inks = scene.inks
    for back in scene.fill + Self.drawn(scene) {
      for (name, ink) in [("ink", inks.ink), ("soft", inks.soft), ("faint", inks.faint), ("amber", inks.amber)] {
        #expect(ink.contrast(with: back) >= 4.5, "\(name) on \(back)")
      }
      // Words on a button that isn't the main one.
      #expect(inks.ink.contrast(with: inks.button.over(back)) >= 4.5)
      if scene == .map { #expect(inks.soft.contrast(with: inks.chosen.over(back)) >= 4.5) }
      // A curve or a bar is a drawing: 3 is enough.
      #expect(inks.accent.contrast(with: back) >= 3)
    }
    #expect(inks.onAccent.contrast(with: inks.accent) >= 4.5)
    if let band = scene.band { #expect(band.ink.contrast(with: band.fill) >= 4.5) }
  }

  /// The colours its larger shapes make under words. Not counted: thin lines, stars and rain, and the storm's bolt, which
  /// is above the small words.
  private static func drawn(_ scene: WidgetScene) -> [RGBA] {
    switch scene {
    case .sky(let sky):
      let cloud = sky.isDark ? WidgetArt.nightCloud : WidgetArt.dayCloud
      let clouded = sky.fill.map { cloud.over($0) }
      return sky.isDark ? clouded + sky.fill.map { WidgetArt.nightFlake.over($0) } : clouded
    case .globe: return scene.fill.map { WidgetArt.ball.over($0) }
    case .leaf: return scene.fill.map { WidgetArt.leafNumber.over($0) }
    default: return []
    }
  }

  /// The map is part of the card once a way has a line, with the title on it.
  @Test @MainActor func aWayWithALineGetsItsMapAtTheTop() {
    var card = WidgetCard.example(.trip)
    let height = { NSHostingView(rootView: WidgetPicture($0)).fittingSize.height }
    let mapped = height(card)
    guard case .trip(var trip) = card.blocks[0] else { return }
    for index in trip.ways[0].legs.indices { trip.ways[0].legs[index].line = [] }
    card.blocks = [.trip(trip)]
    // The title goes on the map, so the card grows by less than the map's height.
    #expect((150..<MapPicture.size.height).contains(mapped - height(card)))
  }

  /// It is always on the half of the clock that shows.
  @Test func theHandGoesUpOnceAMinute() {
    #expect(WidgetArt.hand(60) == 360 && WidgetArt.hand(30) == 270 && WidgetArt.hand(0) == 360)
    for left in 0...120 { #expect((180...360).contains(WidgetArt.hand(Double(left)))) }
    #expect(WidgetArt.hand(59) < WidgetArt.hand(1))
  }

  /// A way with no map keeps the map's room, so the ways to choose from stay under the pointer.
  @Test @MainActor func theWaysStayPutWhenOneHasNoMap() {
    let card = WidgetCard.example(.trip)
    let model = WidgetModel(card)
    let host = NSHostingView(rootView: WidgetView(model: model).frame(width: Tokens.Widget.width))
    let height = host.fittingSize.height
    model.way = .bus
    host.layoutSubtreeIfNeeded()
    // The bus has no line and no steps: only the steps go.
    #expect(height - host.fittingSize.height < MapPicture.size.height - 20)
  }
}
