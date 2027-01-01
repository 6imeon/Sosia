import AppKit
import SwiftUI
import WidgetFacts

/// A widget's own small panel (plan 57), kept out of screen capture like every overlay panel. It takes clicks only while
/// the pointer is over it and Sosia lets it.
final class WidgetPanel {
  let id: Int
  let model = WidgetModel()
  let panel: OverlayPanel
  private let host: FirstMouseHostingView<AnyView>
  /// Enlarges the card with everything in it, a slider and a camera's picture too (plan 115).
  private let zoomer = NSView()
  private(set) var zoom: CGFloat = 1
  /// The owner asked for this one to be another size than the rest.
  var ownSize: CardSize?
  /// The card's top-left corner, AppKit points; nil until it is on screen.
  private(set) var corner: CGPoint?
  private(set) var size = CGSize.zero
  /// When it came, so a click already on its way to the app beneath isn't taken for an answer.
  fileprivate(set) var shownAt = ContinuousClock.now
  /// What VoiceOver was last told of it.
  fileprivate var announced = ""
  /// All it holds. What shows can be less, on a small screen.
  fileprivate var whole = WidgetCard("")
  /// Takes it away once its time is up.
  var ending: Task<Void, Never>?
  /// Where the screen is quiet, once looked at.
  var map: BusyMap?
  var isLooked = false
  /// It came while the screen was still being looked at: shown once that is done.
  var isWaiting = false
  /// The owner's press on the card, from its first move until they let go (plan 61).
  private struct Press {
    /// Where on the card it began.
    var start: CGPoint
    /// From the pointer to the card's corner. Nil for a press on a slider, which isn't for the card.
    var hold: CGSize?
  }
  private var press: Press?
  var isHeld: Bool { press?.hold != nil }
  /// The video's window the card is beside, AppKit points (plan 119).
  var beside: CGRect?
  /// The owner has put it somewhere: it stays there, and until it is closed.
  private(set) var isMoved = false

  init(id: Int) {
    self.id = id
    let frame = CGRect(origin: .zero, size: CGSize(width: Tokens.Widget.width + 2 * Tokens.Widget.margin, height: 400))
    panel = OverlayPanel(frame: frame, interactive: false)
    panel.level = Overlay.transcriptLevel
    host = FirstMouseHostingView(rootView: AnyView(EmptyView()))
    // The card says its size; the panel is given it here, so the view doesn't resize its window.
    host.sizingOptions = [.intrinsicContentSize]
    let frameView = NSView(frame: CGRect(origin: .zero, size: frame.size))
    zoomer.frame = frameView.bounds
    host.frame = zoomer.bounds
    zoomer.addSubview(host)
    frameView.addSubview(zoomer)
    panel.contentView = frameView
  }

  /// `act` and `close` come from the owner's clicks.
  func connect(
    act: @escaping (WidgetCard.Button.Action) -> Void, close: @escaping () -> Void, refit: @escaping () -> Void,
    drag: @escaping (_ start: CGPoint, _ isOver: Bool) -> Void
  ) {
    let margin = Tokens.Widget.margin
    host.rootView = AnyView(
      SizedWidget(model: model, content: WidgetView(model: model, act: act, close: close, refit: refit, drag: drag))
        .compositingGroup()  // one shadow for the card, none for its close button
        .shadow(color: .black.opacity(0.28), radius: 17, y: 12)
        .padding(margin))
  }

  /// The card, AppKit points.
  var box: CGRect? {
    corner.map { CGRect(x: $0.x, y: $0.y - size.height, width: size.width, height: size.height) }
  }

  /// The card's usual size with what it holds now.
  func measured() -> CGSize {
    host.layoutSubtreeIfNeeded()
    let whole = host.fittingSize
    return CGSize(
      width: whole.width - 2 * Tokens.Widget.margin, height: (whole.height - 2 * Tokens.Widget.margin).rounded(.up))
  }

  private var margin: CGFloat { Tokens.Widget.margin * zoom }

  /// Puts the card with its top-left at `corner`, on screen now. `size` is as it shows, `zoom` times the usual.
  func show(at corner: CGPoint, size: CGSize, zoom: CGFloat = 1) {
    let isNew = self.corner == nil
    self.zoom = zoom
    panel.zoom = zoom
    self.corner = corner
    self.size = size
    panel.setFrame(
      CGRect(
        x: corner.x - margin, y: corner.y - size.height - margin, width: size.width + 2 * margin,
        height: size.height + 2 * margin), display: false)
    zoomer.frame = CGRect(origin: .zero, size: panel.frame.size)
    zoomer.setBoundsSize(CGSize(width: panel.frame.width / zoom, height: panel.frame.height / zoom))
    host.frame = zoomer.bounds
    host.layoutSubtreeIfNeeded()
    panel.displayIfNeeded()
    guard isNew else { return }
    shownAt = .now
    panel.alphaValue = 1
    panel.orderFrontRegardless()
  }

