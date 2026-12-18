import AppKit
import SwiftUI
import os

/// The overlay other modules drive, in the Edge look (docs/research/edge-look.md §8.3). It shows what it is told and
/// holds no business logic. Other modules reach back only through `onStop` and `onMuteToggle`.
public final class Overlay {
  /// The user pressed Stop on the island.
  public var onStop: (() -> Void)?
  /// The user pressed Mute on the island.
  public var onMuteToggle: (() -> Void)?
  /// The voices' raw RMS levels (microphone, playback), read once a frame. AudioIO writes them lock-free.
  public var levelSource: (() -> (mic: Float, playback: Float))?

  public private(set) var isAwake = false
  public var phase: OverlayPhase { model.phase }

  static let log = Logger(subsystem: "app.sosia", category: "overlay")

  let model = IslandModel()
  private let orbSurface = OrbSurface(
    frame: CGRect(origin: .zero, size: CGSize(width: Tokens.Island.orbDrawable, height: Tokens.Island.orbDrawable)))
  private var renderer: OverlayRenderer?
  private let clock = FrameClock()
  private var orb = OrbAnimator()
  private var edge = EdgeAnimator()
  private var stages: [StagePanel] = []
  private var island: OverlayPanel?
  /// The screen the island and the edge light are on, kept for the whole session (§5.1: don't follow the mouse).
  private var activeScreenFrame: CGRect?
  /// Bumped on every wake and sleep, so an older fade's completion can't act on a newer state.
  private var generation = 0
  /// A pending `clearCaption`.
  private var captionClear: Task<Void, Never>?
  private var observers: [NSObjectProtocol] = []
  private var marks: [Mark] = []
  private var markSerial = 0
  private var confirmPanel: ConfirmPanel?
  /// The target of the confirm on screen (AppKit), ringed while it waits.
  private var confirmTarget: CGRect?
  private var wokeAt: Double?
  private var lastTick: Double = 0
  /// Which stage the ghost pointer is on.
  private var pointerStage: Int?

  #if DEBUG
    /// Debug story only: a fixed level instead of the microphone's and playback's.
    var levelOverride: Float?
    /// Debug story only: the timer's seconds, instead of the time since wake.
    var elapsedOverride: Int?
  #else
    private var levelOverride: Float? { nil }
    private var elapsedOverride: Int? { nil }
  #endif

  /// How long a mark stays unless it is sticky (eyes-hands-safety.md §9).
  static let markLife: Duration = .seconds(8)

