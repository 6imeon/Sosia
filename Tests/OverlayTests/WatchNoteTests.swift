import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import WidgetFacts

/// Where the note on a video goes, and how it looks (plan 119).
@Suite struct WatchNoteTests {
  nonisolated static let own = CGRect(x: 0, y: 0, width: 1600, height: 1000)
  nonisolated static let other = CGRect(x: 1600, y: 0, width: 1200, height: 900)
  private let size = CGSize(width: 316, height: 300)

  private func spot(_ window: CGRect, now: CGRect? = nil, screens: [CGRect] = [own]) -> CGRect {
    Overlay.spot(beside: window, size: size, now: now, screens: screens)
  }

  /// Right, left, below, above, in that order; and each clear of the window and inside the screen.
  @Test func itGoesWhereThereIsRoom() {
    let free = [
      CGRect(x: 100, y: 200, width: 1000, height: 700), CGRect(x: 500, y: 100, width: 1000, height: 800),
      CGRect(x: 0, y: 400, width: 1600, height: 600), CGRect(x: 0, y: 0, width: 1600, height: 600),
    ]
    let places = free.map { spot($0) }
    for (window, place) in zip(free, places) {
      #expect(!place.intersects(window) && Self.own.contains(place), "\(window)")
    }
    #expect(places[0].minX > free[0].maxX && places[0].maxY == free[0].maxY)
    #expect(places[1].maxX < free[1].minX && places[2].maxY < free[2].minY && places[3].minY > free[3].maxY)
  }

  @Test func aVideoThatFillsTheScreenSendsItToTheOtherOne() {
    let place = spot(Self.own, screens: [Self.own, Self.other])
    #expect(Self.other.contains(place))
    // With one screen it takes the corner.
    let corner = spot(Self.own)
    #expect(Self.own.contains(corner) && corner.maxX > 1500 && corner.maxY > 950)
  }

  @Test func itStaysWhereItIsUntilTheVideoComesUnderIt() {
    let window = CGRect(x: 100, y: 200, width: 1000, height: 700)
    let first = spot(window)
    let taller = CGSize(width: 316, height: 420)
    let grown = Overlay.spot(beside: window, size: taller, now: first, screens: [Self.own])
    #expect(grown.origin.x == first.minX && grown.maxY == first.maxY)
    #expect(spot(window.offsetBy(dx: -50, dy: 0), now: first) == first)
    let moved = window.offsetBy(dx: 300, dy: 0)
    #expect(!spot(moved, now: first).intersects(moved))
  }

  @Test(arguments: [false, true]) func everyVerdictCanBeRead(isNight: Bool) {
    for back in WidgetScene.watching(isNight: isNight).fill {
      for verdict in WidgetCard.Verdict.allCases + [nil] {
        #expect(Tokens.Watch.colour(verdict, isNight).contrast(with: back) >= 4.5, "\(String(describing: verdict))")
      }
    }
  }

  @Test func theVerdictsAreTheFourAskedFor() {
    #expect(WidgetCard.Verdict.allCases.map(\.words) == ["Right", "Nearly", "Not right", "Can’t tell"])
  }
}

@MainActor
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct WatchPanelTests {
  static func card(_ count: Int, isOver: Bool = false) -> WidgetCard {
    let claims = (0..<count).map { index in
      WidgetCard.Claim(
        id: index, words: "Claim \(index) is about as long as one of these is", verdict: isOver ? .right : nil,
        reason: isOver ? "It is so, as the page says." : "", source: .init(name: "Data", page: "https://data.org/a"))
    }
    var card = WidgetCard(
      "Watching together",
      blocks: [.watch(.init(topic: "Batteries", claims: claims, status: "Listening to Player", isOver: isOver))])
    card.stay = isOver ? .untilClosed : .own
    return card
  }

  private func shown(_ overlay: Overlay, _ card: WidgetCard) throws -> WidgetPanel {
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    #expect(overlay.showWidget(id, card))
    return widget
  }

  @Test func theNoteTakesNoKeysAndStopLeavesItUntilTheVideoIsOver() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.widgets.map(\.id).forEach(overlay.closeWidget)
      overlay.sleep()
    }
    let screen = try #require(NSScreen.screens.first?.visibleFrame)
    let widget = try shown(overlay, Self.card(0))
    #expect(!widget.panel.canBecomeKey && !widget.panel.canBecomeMain && widget.panel.ignoresMouseEvents)
    #expect(widget.box?.width == Tokens.Watch.width)
    let half = CGRect(x: screen.minX, y: screen.minY, width: screen.width / 2, height: screen.height)
    overlay.setWidgetBeside(widget.id, ScreenSpace.ax(fromAppKit: half, primaryHeight: overlay.primaryHeight))
    #expect(widget.box?.intersects(half) == false)
    // It grows with what is said, and stays clear.
    #expect(overlay.showWidget(widget.id, Self.card(6)))
    #expect(widget.box?.intersects(half) == false)
    // Every size a card can have.
    #expect(overlay.resizeWidget(widget.id, .by(1.5)) == 1.5)
    #expect(widget.box?.intersects(half) == false)
    overlay.clearWidgets()
    #expect(overlay.widgets.count == 1)
    // Over, it is a card like others, however many claims there were.
    #expect(overlay.resizeWidget(widget.id, .by(1 / 1.5)) != nil)
    #expect(overlay.showWidget(widget.id, Self.card(60, isOver: true)))
    #expect((widget.box?.height ?? .infinity) < 640)
    overlay.clearWidgets()
    #expect(overlay.widgets.isEmpty)
  }
}