  /// Carries the card along with the pointer. `start` is where on the card the press began, from its panel's top-left.
  func drag(from start: CGPoint, to mouse: CGPoint) {
    guard let corner else { return }
    // Another start is another press: SwiftUI doesn't say when one was cancelled.
    if press?.start != start {
      let isOnSlider = host.hitTest(host.convert(start, to: host.superview)) is NSControl
      press = Press(
        start: start, hold: isOnSlider ? nil : CGSize(width: corner.x - mouse.x, height: corner.y - mouse.y))
      if !isOnSlider {
        isMoved = true
        ending?.cancel()
        // Over any card it is dragged across.
        panel.orderFrontRegardless()
      }
    }
    guard let hold = press?.hold else { return }
    let new = CGPoint(x: mouse.x + hold.width, y: mouse.y + hold.height)
    self.corner = new
    panel.setFrameOrigin(CGPoint(x: new.x - margin, y: new.y - size.height - margin))
  }

  /// Returns whether it was being carried.
  func letGo() -> Bool {
    defer { press = nil }
    return isHeld
  }

  func setOpen(_ open: Bool) {
    if panel.ignoresMouseEvents == open { panel.ignoresMouseEvents = !open }
  }

  func close() {
    ending?.cancel()
    setOpen(false)
    let panel = panel
    NSAnimationContext.runAnimationGroup(
      { context in
        context.duration = Tokens.Time.markFade
        panel.animator().alphaValue = 0
      },
      completionHandler: {
        // Safe: AppKit runs an animation group's completion on the main thread.
        MainActor.assumeIsolated { panel.orderOut(nil) }
      })
  }
}

extension Overlay {
  /// A widget is on its way: finds where the screen is quiet meanwhile, so the widget waits for nothing (plan 57).
  /// Returns its number.
  public func startWidget() -> Int {
    widgetSerial += 1
    let widget = WidgetPanel(id: widgetSerial)
    let id = widget.id
    widget.connect(
      act: { [weak self] action in
        // Only the owner's own fresh click counts, on a card they have had time to see: it can change a setting or
        // open a page.
        guard Self.ownersClick() || Self.isByVoiceOver(action), self?.isSeen(id) == true else { return }
        self?.onWidgetAction?(id, action)
      },
      close: { [weak self] in
        guard let self, Self.ownersClick(), isSeen(id) else { return }
        // The × on a timer ends it. Nothing else that closes a card does.
        if widgets.first(where: { $0.id == id })?.model.widget.stay == .own { onWidgetAction?(id, .timer(.stop)) }
        closeWidget(id)
      },
      refit: { [weak self] in self?.refitWidget(id) },
      drag: { [weak self] start, isOver in
        // Only the owner's own hand moves one.
        guard let self, isOver || NSApp.currentEvent.map(RealInput.isReal) == true else { return }
        dragWidget(id, from: start, to: NSEvent.mouseLocation, isOver: isOver)
      })
    widgets.append(widget)
    Task { [weak self] in
      // Asleep, Sosia doesn't look at the screen.
      let map = self?.isAwake == true ? await self?.quietMap() : nil
      self?.looked(id, map)
    }
    return id
  }

  /// What plays a camera's live picture on a card (plan 84). It takes no clicks: the card is dragged by it.
  public func setWidgetPlayer(_ id: Int, _ player: NSView?) {
    widgets.first { $0.id == id }?.model.player = player
  }

  /// What it shows changed height by the owner's click.
  func refitWidget(_ id: Int) {
    guard let widget = widgets.first(where: { $0.id == id }), widget.corner != nil else { return }
    place(widget)
  }

  /// The owner drags a card, or lets it go: then it comes back inside the screen it is on.
  func dragWidget(_ id: Int, from start: CGPoint, to mouse: CGPoint, isOver: Bool = false) {
    guard let widget = widgets.first(where: { $0.id == id }) else { return }
    guard isOver else {
      let wasMoved = widget.isMoved
      widget.drag(from: start, to: mouse)
      if !wasMoved, widget.isMoved, !hasWidgets { onWidgetsGone?() }
      return
    }
    if widget.letGo() { place(widget) }
  }