  public init() {
    model.onStop = { [weak self] in self?.onStop?() }
    model.onMute = { [weak self] in self?.onMuteToggle?() }
    model.onAnswer = { [weak self] yes in self?.confirmPanel?.clicked(yes) }
    model.display = .current
    clock.onFrame = { [weak self] dt, now in self?.frame(dt: dt, now: now) }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
      ) { [weak self] _ in
        // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
        MainActor.assumeIsolated { self?.screensChanged() }
      })
    observers.append(
      NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        // Safe: as above, `queue: .main`.
        MainActor.assumeIsolated { self?.displayOptionsChanged() }
      })
    Task { [weak self] in
      let renderer = await OverlayRenderer.load()
      guard let self, let renderer else { return }
      self.rendererLoaded(renderer)
    }
  }

  private func rendererLoaded(_ renderer: OverlayRenderer) {
    self.renderer = renderer
    renderer.configure(orbSurface.metal)
    if isAwake { buildStages() }
  }

  // MARK: - Wake and sleep

  /// Shows the overlay on the given screen, or the one under the mouse. Returns false, and stays asleep, when
  /// there is no screen to show it on; the caller must then not treat the session as awake.
  @discardableResult
  public func wake(on screen: NSScreen? = nil) -> Bool {
    guard let target = screen ?? Self.screenUnderMouse() else {
      Self.log.error("wake: no screen")
      return false
    }
    isAwake = true
    generation += 1
    activeScreenFrame = target.frame
    applyTheme()
    buildStages()
    placeIsland(on: target)
    for panel in allPanels {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
    wokeAt = nil
    lastTick = 0
    model.elapsed = elapsedOverride ?? 0
    setPhase(.listening)
    model.shown = true
    edge.fade(to: 1, now: CACurrentMediaTime())
    // A sleep's fade may not have stopped the clock yet, and its view may be gone after a screen change.
    clock.stop()
    if let view = activeStage?.view { clock.start(on: view) }
    return true
  }

  /// Hides the overlay: the island tucks away and the light fades over 700 ms, then the panels go and the frame
  /// clock stops, so nothing ticks while asleep.
  public func sleep() {
    isAwake = false
    generation += 1
    let current = generation
    hideConfirm()
    clearMarks()
    hidePointer()
    setPhase(.idle)
    model.caption = nil
    model.muted = false
    model.shown = false
    edge.fade(to: 0, now: CACurrentMediaTime())
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(Tokens.Time.edgeFade + 0.05))
      guard let self, self.generation == current else { return }
      self.clock.stop()
      self.allPanels.forEach { $0.orderOut(nil) }
    }
  }

  // MARK: - State and words

  /// Sets the state, and optionally the current step's label (shown instead of the state's word).
  public func setPhase(_ phase: OverlayPhase, step: String? = nil) {
    let changed = phase != model.phase || step != model.step
    model.phase = phase
    model.step = step
    clock.slow = phase == .waiting
    // The turn is over: the ghost pointer goes.
    if phase == .listening || phase == .hearing || phase == .idle { hidePointer() }
    // Waiting is announced with its question, by `showConfirm`.
    if changed, isAwake, phase != .idle, phase != .waiting { announce(model.label) }
    layoutIsland()
  }

  /// Shows words under the state, or clears them with nil. New words cancel a pending `clearCaption`.
  public func showCaption(_ caption: Caption?) {
    let caption = caption.flatMap { $0.text.isEmpty ? nil : $0 }
    guard caption != model.caption else { return }
    captionClear?.cancel()
    captionClear = nil
    model.caption = caption
    layoutIsland()
  }

  /// Clears the words `delay` from now, unless others replace them first, and the island narrows (edge-look.md
  /// §1.3: 800 ms after the user stops, 1,100 ms after Sosia finishes a sentence).
  public func clearCaption(after delay: Duration) {
    captionClear?.cancel()
    let shown = model.caption
    captionClear = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard let self, !Task.isCancelled, self.model.caption == shown else { return }
      self.showCaption(nil)
    }
  }

  /// Shows whether the microphone is muted. Muted, the light doesn't move with the microphone.
  public func setMuted(_ muted: Bool) {
    model.muted = muted
  }

  // MARK: - The ghost pointer

  /// Moves the ghost pointer to an AX point and returns when it is about 80 % there (at once if it is already
  /// near), so the action can start without waiting for the animation (§6.2). The first move of a turn starts from
  /// the user's own pointer.
  public func movePointer(to point: CGPoint) async {
    guard isAwake, let index = stageIndex(ofAX: point) else { return }
    if let old = pointerStage, old != index, old < stages.count { stages[old].view.pointer.hide() }
    let stage = stages[index]
    let pointer = stage.view.pointer
    let local = ScreenSpace.local(fromAX: point, screen: stage.frame, primaryHeight: primaryHeight)
    if !pointer.isShown || pointerStage != index {
      let mouse = NSEvent.mouseLocation
      let start =
        stage.frame.contains(mouse) ? CGPoint(x: mouse.x - stage.frame.minX, y: mouse.y - stage.frame.minY) : local
      pointer.place(at: start)
      pointer.show()
    }
    pointerStage = index
    let from = pointer.position ?? local
    let distance = hypot(local.x - from.x, local.y - from.y)
    let duration = pointer.move(to: local, reduceMotion: model.display.reduceMotion)
    guard distance >= Tokens.Pointer.nearby else { return }
    try? await Task.sleep(for: .seconds(duration * Tokens.Pointer.returnAt))
  }

  /// The ghost pointer's click: a press and a ripple where it is.
  public func click() {
    guard isAwake, let index = pointerStage, index < stages.count else { return }
    stages[index].view.pointer.click(reduceMotion: model.display.reduceMotion)
  }

  public func hidePointer() {
    if let index = pointerStage, index < stages.count { stages[index].view.pointer.hide() }
    pointerStage = nil
  }

  #if DEBUG
    /// The debug story's pointer, placed each frame rather than animated, so `--at` shows any moment exactly.
    func storyPointer(at point: CGPoint, pressed: Bool, ripple: Double?) {
      guard isAwake, let index = stageIndex(ofAX: point) else { return }
      let pointer = stages[index].view.pointer
      pointer.place(at: ScreenSpace.local(fromAX: point, screen: stages[index].frame, primaryHeight: primaryHeight))
      pointer.show()
      pointer.pose(pressed: pressed, ripple: ripple)
      pointerStage = index
    }

    /// The debug story's confirm, which doesn't take the keyboard from whatever the owner is using.
    func showConfirm(_ card: ConfirmCard, takesKeys: Bool, answer: @escaping (Bool) -> Void) {
      presentConfirm(card, takesKeys: takesKeys, answer: answer)
    }
  #endif

  // MARK: - Marks

  /// Points at an AX point. One pointer mark at a time.
  public func point(at quartz: CGPoint, label: String?) {
    guard isAwake else { return }
    marks.removeAll { $0.kind == .pointer }
    _ = add(.pointer, MarkGeometry.dot(at: quartz, primaryHeight: primaryHeight), label: label, sticky: false)
  }

  /// Draws a box round an AX rect. It fades after 8 s unless `sticky`.
  public func highlight(_ quartz: CGRect, label: String?, sticky: Bool) {
    guard isAwake else { return }
    _ = add(.box, MarkGeometry.cocoa(quartz, primaryHeight: primaryHeight), label: label, sticky: sticky)
  }

  public func clearMarks() {
    marks = []
    drawMarks()
  }

  private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  private func add(_ kind: Mark.Kind, _ rect: CGRect, label: String?, sticky: Bool) -> Int {
    markSerial += 1
    let serial = markSerial
    marks.append(Mark(serial: serial, kind: kind, rect: rect, label: label, sticky: sticky))
    drawMarks()
    if !sticky {
      Task { [weak self] in
        try? await Task.sleep(for: Self.markLife)
        self?.removeMark(serial)
      }
    }
    return serial
  }

  private func removeMark(_ serial: Int) {
    let before = marks.count
    marks.removeAll { $0.serial == serial }
    if marks.count != before { drawMarks() }
  }

  private func drawMarks() {
    for stage in stages { stage.view.marks.show(MarkGeometry.local(marks, on: stage.frame)) }
  }

  // MARK: - Confirm

  /// Shows the question in the island's ask row and in a tag beside the target, rings the target, dims the edge
  /// light, and takes Return or Esc (§6.5). `answer` is called once, with true only for the user's own Return or
  /// click. Asleep, it answers no at once.
  public func showConfirm(_ card: ConfirmCard, answer: @escaping (Bool) -> Void) {
    presentConfirm(card, takesKeys: true, answer: answer)
  }

  private func presentConfirm(_ card: ConfirmCard, takesKeys: Bool, answer: @escaping (Bool) -> Void) {
    hideConfirm()
    guard isAwake else {
      answer(false)
      return
    }
    let target = card.frame.map { MarkGeometry.cocoa($0, primaryHeight: primaryHeight) }
    let screens = NSScreen.screens
    let screen =
      target.flatMap { rect in screens.first { $0.frame.intersects(rect) } } ?? activeScreen ?? screens.first
    guard let screen else {
      answer(false)
      return
    }
    model.ask = card
    layoutIsland()
    let islandFrame = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    let panel = ConfirmPanel(card: card, theme: model.theme, takesKeys: takesKeys)
    panel.setFrame(
      ConfirmPanel.frame(
        near: target, size: ConfirmPanel.size(for: card), screen: screen.frame, visible: screen.visibleFrame,
        fallback: CGPoint(x: islandFrame.midX, y: islandFrame.minY + IslandView.margin.bottom)),
      display: false)
    panel.onAnswer = { [weak self] yes in
      self?.hideConfirm()
      answer(yes)
    }
    confirmPanel = panel
    confirmTarget = target
    drawRing()
    edge.fade(to: Tokens.Edge.confirmOpacity, now: CACurrentMediaTime())
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    if takesKeys { panel.makeKey() }
    announce("Waiting for you. \(card.summary)")
  }

  /// Takes the question away and gives the keyboard back.
  public func hideConfirm() {
    guard let panel = confirmPanel else { return }
    confirmPanel = nil
    confirmTarget = nil
    panel.onAnswer = nil
    panel.orderOut(nil)
    model.ask = nil
    drawRing()
    if isAwake { edge.fade(to: 1, now: CACurrentMediaTime()) }
    layoutIsland()
  }

  private func drawRing() {
    for stage in stages {
      let local = confirmTarget.flatMap { target in
        target.intersects(stage.frame) ? target.offsetBy(dx: -stage.frame.minX, dy: -stage.frame.minY) : nil
      }
      stage.view.ring.show(around: local)
    }
  }

  // MARK: - Each frame

  private func frame(dt: Double, now: Double) {
    let wake = wokeAt ?? now
    wokeAt = wake
    let raw = levelSource?() ?? (mic: 0, playback: 0)
    let mic = model.muted ? 0 : levelFromRMS(raw.mic)
    let level = levelOverride ?? drivingLevel(model.phase, mic: mic, playback: levelFromRMS(raw.playback))
    let reduceMotion = model.display.reduceMotion
    let dark = model.theme.isNight
    orb.step(dt: dt, now: now * 1000, phase: model.phase, level: level, dark: dark, reduceMotion: reduceMotion)
    edge.step(dt: dt, now: now, phase: model.phase, level: level, reduceMotion: reduceMotion)
    if let renderer {
      var items: [OverlayRenderer.Item] = []
      if isAwake || model.shown { items.append(orbFrame()) }
      if !edge.isDark, let stage = activeStage { items += edgeFrame(on: stage) }
      renderer.draw(items)
    }
    if confirmTarget != nil { stages.forEach { $0.view.ring.turn(to: edge.angleDeg) } }
    // Once a second: the timer, and the system's appearance.
    if now - lastTick >= 1 {
      lastTick = now
      model.elapsed = elapsedOverride ?? Int(now - wake)
      applyTheme()
    }
  }

  private func orbFrame() -> OverlayRenderer.Item {
    let metal = orbSurface.metal
    let size = metal.drawableSize
    without { metal.setAffineTransform(CGAffineTransform(scaleX: CGFloat(orb.scale), y: CGFloat(orb.scale))) }
    let pixels = SIMD2(Float(size.width), Float(size.height))
    return OverlayRenderer.Item(
      layer: metal, shader: .orb(orb.uniforms(drawablePixels: pixels, palette: model.theme.orbPalette)))
  }

  private func edgeFrame(on stage: StagePanel) -> [OverlayRenderer.Item] {
    let radius = stage.builtIn ? Tokens.Edge.builtInRadius : 0
    return zip(stage.view.strips, stage.view.stripRects).map { layer, rect in
      let uniforms = edge.uniforms(
        screen: stage.frame.size, scale: stage.scale, cornerRadius: radius, strip: rect, theme: model.theme,
        contrast: model.display.increaseContrast)
      return OverlayRenderer.Item(layer: layer, shader: .edge(uniforms))
    }
  }

  // MARK: - Appearance and accessibility

  private func applyTheme() {
    let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let theme = Theme.of(dark: dark)
    guard theme != model.theme || stages.contains(where: { !$0.themed }) else { return }
    model.theme = theme
    for index in stages.indices {
      stages[index].view.apply(theme, contrast: model.display.increaseContrast)
      stages[index].themed = true
    }
  }

  private func displayOptionsChanged() {
    model.display = .current
    for stage in stages { stage.view.apply(model.theme, contrast: model.display.increaseContrast) }
  }

  /// VoiceOver hears state changes and questions; not captions, which Sosia is already saying.
  private func announce(_ text: String) {
    guard !text.isEmpty, let view = island?.contentView else { return }
    NSAccessibility.post(
      element: view, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  // MARK: - Panels

  private struct StagePanel {
    let panel: OverlayPanel
    let view: StageView
    let frame: CGRect
    let scale: CGFloat
    let builtIn: Bool
    var themed = false
  }

  private var allPanels: [NSPanel] { stages.map(\.panel) + [island].compactMap { $0 } }

  private var activeScreen: NSScreen? { NSScreen.screens.first { $0.frame == activeScreenFrame } }
  private var activeStage: StagePanel? { stages.first { $0.frame == activeScreenFrame } }

  private func stageIndex(ofAX point: CGPoint) -> Int? {
    ScreenSpace.screenIndex(ofAX: point, frames: stages.map(\.frame), primaryHeight: primaryHeight)
  }

  private func buildStages() {
    let screens = NSScreen.screens
    if stages.map(\.frame) != screens.map(\.frame) {
      stages.forEach { $0.panel.orderOut(nil) }
      pointerStage = nil
      stages = screens.map { screen in
        let frame = screen.frame
        let panel = OverlayPanel(frame: frame, interactive: false)
        let view = StageView(frame: CGRect(origin: .zero, size: frame.size))
        panel.contentView = view
        return StagePanel(
          panel: panel, view: view, frame: frame, scale: screen.backingScaleFactor,
          builtIn: CGDisplayIsBuiltin(Self.displayID(of: screen)) != 0)
      }
      applyTheme()
      drawMarks()
      drawRing()
    }
    // The edge light is on the active screen only.
    for stage in stages {
      if stage.frame == activeScreenFrame, let renderer {
        stage.view.addStrips(renderer, scale: stage.scale)
      } else {
        stage.view.removeStrips()
      }
    }
  }

  private static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
    let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    return number?.uint32Value ?? 0
  }

  /// Sizes the island's panel to the island plus its margins. It grows at once and shrinks after the drawer
  /// animation, so the island never draws outside it and its transparent margins stay small.
  private func layoutIsland() {
    guard let island, let screen = activeScreen else { return }
    let target = panelFrame(on: screen)
    let current = island.frame
    if target.width >= current.width && target.height >= current.height {
      island.setFrame(target, display: true)
      return
    }
    island.setFrame(target.union(current), display: true)
    let mine = generation
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(Tokens.Time.drawer + 0.05))
      guard let self, self.generation == mine, let island = self.island, let screen = self.activeScreen else {
        return
      }
      island.setFrame(self.panelFrame(on: screen), display: true)
    }
  }

  private func panelFrame(on screen: NSScreen) -> CGRect {
    let size = CGSize(width: model.width, height: model.height)
    let frame = IslandPlacement.frame(
      screenFrame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
      menuBarThickness: NSStatusBar.system.thickness, size: size)
    let margin = IslandView.margin
    return CGRect(
      x: frame.minX - margin.left, y: frame.minY - margin.bottom, width: frame.width + margin.left + margin.right,
      height: frame.height + margin.top + margin.bottom)
  }

  private func placeIsland(on screen: NSScreen) {
    activeScreenFrame = screen.frame
    if island == nil {
      let panel = OverlayPanel(frame: panelFrame(on: screen), interactive: true)
      panel.contentView = FirstMouseHostingView(rootView: IslandView(model: model, orb: orbSurface))
      island = panel
    }
    island?.setFrame(panelFrame(on: screen), display: true)
  }

  private func screensChanged() {
    guard isAwake else {
      stages.forEach { $0.panel.orderOut(nil) }
      stages = []
      pointerStage = nil
      return
    }
    // Stay on the active screen if it is still there (matched by its old frame, then by any screen at the same
    // origin); otherwise move to the screen under the mouse.
    let screens = NSScreen.screens
    let same =
      screens.first { $0.frame == activeScreenFrame }
      ?? screens.first { $0.frame.origin == activeScreenFrame?.origin }
    if let screen = same ?? Self.screenUnderMouse() { activeScreenFrame = screen.frame }
    buildStages()
    if let screen = activeScreen { placeIsland(on: screen) }
    for panel in allPanels {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
    if let view = activeStage?.view {
      clock.stop()
      clock.start(on: view)
    }
  }

  static func screenUnderMouse() -> NSScreen? {
    let screens = NSScreen.screens
    guard let index = IslandPlacement.screenIndex(containing: NSEvent.mouseLocation, frames: screens.map(\.frame))
    else { return nil }
    return screens[index]
  }
}
