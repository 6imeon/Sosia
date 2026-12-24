import AppKit
import Safety
import Testing

@testable import Overlay
@testable import Widgets

/// A widget on the real screen (plan 57): its place, its life, and what takes it away. Panels show for a moment.
@MainActor
@Suite(.serialized, .enabled(if: !NSScreen.screens.isEmpty)) struct WidgetPanelTests {
  private let card = WidgetCard("One", blocks: [.items(["a", "b"])])

  @Test func theyStandApartAndTheOldestGoes() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.clearWidgets() }
    var gone: [Int] = []
    overlay.onWidgetClosed = { gone.append($0) }
    var ids: [Int] = []
    for _ in 0...Tokens.Widget.cap {
      let id = overlay.startWidget()
      overlay.widgets.last?.isLooked = true
      #expect(overlay.showWidget(id, card))
      ids.append(id)
    }
    #expect(gone == [ids[0]] && overlay.widgets.count == Tokens.Widget.cap)
    let boxes = overlay.widgets.compactMap(\.box)
    #expect(boxes.count == Tokens.Widget.cap)
    for (index, box) in boxes.enumerated() {
      #expect(box.width == Tokens.Widget.width && box.height > 40)
      for other in boxes.dropFirst(index + 1) { #expect(!box.intersects(other)) }
    }
    overlay.sleep()
    #expect(overlay.widgets.count == Tokens.Widget.cap)
    // A first showing asleep is too late.
    let late = overlay.startWidget()
    #expect(!overlay.showWidget(late, card))
    overlay.clearWidgets()
    #expect(overlay.widgets.isEmpty)
  }

  @Test func oneThatGrowsKeepsItsTopWhileThereIsRoom() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    overlay.showWidget(id, WidgetCard("One"), isOpen: true)
    let first = try #require(widget.box)
    overlay.showWidget(id, card)
    let then = try #require(widget.box)
    #expect(then.maxY == first.maxY && then.minX == first.minX && then.height > first.height)
    #expect(widget.panel.sharingType == .none && widget.panel.ignoresMouseEvents)
  }

  /// Another way to travel has other steps, so the card fits itself to it and keeps its top.
  @Test func pickingAnotherWayFitsTheCard() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    overlay.showWidget(id, .example(.trip))
    let tube = try #require(widget.box)
    widget.model.way = .walk
    overlay.refitWidget(id)
    let walk = try #require(widget.box)
    #expect(walk.height < tube.height - 40 && walk.minX == tube.minX)
    // The rest of the trip arriving keeps the owner's choice.
    overlay.showWidget(id, .example(.trip))
    #expect(widget.box == walk)
  }

  /// "Google Maps" can come a second after the card: a click already on its way must not open it.
  @Test func newButtonsNeedTheirOwnTimeToBeSeen() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    var card = WidgetCard.example(.trip)
    guard case .trip(var trip) = card.blocks[0] else { return }
    overlay.showWidget(id, card)
    let first = widget.shownAt
    overlay.showWidget(id, card)
    #expect(widget.shownAt == first)
    trip.ways[0].buttons = [.init("Google Maps", .open(URL(filePath: "/")))]
    card.blocks = [.trip(trip)]
    overlay.showWidget(id, card)
    #expect(widget.shownAt > first)
  }

  /// A timer is the owner's: only their × ends it, and it can ring while Sosia sleeps.
  @Test func aTimerStaysThroughStopAndSleep() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    let timer = overlay.startWidget()
    overlay.widgets.last?.isLooked = true
    #expect(overlay.showWidget(timer, .example(.timer)))
    let list = overlay.startWidget()
    overlay.widgets.last?.isLooked = true
    let packing = try #require(WidgetLines.read("# Packing\n- [ ] Passport", isWhole: true))
    #expect(overlay.showWidget(list, packing))
    for _ in 0...Tokens.Widget.cap {
      let id = overlay.startWidget()
      overlay.widgets.last?.isLooked = true
      overlay.showWidget(id, card)
    }
    // Nor does a half-ticked list give way to newer cards. Stop takes it.
    #expect(overlay.widgets.contains { $0.id == timer } && overlay.widgets.contains { $0.id == list })
    overlay.clearWidgets()
    #expect(overlay.widgets.map(\.id) == [timer] && !overlay.hasWidgets)
    overlay.sleep()
    #expect(overlay.widgets.count == 1)
    let late = overlay.startWidget()
    #expect(overlay.showWidget(late, .example(.timer)) && overlay.widgets.last?.corner != nil)
    overlay.closeWidget(timer)
    overlay.closeWidget(late)
    #expect(overlay.widgets.isEmpty)
  }

  @Test func oneWaitsForTheScreenNoLongerThanItMust() async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    overlay.quietSpace = { _ in
      try? await Task.sleep(for: .seconds(20))
      return nil
    }
    let id = overlay.startWidget()
    #expect(overlay.showWidget(id, card) && overlay.widgets[0].corner == nil)
    try await Task.sleep(for: Tokens.Reply.mapWait + .milliseconds(200))
    #expect(overlay.widgets.first?.corner != nil)
  }
}

/// Sosia's own part of showing a widget: from having its facts to the screen having it. Debug figures:
///   SOSIA_BENCH=1 swift test --filter WidgetSpeed
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_BENCH"] == "1"), .serialized)
@MainActor
struct WidgetSpeedTests {
  @Test func toTheScreen() async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    let screen = try #require(overlay.activeScreenFrame)
    let map = try NoteSpeedTests.busyMap(of: ScreenSpace.ax(fromAppKit: screen, primaryHeight: overlay.primaryHeight))
    overlay.quietSpace = { _ in map }
    var spent: [String: [Double]] = [:]
    for card in WidgetDrawingTests.examples {
      for _ in 0..<12 {
        let id = overlay.startWidget()
        // The facts take a moment, and the screen is looked at meanwhile.
        try await Task.sleep(for: .milliseconds(40))
        let start = ContinuousClock.now
        #expect(overlay.showWidget(id, card))
        spent["\(card.title): shown", default: []].append((ContinuousClock.now - start) / .milliseconds(1))
        let again = ContinuousClock.now
        overlay.showWidget(id, card)
        spent["\(card.title): changed", default: []].append((ContinuousClock.now - again) / .milliseconds(1))
        overlay.closeWidget(id)
      }
    }
    for (name, times) in spent.sorted(by: { $0.key < $1.key }) {
      let times = times.sorted()
      print(
        String(
          format: "BENCH widget %@ median %.1f ms, p90 %.1f ms", name, times[times.count / 2],
          times[times.count * 9 / 10]))
    }
  }
}