  /// `box` moved as little as puts all of it inside `room`, or its top-left when it is larger.
  static func inside(_ box: CGRect, _ room: CGRect) -> CGRect {
    var box = box
    box.origin.x = max(room.minX, min(box.minX, room.maxX - box.width))
    box.origin.y = min(room.maxY - box.height, max(box.minY, room.minY))
    return box
  }

  /// The screen most of a card is on.
  private func screen(of box: CGRect) -> NSScreen? {
    let area = { (screen: NSScreen) in
      let part = screen.frame.intersection(box)
      return part.isNull ? 0 : part.width * part.height
    }
    return NSScreen.screens.filter { area($0) > 0 }.max { area($0) < area($1) }
  }

  private func isSeen(_ id: Int) -> Bool {
    guard let widget = widgets.first(where: { $0.id == id }) else { return false }
    return ConfirmPanel.takes(isRepeat: false, shownFor: .now - widget.shownAt)
  }

  private func quietMap() async -> BusyMap? {
    guard let quietSpace, let screen = widgetScreen else { return nil }
    return await quietSpace(screen)
  }

  private var widgetScreen: CGRect? {
    // Before the first wake there is no screen of Sosia's yet, and a card of its own may still have to show (plan 75).
    (activeScreenFrame ?? NSScreen.main?.frame).map { ScreenSpace.ax(fromAppKit: $0, primaryHeight: primaryHeight) }
  }

  private func looked(_ id: Int, _ map: BusyMap?) {
    guard let widget = widgets.first(where: { $0.id == id }), !widget.isLooked else { return }
    widget.map = map
    widget.isLooked = true
    if widget.isWaiting { place(widget) }
  }

  /// Shows what the widget holds now, or changes it. `isOpen`: more is coming. Returns false when it has been closed, or Sosia fell asleep before it was first shown.
  @discardableResult
  public func showWidget(_ id: Int, _ card: WidgetCard, isOpen: Bool = false) -> Bool {
    guard let widget = widgets.first(where: { $0.id == id }) else { return false }
    guard isAwake || widget.corner != nil || card.stay == .own else {
      closeWidget(id)
      return false
    }
    // New buttons are a new question: they need their own time to be seen.
    if widget.model.widget.shownButtons != card.shownButtons { widget.shownAt = .now }
    widget.whole = card
    widget.model.widget = card
    widget.model.isOpen = isOpen
    applyDisplay(to: widget)
    if card.agents?.rows.contains(where: { $0.mark == nil }) == true, widget.model.orb == nil {
      Task { [weak self] in widget.model.orb = await self?.menuBarOrb(points: Tokens.Agents.logo) }
    }
    if card.ideas != nil, widget.model.orb == nil {
      Task { [weak self] in widget.model.orb = await self?.menuBarOrb(points: Tokens.Ideas.orb / 2) }
    }
    // Asleep, there is no look at the screen to wait for.
    if widget.isLooked || widget.corner != nil || !isAwake {
      place(widget)
    } else if !widget.isWaiting {
      widget.isWaiting = true
      Task { [weak self] in
        try? await Task.sleep(for: Tokens.Reply.mapWait)
        self?.looked(id, nil)
      }
    }
    let words = [card.title, card.spoken].compactMap { $0 }.joined(separator: ". ")
    if !isOpen, words != widget.announced {
      widget.announced = words
      announce(words)
    }
    return true
  }

  private func applyDisplay(to widget: WidgetPanel) {
    widget.model.increaseContrast = model.display.increaseContrast
    widget.model.reduceMotion = model.display.reduceMotion
    widget.model.isNight = model.theme.isNight
    widget.model.theme = Theme.day.tinted(orbColour)
  }

  /// VoiceOver presses with no click to check. Only a thing to say may be pressed so: its words are Sosia's own, and what they
  /// lead to asks as ever.
  private static func isByVoiceOver(_ action: WidgetCard.Button.Action) -> Bool {
    if case .idea = action { NSWorkspace.shared.isVoiceOverEnabled } else { false }
  }

