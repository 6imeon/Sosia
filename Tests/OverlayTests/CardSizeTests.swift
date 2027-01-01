import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import WidgetFacts

/// How big a card is drawn (plan 115).
@Suite struct CardSizeTests {
  private let card = CGSize(width: 360, height: 300)
  private let screen = CGSize(width: 1800, height: 1200)

  @Test func aShareIsOfTheSideItFillsFirst() {
    // 60% of the height is 720, which is 2.4 times 300; of the width it would be 3 times.
    #expect(abs(CardSize.screen(0.6).zoom(of: card, on: screen) - 2.4) < 0.001)
    #expect(CardSize.times(1.5).zoom(of: card, on: screen) == 1.5)
    // Never past the edges, and never too small to read.
    #expect(CardSize.times(50).zoom(of: card, on: screen) < 4)
    #expect(CardSize.screen(0.01).zoom(of: card, on: screen) == CardSize.least)
    // One as tall as the screen already isn't made smaller for it.
    #expect(CardSize.usual.zoom(of: CGSize(width: 360, height: 1190), on: screen) == 1)
    #expect(CardSize.usual.zoom(of: .zero, on: screen) == 1)
  }

  @Test func theWordsAreRead() {
    #expect(CardSize(words: "60%") == .screen(0.6) && CardSize(words: " 1.5x ") == .times(1.5))
    for bad in ["", "%", "0", "-2", "140%", "big", "inf", "nan"] { #expect(CardSize(words: bad) == nil, "\(bad)") }
    #expect(CardSize.usual.words == "the usual size" && CardSize.screen(0.6).words == "60% of the screen")
    #expect(
      CardResize.by(2).size(from: .times(1.5)) == .times(3) && CardResize.by(2).size(from: .screen(0.7)) == .screen(1))
  }
}

@MainActor
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct CardResizeTests {
  private let card = WidgetCard("One", blocks: [.items(["a", "b"])])

  private func shown(_ overlay: Overlay, _ card: WidgetCard) throws -> WidgetPanel {
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    #expect(overlay.showWidget(id, card))
    return widget
  }

  @Test func oneGrowsWhereItIsAndIsDrawnThatMuchFiner() async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let widget = try shown(overlay, .example(.money))
    let before = try #require(widget.box)
    let scale = widget.panel.backingScaleFactor
    #expect(overlay.resizeWidget(widget.id, .by(1.5)) == 1.5)
    let after = try #require(widget.box)
    #expect(abs(after.width - before.width * 1.5) <= 1 && abs(after.height - before.height * 1.5) <= 2)
    #expect(widget.panel.backingScaleFactor == scale * 1.5)
    // The slider grows with it, so the pointer finds it where it looks.
    let slider = try #require(widget.panel.contentView.flatMap(Self.slider))
    #expect(abs(slider.convert(slider.bounds, to: nil).height - slider.bounds.height * 1.5) < 0.5)
    // New facts keep the size. Bigger is from what it is now.
    #expect(overlay.showWidget(widget.id, .example(.money)) && widget.zoom == 1.5)
    #expect(overlay.resizeWidget(widget.id, .by(1.2)).map { abs($0 - 1.8) < 0.001 } == true)
    #expect(overlay.resizeWidget(widget.id, .to(.usual)) == 1)
    for _ in 0..<100 where widget.box?.size != before.size { try await Task.sleep(for: .milliseconds(10)) }
    #expect(widget.box?.size == before.size)
    #expect(widget.panel.backingScaleFactor == scale)
  }

  @Test func theSettingChangesAllButTheOnesAskedFor() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let (first, second) = (try shown(overlay, card), try shown(overlay, card))
    overlay.resizeWidget(first.id, .to(.times(2)))
    overlay.setCardSize(.times(1.35))
    #expect(first.zoom == 2 && second.zoom == 1.35)
    #expect(try shown(overlay, card).zoom == 1.35)
    // Asked for "always", it is every card, and what the screen's edge held back is told.
    #expect(overlay.setCardSize(.times(1.5), everyCard: true) == 1.5 && first.zoom == 1.5)
    #expect(try #require(overlay.setCardSize(.times(10), everyCard: true)) < 10)
    overlay.setCardSize(.times(1.35), everyCard: true)
    // The things to say belong to the island.
    let ideas = try shown(overlay, WidgetCard("", blocks: [.ideas(WidgetDrawingTests.ideas)]))
    #expect(ideas.zoom == 1 && overlay.resizeWidget(ideas.id, .by(2)) == nil)
  }

  @Test func asBigAsTheScreenStaysOnIt() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let widget = try shown(overlay, .example(.weather))
    overlay.resizeWidget(widget.id, .to(.screen(1)))
    let box = try #require(widget.box)
    let room = try #require(NSScreen.screens.first { $0.frame == overlay.activeScreenFrame }).visibleFrame
    #expect(widget.zoom > 1 && room.insetBy(dx: -1, dy: -1).contains(box))
    // Carried, it still comes back inside.
    let start = CGPoint(x: 60, y: 60)
    overlay.dragWidget(widget.id, from: start, to: CGPoint(x: box.midX, y: box.midY))
    overlay.dragWidget(widget.id, from: start, to: CGPoint(x: box.midX + 900, y: box.midY))
    overlay.dragWidget(widget.id, from: start, to: CGPoint(x: box.midX + 900, y: box.midY), isOver: true)
    #expect(widget.box.map { room.insetBy(dx: -1, dy: -1).contains($0) } == true)
  }

  @Test func twentyNotesShowAndTheNextTakesTheOldestsPlace() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    for number in 1...21 { #expect(overlay.note(NoteRequest("Note \(number)", tag: MarkTag(id: number))) != nil) }
    #expect(overlay.screenNotes.count == 20 && Overlay.noteCap == 20)
    #expect(!overlay.screenNotes.contains { $0.tag?.id == 1 } && overlay.screenNotes.contains { $0.tag?.id == 21 })
  }

  private static func slider(_ view: NSView) -> NSSlider? {
    view as? NSSlider ?? view.subviews.lazy.compactMap(slider).first
  }
}
