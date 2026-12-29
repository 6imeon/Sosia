import AppKit
import Safety
import Testing

@testable import Overlay
@testable import WidgetFacts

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
    // Not for one that Sosia was asked to tell.
    var own = card
    own.stay = .own
    let told = overlay.startWidget()
    #expect(overlay.showWidget(told, own))
    overlay.closeWidget(told)
    overlay.clearWidgets()
    #expect(overlay.widgets.isEmpty)
  }

  /// Things to say (plan 96) go under the island, unless another card is there.
  @Test func thingsToSayAreUnderTheIslandAndOverNoCard() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let ideas = WidgetCard("", blocks: [.ideas(WidgetDrawingTests.ideas)])
    func show() throws -> CGRect {
      let id = overlay.startWidget()
      overlay.widgets.last?.isLooked = true
      #expect(overlay.showWidget(id, ideas))
      return try #require(overlay.widgets.last?.box)
    }
    let first = try show()
    let screen = try #require(NSScreen.screens.first { $0.frame == overlay.activeScreenFrame })
    #expect(abs(first.maxY - overlay.underIsland(on: screen).y) < 1 && first.width == Tokens.Ideas.width)
    #expect(try !show().intersects(first))
  }

  /// "Make me an app that…" (plan 96): its beginning is there to finish, and is nobody's draft afterwards.
  @Test func aBeginningIsntKeptUnlessTheyAddToIt() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer { overlay.sleep() }
    #expect(overlay.startTyping("Make me "))
    #expect(overlay.isTyping)
    overlay.toggleTyping()
    #expect(!overlay.isTyping && overlay.typeDraft.text.isEmpty)
    overlay.typeDraft = TypePanel.Draft(text: "Mine")
    #expect(overlay.startTyping("Make me "))
    overlay.toggleTyping()
    #expect(overlay.typeDraft.text == "Mine")
    overlay.typeDraft = TypePanel.Draft()
    overlay.showConfirm(ConfirmCard(summary: "Send it?", button: "Send", frame: nil)) { _ in }
    #expect(!overlay.startTyping("Make me ") && overlay.typeDraft.text.isEmpty)
  }

  /// The question after Stop shows while Sosia dozes, and goes unanswered at a wake or when another takes its place.
  @Test func theQuestionAfterStopShowsAsleep() async {
    let overlay = Overlay()
    guard overlay.wake() else { return }
    defer { overlay.sleep() }
    let card = ConfirmCard(summary: "Stop it too?", button: "Stop it", cancel: "Keep working", frame: nil)
    var answers: [Bool] = []
    overlay.doze()
    overlay.askToStop(card) { answers.append($0) }
    #expect(overlay.asksToStop && overlay.confirmPanel != nil)
    _ = overlay.wake()
    #expect(!overlay.asksToStop && overlay.confirmPanel == nil)
    overlay.askToStop(card) { answers.append($0) }
    overlay.showConfirm(ConfirmCard(summary: "Send it?", button: "Send", frame: nil)) { _ in }
    #expect(!overlay.asksToStop && overlay.confirmPanel != nil && answers.isEmpty)
    // It has the keyboard, so it doesn't wait for ever; Esc by the hot key is a no too.
    overlay.askToStop(card, wait: .milliseconds(20)) { answers.append($0) }
    for _ in 0..<200 where answers.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(answers == [false] && !overlay.asksToStop && overlay.confirmPanel == nil)
    overlay.askToStop(card) { answers.append($0) }
    overlay.leaveJobsAtWork()
    #expect(answers == [false, false] && !overlay.asksToStop)
    // With nowhere to show it, the answer is no, and it isn't up.
    overlay.sleep()
    overlay.askToStop(card) { answers.append($0) }
    #expect(answers == [false, false, false] && !overlay.asksToStop)
  }

  /// The Mac has just started: Sosia hasn't been woken yet.
  @Test func oneOfItsOwnShowsBeforeTheFirstWake() {
    let overlay = Overlay()
    let id = overlay.startWidget()
    defer { overlay.closeWidget(id) }
    var own = card
    own.stay = .own
    #expect(overlay.showWidget(id, own))
    #expect(overlay.widgets.last?.box != nil)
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
    #expect(widget.panel.sharingType == .none)
    // It takes clicks only under the pointer, which may be resting there as this runs. Its panel is larger than the card:
    // the clear edge round it lets them through.
    #expect(widget.panel.ignoresMouseEvents != then.contains(NSEvent.mouseLocation))
  }

  /// Where the owner puts one is where it is, whatever comes on it after.
  @Test func oneTheOwnerMovesStaysThere() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    var gone = 0
    overlay.onWidgetsGone = { gone += 1 }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    overlay.showWidget(id, card)
    let first = try #require(widget.box)
    let room = try #require(NSScreen.screens.first { $0.frame.intersects(first) }).visibleFrame
    let title = CGPoint(x: Tokens.Widget.margin + 40, y: Tokens.Widget.margin + 20)
    // Held by its middle, and taken to the middle of the screen.
    overlay.dragWidget(id, from: title, to: CGPoint(x: first.midX, y: first.midY))
    #expect(widget.box == first && widget.isHeld && widget.ending?.isCancelled == true)
    overlay.dragWidget(id, from: title, to: CGPoint(x: room.midX, y: room.midY))
    let moved = try #require(widget.box)
    #expect(moved.midX == room.midX && moved.midY == room.midY)
    #expect(widget.panel.frame == moved.insetBy(dx: -Tokens.Widget.margin, dy: -Tokens.Widget.margin))
    overlay.dragWidget(id, from: title, to: .zero, isOver: true)
    #expect(widget.box == moved && !widget.isHeld)
    #expect(!overlay.hasWidgets && gone == 1)
    // More of it comes, and it keeps its top-left corner.
    overlay.showWidget(id, WidgetCard("One", blocks: [.items(["a", "b", "c", "d"])]))
    let grown = try #require(widget.box)
    #expect(grown.minX == moved.minX && grown.maxY == moved.maxY && grown.height > moved.height)
    // Newer cards don't push it out, nor sit on it.
    for _ in 0...Tokens.Widget.cap {
      let other = overlay.startWidget()
      overlay.widgets.last?.isLooked = true
      overlay.showWidget(other, card)
    }
    #expect(overlay.widgets.first?.id == id && overlay.widgets.last?.box?.intersects(grown) == false)
    // SwiftUI said nothing of a press it cancelled: the next one starts afresh.
    overlay.dragWidget(id, from: title, to: CGPoint(x: grown.midX, y: grown.midY))
    overlay.dragWidget(id, from: CGPoint(x: title.x + 9, y: title.y), to: CGPoint(x: grown.minX + 5, y: grown.maxY - 5))
    #expect(widget.box == grown)
    overlay.dragWidget(id, from: title, to: .zero, isOver: true)
    // Let go half off the screen, it comes back in.
    overlay.dragWidget(id, from: title, to: CGPoint(x: grown.midX, y: grown.midY))
    overlay.dragWidget(id, from: title, to: CGPoint(x: room.minX + 20, y: room.minY + 5))
    #expect(try !room.contains(#require(widget.box)))
    overlay.dragWidget(id, from: title, to: .zero, isOver: true)
    #expect(try room.contains(#require(widget.box)))
    overlay.clearWidgets()
    #expect(overlay.widgets.isEmpty)
  }

  /// The owner can take hold of a card whoever is talking, but none of Sosia's own clicks can land on it (plan 63).
  @Test func itIsTheOwnersWhoeverIsTalking() async throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    overlay.showWidget(id, card)
    let first = try #require(widget.box)
    let centre = CGPoint(x: first.midX, y: first.midY)
    for phase in OverlayPhase.allCases {
      overlay.setPhase(phase)
      overlay.pointerMoved(at: centre)
      #expect(!widget.panel.ignoresMouseEvents && overlay.cardTouch.isOn, "\(phase)")
      overlay.pointerMoved(at: CGPoint(x: first.maxX + 5, y: first.midY))
      #expect(widget.panel.ignoresMouseEvents && !overlay.cardTouch.isOn, "\(phase)")
    }
    // Two steps at once, such as a task's: shut until both are over, whatever else happens, with the pointer on it.
    let isShut = {
      overlay.setPhase(.speaking)
      overlay.pointerMoved(at: centre)
      return widget.panel.ignoresMouseEvents && !overlay.cardTouch.isOn
    }
    #expect(!isShut())
    await overlay.usePointer(true)
    #expect(isShut())
    await overlay.usePointer(true)
    await overlay.usePointer(false)
    let move = try #require(
      CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left))
    // From the hardware, not from this process, whose events count as Sosia's.
    move.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
    // The owner's own move doesn't open it while a step is still at it.
    overlay.pointerMoved(NSEvent(cgEvent: move), at: centre)
    #expect(widget.panel.ignoresMouseEvents)
    await overlay.usePointer(false)
    overlay.pointerMoved(NSEvent(cgEvent: move), at: centre)
    #expect(!widget.panel.ignoresMouseEvents)
    // After a step, it takes the owner's move to open it.
    await overlay.usePointer(true)
    await overlay.usePointer(false)
    #expect(isShut())
  }

  private static func slider(in view: NSView) -> NSSlider? {
    view as? NSSlider ?? view.subviews.lazy.compactMap { slider(in: $0) }.first
  }

  /// Presses sent to a card's own window: any part of it moves it but its controls.
  @Test(arguments: [WidgetKind.fares, .money]) func theCardDragsAndItsControlsDoNot(kind: WidgetKind) async throws {
    let model = WidgetModel(.example(kind))
    var (drags, ends, acts) = (0, 0, 0)
    let card = WidgetView(
      model: model, act: { _ in acts += 1 }, close: {},
      drag: { _, isOver in if isOver { ends += 1 } else { drags += 1 } })
    let view = FirstMouseHostingView(rootView: card.frame(width: Tokens.Widget.width))
    let size = view.fittingSize
    let screen = try #require(NSScreen.screens.first).visibleFrame
    let panel = OverlayPanel(frame: CGRect(origin: screen.origin, size: size), interactive: true)
    panel.contentView = view
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    defer { panel.orderOut(nil) }
    func press(at start: CGPoint, by step: CGFloat) async throws {
      let types: [NSEvent.EventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp]
      let events = try types.enumerated().map { index, type in
        try #require(
          NSEvent.mouseEvent(
            with: type, location: CGPoint(x: start.x + step * CGFloat(min(index, 2)), y: start.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: index, clickCount: 1, pressure: 1))
      }
      for event in events {
        panel.sendEvent(event)
        try await Task.sleep(for: .milliseconds(20))
      }
    }
    try await press(at: CGPoint(x: 60, y: size.height - 25), by: 20)
    #expect(drags > 0 && ends == 1 && acts == 0)
    guard kind == .fares else { return }
    // Up from the bottom, past the source line, to "Google Flights". A hand that slips still presses it.
    var before = 0
    for y in stride(from: 40.0, through: 90, by: 10) where acts == 0 {
      before = drags
      try await press(at: CGPoint(x: 60, y: y), by: 12)
    }
    #expect(acts == 1 && drags == before)
  }

  /// A slider is for its amount, however far the pointer strays from it.
  @Test func aPressOnTheSliderNeverMovesTheCard() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    overlay.showWidget(id, .example(.money))
    let box = try #require(widget.box)
    let slider = try #require(widget.panel.contentView.flatMap { Self.slider(in: $0) })
    let middle = slider.convert(CGPoint(x: slider.bounds.midX, y: slider.bounds.midY), to: nil)
    let mouse = widget.panel.convertPoint(toScreen: middle)
    // From the top-left, as SwiftUI counts.
    let start = CGPoint(x: middle.x, y: widget.panel.frame.height - middle.y)
    // A quick flick: the pointer is off the slider before the first word of it.
    overlay.dragWidget(id, from: start, to: CGPoint(x: mouse.x + 50, y: mouse.y + 60))
    overlay.dragWidget(id, from: start, to: CGPoint(x: mouse.x + 70, y: mouse.y + 60))
    #expect(widget.box == box && !widget.isMoved)
    overlay.dragWidget(id, from: start, to: mouse, isOver: true)
    let title = CGPoint(x: Tokens.Widget.margin + 40, y: Tokens.Widget.margin + 20)
    // The next press, on the title, does.
    overlay.dragWidget(id, from: title, to: CGPoint(x: box.minX + 40, y: box.maxY - 20))
    overlay.dragWidget(id, from: title, to: CGPoint(x: box.minX + 90, y: box.maxY - 20))
    #expect(widget.box == box.offsetBy(dx: 50, dy: 0))
    overlay.dragWidget(id, from: start, to: mouse, isOver: true)
  }

  /// What a small screen had no room for isn't gone.
  @Test func aCardCutToFitGetsAllOfItBack() throws {
    let overlay = Overlay()
    try #require(overlay.wake())
    defer {
      overlay.clearWidgets()
      overlay.sleep()
    }
    let id = overlay.startWidget()
    let widget = try #require(overlay.widgets.last)
    widget.isLooked = true
    let long = WidgetCard("Long", blocks: (0..<60).map { _ in .items(["a", "b", "c"]) })
    overlay.showWidget(id, long)
    let shown = widget.model.widget.blocks.count
    #expect(shown < 60)
    // As on a taller screen.
    widget.model.widget.blocks.removeLast(5)
    overlay.refitWidget(id)
    #expect(widget.model.widget.blocks.count == shown)
  }

  @Test func aCardIsBroughtInsideByAsLittleAsItTakes() {
    let room = CGRect(x: 100, y: 50, width: 1000, height: 700)
    let box = { (x: Double, y: Double) in CGRect(x: x, y: y, width: 360, height: 200) }
    #expect(Overlay.inside(box(300, 300), room) == box(300, 300))
    #expect(Overlay.inside(box(0, 0), room) == box(100, 50) && Overlay.inside(box(2000, 2000), room) == box(740, 550))
    // Too tall: its top shows.
    let tall = CGRect(x: 300, y: 0, width: 360, height: 900)
    #expect(Overlay.inside(tall, room).maxY == 750)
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