  private func place(_ widget: WidgetPanel) {
    widget.isWaiting = false
    if widget.isMoved, let corner = widget.corner {
      // Where the owner put it. It grows down from there, and moves up only for want of room.
      let (size, zoom) = fitted(widget)
      var box = CGRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
      if !widget.isHeld, let screen = screen(of: box) { box = Self.inside(box, screen.visibleFrame) }
      widget.show(at: CGPoint(x: box.minX, y: box.maxY), size: size, zoom: zoom)
      CATransaction.flush()
      return pointerMoved()
    }
    if widget.corner == nil {
      let shown = widgets.filter { $0.corner != nil && $0.model.widget.stay == .glance && !$0.isMoved }
      for old in shown.prefix(max(0, shown.count - Tokens.Widget.cap + 1)) { closeWidget(old.id) }
    }
    let (size, zoom) = fitted(widget)
    // What to say comes from where Sosia is (plan 96).
    if widget.model.widget.ideas != nil, widget.corner == nil, let corner = cornerUnderIsland(for: widget, size) {
      widget.show(at: corner, size: size)
      CATransaction.flush()
      pointerMoved()
      return startLife(of: widget)
    }
    if let window = widget.beside {
      let box = Self.spot(beside: window, size: size, now: widget.box, screens: NSScreen.screens.map(\.visibleFrame))
      widget.show(at: CGPoint(x: box.minX, y: box.maxY), size: size, zoom: zoom)
      CATransaction.flush()
      return pointerMoved()
    }
    // One still being written gets room for a likely one, so it seldom has to move.
    let room = CGSize(width: size.width, height: widget.model.isOpen ? max(size.height, 300 * zoom) : size.height)
    let stay = widget.box.map { (serial: Int?.none, rect: $0) }
    let spot = placeNote(
      size: widget.corner == nil ? room : size, anchor: nil, display: widgetScreen, busy: widget.map, stay: stay,
      leavingWidget: widget.id)
    widget.show(
      at: ScreenSpace.appKit(fromAX: spot.frame.origin, primaryHeight: primaryHeight), size: size, zoom: zoom)
    CATransaction.flush()
    // A timer can ring while Sosia sleeps, with nobody watching the pointer.
    if !isAwake { watchPointer() }
    pointerMoved()
    startLife(of: widget)
  }

  /// Nil when another card is there.
  private func cornerUnderIsland(for widget: WidgetPanel, _ size: CGSize) -> CGPoint? {
    guard let screen = NSScreen.screens.first(where: { $0.frame == activeScreenFrame }) else { return nil }
    let top = underIsland(on: screen)
    let box = Self.inside(
      CGRect(x: top.x - size.width / 2, y: top.y - size.height, width: size.width, height: size.height),
      screen.visibleFrame)
    guard !widgets.contains(where: { $0.id != widget.id && $0.box?.intersects(box) == true }) else { return nil }
    return CGPoint(x: box.minX, y: box.maxY)
  }

  // MARK: - How big it is (plan 115)

  /// The size every card has, unless the owner asked for one to be another. Those on screen change at once.
  /// `everyCard`: those too. Returns how many times its usual size the biggest one is now, or nil with none on screen.
  @discardableResult
  public func setCardSize(_ size: CardSize, everyCard: Bool = false) -> Double? {
    guard size != cardSize || everyCard else { return nil }
    cardSize = size
    let sized = widgets.filter { Self.isSized($0.whole) }
    if everyCard { for widget in sized { widget.ownSize = nil } }
    for widget in sized where widget.ownSize == nil { resize(widget) }
    return sized.map { Double($0.zoom) }.max()
  }

  /// One card, as the owner asked. Returns how many times its usual size it is now, or nil when it has gone.
  @discardableResult
  public func resizeWidget(_ id: Int, _ change: CardResize) -> Double? {
    guard let widget = widgets.first(where: { $0.id == id }), Self.isSized(widget.whole) else { return nil }
    // From how it looks: the screen may have held it back.
    let now = widget.corner == nil ? widget.ownSize ?? cardSize : .times(widget.zoom)
    widget.ownSize = change.size(from: now)
    resize(widget)
    return widget.zoom
  }

  /// The agents' card and the things to say keep theirs: they belong to the island.
  static func isSized(_ card: WidgetCard) -> Bool { !Tokens.Widget.isAgents(card) && card.ideas == nil }

  /// Round the middle it has, unless something is there.
  private func resize(_ widget: WidgetPanel) {
    guard let old = widget.box else { return }
    let (size, zoom) = fitted(widget)
    var box = CGRect(
      x: old.midX - size.width / 2, y: old.midY - size.height / 2, width: size.width, height: size.height)
    if let screen = screen(of: old) { box = Self.inside(box, screen.visibleFrame) }
    if !widget.isMoved, let window = widget.beside {
      box = Self.spot(beside: window, size: size, now: box, screens: NSScreen.screens.map(\.visibleFrame))
    } else if !widget.isMoved {
      let spot = placeNote(
        size: size, anchor: nil, display: widgetScreen, busy: widget.map, stay: (serial: nil, rect: box),
        leavingWidget: widget.id)
      box = ScreenSpace.appKit(fromAX: spot.frame, primaryHeight: primaryHeight)
    }
    widget.show(at: CGPoint(x: box.minX, y: box.maxY), size: size, zoom: zoom)
    // Its buttons have moved: a click on its way was for something else.
    widget.shownAt = .now
    widget.panel.orderFrontRegardless()
    CATransaction.flush()
    pointerMoved()
    if !widget.isMoved { startLife(of: widget) }
  }

  /// Drawn finer, its lines come out a point or two taller or shorter, once SwiftUI has heard of it.
  private func settle(_ widget: WidgetPanel) {
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(30))
      guard let self, let corner = widget.corner, widgets.contains(where: { $0 === widget }) else { return }
      let (size, zoom) = fitted(widget)
      if size != widget.size { widget.show(at: corner, size: size, zoom: zoom) }
    }
  }

  /// Its size as it shows and how much that is enlarged, after leaving off the last parts of one taller than the screen. When it
  /// is to be drawn finer or coarser than before, it is from here on, and it is measured again a moment later.
  private func fitted(_ widget: WidgetPanel) -> (size: CGSize, zoom: CGFloat) {
    let screen =
      widget.isMoved ? widget.box.flatMap(screen(of:)) : NSScreen.screens.first { $0.frame == activeScreenFrame }
    let most = (screen?.visibleFrame.height ?? 800) - 80
    // All of it again first, as it may have room now: it can be on another screen.
    widget.model.widget = widget.whole
    widget.model.mostLegs = WidgetModel.legs
    var size = widget.measured()
    // A long trip gives up steps before a whole part goes.
    while size.height > most, widget.model.mostLegs > 2, widget.model.widget.trip != nil {
      widget.model.mostLegs -= 1
      size = widget.measured()
    }
    while size.height > most, widget.model.widget.blocks.count > 1 {
      widget.model.widget.blocks.removeLast()
      size = widget.measured()
    }
    guard Self.isSized(widget.whole), let room = screen?.visibleFrame.size else { return (size, 1) }
    let zoom = (widget.ownSize ?? cardSize).zoom(of: size, on: room)
    if widget.panel.zoom != zoom {
      widget.panel.zoom = zoom
      settle(widget)
    }
    return (CGSize(width: (size.width * zoom).rounded(), height: (size.height * zoom).rounded(.up)), zoom)
  }

  private func startLife(of widget: WidgetPanel) {
    // News of the agents is no reason to stay longer: nobody asked again.
    if widget.model.widget.agents != nil, widget.ending != nil { return }
    widget.ending?.cancel()
    guard !widget.model.isOpen, widget.model.widget.stay == .glance else { return }
    let id = widget.id
    widget.ending = Task { [weak self] in
      var wait = Tokens.Widget.life
      while true {
        guard (try? await Task.sleep(for: wait)) != nil, let self else { return }
        guard let box = widget.box, box.contains(NSEvent.mouseLocation) else { return self.closeWidget(id) }
        wait = Tokens.Widget.lifeMore
      }
    }
  }

  public func closeWidget(_ id: Int) {
    guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
    widgets.remove(at: index).close()
    onWidgetClosed?(id)
    if !hasWidgets { onWidgetsGone?() }
    if !isAwake, !model.dozing, widgets.isEmpty { stopWatchingPointer() }
  }

  /// Takes away what Sosia put up. A timer is the owner's own, so it stays.
  public func clearWidgets() {
    for widget in widgets where widget.model.widget.stay != .own { closeWidget(widget.id) }
  }

  /// A widget on a screen that has gone can't be seen or closed. One the owner moved is brought inside the screen it is on.
  func dropLostWidgets() {
    let screens = NSScreen.screens.map(\.frame)
    for widget in widgets {
      guard let box = widget.box else { continue }
      if !screens.contains(where: { $0.intersects(box) }) {
        closeWidget(widget.id)
      } else if widget.isMoved {
        place(widget)
      }
    }
  }

  func redrawWidgets() { widgets.forEach(applyDisplay) }

  /// The widgets take clicks only from the owner's pointer, over them. One being carried stays in the owner's hand,
  /// however fast it goes.
  func openWidgets(mouse: CGPoint, isOwners: Bool) {
    for widget in widgets {
      let isCarried = widget.isHeld && NSEvent.pressedMouseButtons & 1 == 1
      // The agents' close button hangs over the corner.
      let over = Tokens.Widget.isAgents(widget.model.widget) ? -Tokens.Agents.closeOver : 0
      let isUnder = !widget.model.isOpen && widget.box?.insetBy(dx: over, dy: over).contains(mouse) == true
      if !isUnder, widget.model.pointed != nil { widget.model.pointed = nil }
      widget.setOpen(isOwners && (isCarried || isUnder))
    }
  }
}
