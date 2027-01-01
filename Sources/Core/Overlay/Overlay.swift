import AppKit
import Safety
import SwiftUI
import WidgetFacts
import os

/// The overlay other modules drive, in the Edge look (docs/research/edge-look.md §8.3). It shows what it is told and
/// holds no business logic. Other modules reach back only through `onStop` and `onMuteToggle`.
public final class Overlay {
  /// The user pressed Stop on the island.
  public var onStop: (() -> Void)?
  /// The user pressed Mute on the island.
  public var onMuteToggle: (() -> Void)?
  /// The owner clicked the button of the caption on show.
  public var onCaptionButton: (() -> Void)?
  /// The owner clicked the orb while Sosia dozed (plan 37).
  public var onWake: (() -> Void)?
  /// The owner closed a note with its close button: the note's mark id (plan 24).
  public var onNoteClosed: ((Int) -> Void)?
  /// The notes on screen changed: all of them, oldest first.
  public var onNotesChanged: (([ShownNote]) -> Void)?
  /// The owner clicked a button on a task's card (plan 29).
  public var onJobAction: ((Int, JobAction) -> Void)?
  /// Where the screen with this frame (Quartz) is quiet, for the reply's note (plan 56); nil when Sosia can't see it.
  public var quietSpace: (@Sendable (CGRect) async -> BusyMap?)?
  /// Whether the screen is as it was when `quietSpace` last looked: no step since.
  public var screenHolds: () -> Bool = { true }
  /// The owner clicked a button on a widget (plan 57).
  public var onWidgetAction: ((Int, WidgetCard.Button.Action) -> Void)?
  /// A widget went: closed, replaced, or its time was up.
  public var onWidgetClosed: ((Int) -> Void)?
  /// The last of those `hasWidgets` counts went, or was kept.
  public var onWidgetsGone: (() -> Void)?
  /// Any that would go by itself soon. Asleep, the stop keys wait for these alone: a list or a card the owner placed can stay
  /// for hours, and has its ×.
  public var hasWidgets: Bool {
    // A camera's too, wherever it was put: Esc twice must end it when Sosia sleeps (plan 84).
    widgets.contains { ($0.model.widget.stay == .glance && !$0.isMoved) || $0.model.widget.camera != nil }
  }
  /// The voices' raw RMS levels (microphone, playback), read once a frame. AudioIO writes them lock-free.
  public var levelSource: (() -> (mic: Float, playback: Float))?

  public private(set) var isAwake = false
  public var phase: OverlayPhase { model.phase }

  static let log = Logger(subsystem: "app.sosia", category: "overlay")

  let model = IslandModel()
  /// The owner's orb colour, applied to whichever theme the system's appearance picks.
  var orbColour = OrbColour.blue
  private let orbSurface = OrbSurface(
    frame: CGRect(origin: .zero, size: CGSize(width: Tokens.Island.orbDrawable, height: Tokens.Island.orbDrawable)))
  /// The pill's sound wave, moved each frame, and the light round it.
  private let wave = SoundWave(
    frame: CGRect(origin: .zero, size: CGSize(width: Tokens.Wave.width, height: Tokens.Wave.height)))
  private let pillLight = PillLight(frame: .zero)
  private var renderer: OverlayRenderer?
  /// The shaders compiling at launch; also awaited by `menuBarOrb` and `orbArt`, so they are built once.
  private var rendererLoading: Task<OverlayRenderer?, Never>?
  let clock = FrameClock()
  private var orb = OrbAnimator()
  var edge = EdgeAnimator()
  var stages: [StagePanel] = []
  var island: OverlayPanel?
  /// Pointer watchers while awake: the island's panel takes clicks only with the pointer over the island or its card.
  private var pointerMonitors: [Any] = []
  /// The screen the island and the edge light are on, kept for the whole session (§5.1: don't follow the mouse).
  private(set) var activeScreenFrame: CGRect?
  /// Bumped on every wake and sleep, so an older fade's completion can't act on a newer state.
  private var generation = 0
  private var observers: [NSObjectProtocol] = []
  var marks: [Mark] = []
  var markSerial = 0
  /// Each fading mark's timer, by serial.
  var fades: [Int: Task<Void, Never>] = [:]
  var confirmPanel: ConfirmPanel?
  /// The question shown is the one after Stop, about jobs still at work (plan 104).
  public internal(set) var asksToStop = false
  /// The field for typing to Sosia (plan 69), and the words left in it when it last closed.
  var typePanel: TypePanel?
  var typeDraft = TypePanel.Draft()
  /// The beginning Sosia put in the field (plan 96).
  var typeBeginning: String?
  /// The field opened, or closed without a message.
  public var onTyping: ((Bool) -> Void)?
  /// The owner sent a message: its text, and the parts pasted into it.
  public var onTyped: ((_ text: String, _ pasted: [String]) -> Void)?
  /// Each note's panel, by its mark's serial (plan 24).
  var notePanels: [Int: NotePanel] = [:]
  /// A panel made ahead of time for the next note (plan 54).
  var spareNote: NotePanel?
  /// The reply shown on screen, and the last message the owner closed (plan 56; `ReplyNote.swift`).
  var replyNote: ReplyNote?
  var closedReply: Int?
  /// The room found for the next reply while the model thinks.
  var replyRoom: ReplyRoom?
  /// Counts the looks for it, so an older look that ends later is dropped.
  var replyRoomLooks = 0
  /// The widgets on screen or on their way, oldest first (plan 57; `WidgetPanel.swift`).
  var widgets: [WidgetPanel] = []
  /// How big the cards are (plan 115).
  var cardSize = CardSize.usual
  var widgetSerial = 0
  /// The last pointer move was Sosia's own, so a note stays closed to the click that may follow it.
  private var pointerIsOurs = false
  /// Whether a click now is for one of Sosia's cards.
  public nonisolated let cardTouch = CardTouch()
  /// Whether the field for typing has the keyboard (plan 69), for the same thread.
  public nonisolated let typingTouch = CardTouch()
  public var isTyping: Bool { typePanel != nil }
  /// The steps of Sosia's own that are using the pointer now (plan 63).
  private var pointerSteps = 0
  /// The note the model is writing in its reply, until it is finished (plan 54).
  var writing: WrittenNote?
  /// What `onNotesChanged` last said.
  var shownNotes: [ShownNote] = []
  /// The corners round the window being reviewed, and the finished list (plan 106; `OverlayReview.swift`).
  var reviewFrame: ReviewFrame?
  var reviewPanel: ReviewPanel?
  /// What hides the rest of the screen while Sosia presents, and its buttons (plan 111; `OverlayPresent.swift`).
  var presentPanel: PresentPanel?
  var presentBar: PresentBar?
  /// The transcript box under the island, made when first shown.
  var transcriptPanel: OverlayPanel?
  private let transcriptModel = TranscriptModel()
  /// Whether the transcript box shows while awake. Off unless the owner asks for it.
  public private(set) var transcriptShown = false
  /// The target of the confirm on screen (AppKit), ringed while it waits.
  var confirmTarget: CGRect?
  private var lastTick: Double = 0
  /// Which stage the ghost pointer is on.
  private var pointerStage: Int?
  /// The pointer's travel time as a share of the usual, set by the pace.
  private var pointerScale = 1.0

  #if DEBUG
    /// Debug story only: a fixed level instead of the microphone's and playback's.
    var levelOverride: Float?
  #else
    private var levelOverride: Float? { nil }
  #endif

  /// How long a mark or drawing stays unless it is sticky (eyes-hands-safety.md §9).
  static let markLife: Duration = .seconds(8)
  /// Written text needs reading time (draw-write-transcript.md §4).
  static let noteLife: Duration = .seconds(15)
  /// The most notes on screen at once: a new one replaces the oldest (plan 24).
  static let noteCap = 20

  public init() {
    model.onStop = { [weak self] in self?.onStop?() }
    model.onMute = { [weak self] in self?.onMuteToggle?() }
    model.onOrb = { [weak self] in self?.orbClicked() }
    model.onCardButton = { [weak self] in self?.captionClicked() }
    model.onAnswer = { [weak self] yes in self?.confirmPanel?.clicked(yes) }
    model.onJobIcon = { [weak self] id in self?.toggleJob(id) }
    model.onJobClose = { [weak self] in self?.closeJob() }
    model.onJobAction = { [weak self] id, action in self?.jobClicked(id, action) }
    model.display = .current
    transcriptModel.display = model.display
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
    let loading = Task { await OverlayRenderer.load() }
    rendererLoading = loading
    Task { [weak self] in
      guard let renderer = await loading.value, let self else { return }
      self.rendererLoaded(renderer)
    }
  }

  /// The orb for other windows, drawn with this overlay's renderer (plan 46).
  public private(set) lazy var orbArt = OrbArt(loading: rendererLoading)

  /// The orb in colour for the menu bar, `points` across, drawn by the island's renderer at four pixels a point so
  /// it stays sharp on any display. Nil when Metal can't draw it; the caller keeps its plain icon.
  public func menuBarOrb(points: CGFloat) async -> NSImage? {
    guard let renderer = await rendererLoading?.value,
      let orb = OrbStill.render(renderer, pixels: Int(points * 4), palette: Theme.day.tinted(orbColour).orbPalette)
    else { return nil }
    let image = NSImage(cgImage: orb, size: NSSize(width: points, height: points))
    image.accessibilityDescription = "Sosia"
    return image
  }

  /// The orb in its colour with room for its glow, as a PNG `pixels` square: for a page in the browser.
  public func orbPicture(pixels: Int) async -> Data? {
    guard let renderer = await rendererLoading?.value,
      let orb = OrbStill.render(renderer, pixels: pixels, halo: 1.9, palette: Theme.day.tinted(orbColour).orbPalette)
    else { return nil }
    return NSBitmapImageRep(cgImage: orb).representation(using: .png, properties: [:])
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
    model.dozing = false
    if asksToStop { hideConfirm() }
    generation += 1
    closedReply = nil
    activeScreenFrame = target.frame
    // A task card left open comes back armed afresh.
    jobCardShownAt = .now
    applyTheme()
    buildStages()
    placeIsland(on: target)
    placeTranscript()
    watchPointer()
    for panel in allPanels {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
    if let spareNote { spareNote.standBy() } else { readySpareNote() }
    lastTick = 0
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
    model.dozing = false
    generation += 1
    let current = generation
    // Widgets outlive the session, and still need to know when the pointer is on them.
    if widgets.isEmpty { stopWatchingPointer() } else { island?.ignoresMouseEvents = true }
    typePanel?.end()
    typeDraft = TypePanel.Draft()
    hideConfirm()
    clearMarks()
    endReply(flyingHome: false)
    hidePointer()
    transcriptPanel?.orderOut(nil)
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
      self.spareNote?.panel.orderOut(nil)
      // The edge light's surfaces are about 29 MB, and nobody sees them (plan 100). The next wake adds them again.
      self.stages.forEach { $0.view.removeStrips() }
    }
  }

  /// Asleep while background tasks run on (plan 37): the island stays, small, with "Asleep", the task icons and
  /// Stop. The edge light, marks, transcript box and caption go, and the frame clock slows. The panels, the pointer
  /// watchers and the ghost pointer stay, for the tasks' steps and confirms. Only from awake.
  public func doze() {
    guard isAwake else { return }
    generation += 1
    typePanel?.end()
    typeDraft = TypePanel.Draft()
    model.dozing = true
    clearMarks()
    endReply(flyingHome: false)
    hidePointer()
    transcriptPanel?.orderOut(nil)
    setPhase(.idle)
    model.caption = nil
    model.muted = false
    // setPhase slowed the clock: dozing counts as waiting.
    edge.fade(to: 0, now: CACurrentMediaTime())
    announce(IslandModel.asleepLabel)
    layoutIsland()
  }

  /// A click on the orb: while dozing, only the owner's own fresh click wakes Sosia.
  private func orbClicked() {
    guard model.dozing, Self.ownersClick() else { return }
    onWake?()
  }

  // MARK: - State and words

  /// Sets the state, and optionally the current step's label (shown instead of the state's word). `isOwners`: the step is one
  /// for the owner to do.
  public func setPhase(_ phase: OverlayPhase, step: String? = nil, isOwners: Bool = false) {
    let changed = phase != model.phase || step != model.step
    let starting = phase == .working && model.phase != .working && step == nil
    model.phase = phase
    model.step = step
    model.isOwnersStep = isOwners
    // While anyone talks, Sosia works or a question waits, the captions stay up.
    transcriptModel.busy = phase != .listening && phase != .idle
    lightPill()
    pace()
    if starting { readyReply() }
    // The turn is over: the ghost pointer goes.
    if phase == .listening || phase == .hearing || phase == .idle { hidePointer() }
    if isAwake { pointerMoved() }
    // Waiting is announced with its question, by `showConfirm`.
    if changed, isAwake, phase != .idle, phase != .waiting { announce(model.label) }
    layoutIsland()
  }

  /// The light runs round the pill while Sosia works.
  func lightPill() { pillLight.show(model.pillIsLit, theme: noteTheme) }

  /// Replies are shown, not spoken (plan 22): each goes in a note where there's room (plan 56).
  public func setQuiet(_ quiet: Bool) {
    guard quiet != model.quiet else { return }
    model.quiet = quiet
    lightPill()
    layoutIsland()
  }

  /// The orb's colour (plan 22): the orb, the edge light, the ghost pointer and the keys follow at once.
  public func setOrbColour(_ colour: OrbColour) {
    guard colour != orbColour else { return }
    orbColour = colour
    applyTheme()
  }

  /// Shows words under the state, or clears them with nil. Since plan 11 these are notices: what is said goes to the
  /// transcript instead.
  public func showCaption(_ caption: Caption?) {
    let caption = caption.flatMap { $0.text.isEmpty ? nil : $0 }
    guard caption != model.caption else { return }
    model.caption = caption
    captionSince = .now
    layoutIsland()
  }

  /// When the words in the card last changed.
  private var captionSince = ContinuousClock.now

  /// The owner's own click, on words that have been there long enough to read, as for a confirm.
  private func captionClicked() {
    guard Self.ownersClick(), ConfirmPanel.takes(isRepeat: false, shownFor: .now - captionSince) else { return }
    onCaptionButton?()
  }

  /// Whether other apps' recordings and screen sharing show Sosia (plan 101). Its own eyes never do.
  public func setShownInRecordings(_ shown: Bool) { OverlayPanel.setRecorded(shown) }

  // MARK: - The transcript

  /// Shows or hides the transcript box. Asleep, it only remembers: the box comes with the next wake.
  public func setTranscriptShown(_ shown: Bool) {
    transcriptShown = shown
    guard isAwake else { return }
    if shown {
      placeTranscript()
    } else {
      transcriptPanel?.orderOut(nil)
    }
  }

  /// Adds a line to the transcript, or updates the one with its id.
  public func putTranscriptLine(_ line: TranscriptLine) {
    transcriptModel.log.put(line)
  }

  /// The pace (plan 18): the pointer's travel time as a share of the usual; at 0 the pointer jumps.
  public func setPace(pointerScale: Double) {
    self.pointerScale = max(0, pointerScale)
  }

  /// The one screen Sosia is limited to (plan 28), in Quartz: moved and resized marks must stay on it.
  var keepMarksTo: CGRect?

  /// The screen limit (plan 28): the island's tag, and the screen (Quartz) marks must stay on; nil for both when
  /// Sosia may use every screen.
  public func setFence(tag: String?, screen: CGRect?) {
    keepMarksTo = screen
    guard tag != model.fenceTag else { return }
    model.fenceTag = tag
    layoutIsland()
  }

  // MARK: - Tasks (plan 29)

  /// When the open task card came up, so a click meant for what was under it can't press one of its buttons.
  private var jobCardShownAt = ContinuousClock.now

  /// The tasks beside the island. With speech off, a task that has just come to need the owner opens its card by
  /// itself; with speech on, Sosia says the question instead. An open card whose buttons change is armed afresh, so a
  /// click aimed at the old ones can't press the new. Any other change, such as what an agent does now, leaves Stop working.
  public func setJobs(_ jobs: [JobCard]) {
    let before = model.jobs
    let openBefore = model.openJob.flatMap { open in before.first { $0.id == open } }
    let placeBefore = model.jobLayout.card
    for id in Set(jobs.compactMap(\.bundleID)) where model.jobIcons[id] == nil {
      if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
        model.jobIcons[id] = NSWorkspace.shared.icon(forFile: url.path)
      }
    }
    model.jobs = jobs
    if let open = model.openJob, !jobs.contains(where: { $0.id == open }) { model.openJob = nil }
    // Quiet, a task's question opens its card; dozing, its end does too, as nothing else would tell the owner.
    if model.quiet || model.dozing,
      let asks = JobLayout.opensByItself(before: before, after: jobs, open: model.openJob, ended: model.dozing)
    {
      openJob(asks)
    } else if let open = model.openJob,
      JobCardMetrics.changesAClick(openBefore, jobs.first { $0.id == open }) || model.jobLayout.card != placeBefore
    {
      jobCardShownAt = .now
    }
    layoutIsland()
  }

  private func openJob(_ id: Int) {
    model.openJob = id
    jobCardShownAt = .now
  }

  private func toggleJob(_ id: Int) {
    guard Self.ownersClick() else { return }
    if model.openJob == id { model.openJob = nil } else { openJob(id) }
    layoutIsland()
  }

  func closeJob() {
    guard model.openJob != nil else { return }
    model.openJob = nil
    layoutIsland()
  }

  /// A button on a task's card: only the owner's own fresh click, once the card has been up long enough to be
  /// seen, as the confirm row asks.
  private func jobClicked(_ id: Int, _ action: JobAction) {
    guard Self.ownersClick(), ConfirmPanel.takes(isRepeat: false, shownFor: .now - jobCardShownAt) else { return }
    if action == .clear || action.isAnswer { closeJob() }
    onJobAction?(id, action)
  }

  /// Whether the event being handled is the owner's own fresh click on an overlay panel.
  static func ownersClick() -> Bool {
    guard let event = NSApp.currentEvent, event.window is OverlayPanel else { return false }
    return ConfirmPanel.isClick(event.type, age: ProcessInfo.processInfo.systemUptime - event.timestamp)
      && RealInput.isReal(event)
  }

  /// The owner clicked somewhere else: an open task card closes. Sosia's own clicks leave it.
  private func clickedElsewhere(_ event: NSEvent) {
    guard model.openJob != nil, let screen = activeScreen, RealInput.isReal(event) else { return }
    let inside = model.hitRects(in: islandFrame(on: screen)).contains { $0.contains(NSEvent.mouseLocation) }
    if !inside { closeJob() }
  }

  // MARK: - The checklist

  /// Shows the task's checklist on the island and in the transcript box, or takes it away with nil (plan 17).
  public func setPlan(_ list: TaskList?) {
    let list = list.flatMap { $0.items.isEmpty ? nil : $0 }
    guard list != model.plan else { return }
    model.plan = list
    transcriptModel.plan = list
    // The box grows or shrinks to hold the list.
    if transcriptShown { placeTranscript() }
    if isAwake, model.phase == .working { announce(model.label) }
    layoutIsland()
  }

  /// Takes a line away: speech that came to nothing.
  public func dropTranscriptLine(_ id: Int) {
    transcriptModel.log.drop(id)
  }

  /// Shows whether the microphone is muted. Muted, the light doesn't move with the microphone.
  public func setMuted(_ muted: Bool) {
    model.muted = muted
    layoutIsland()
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
    let duration = pointer.move(to: local, reduceMotion: model.display.reduceMotion, scale: pointerScale)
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

  /// Marks Sosia just changed, with the timer that takes their frame away (plan 25).
  /// The dashed frames' timers, and whether each frame shows yet (plan 25).
  var frameTimers: [Int: (task: Task<Void, Never>, shown: Bool)] = [:]

  // MARK: - Each frame

  func frame(dt: Double, now: Double) {
    stepNotes(dt: dt)
    let raw = levelSource?() ?? (mic: 0, playback: 0)
    let mic = model.muted ? 0 : levelFromRMS(raw.mic)
    let level = levelOverride ?? drivingLevel(model.phase, mic: mic, playback: levelFromRMS(raw.playback))
    let reduceMotion = model.display.reduceMotion
    let dark = model.theme.isNight
    orb.step(dt: dt, now: now * 1000, phase: model.phase, level: level, dark: dark, reduceMotion: reduceMotion)
    edge.step(dt: dt, now: now, phase: model.phase, level: level, reduceMotion: reduceMotion)
    if model.showsPill { wave.step(dt: dt, now: now, level: level, mode: model.wave) }
    if let renderer {
      var items: [OverlayRenderer.Item] = []
      if isAwake || model.shown { items.append(orbFrame()) }
      if !edge.isDark, let stage = activeStage { items += edgeFrame(on: stage) }
      renderer.draw(items)
    }
    if confirmTarget != nil { stages.forEach { $0.view.ring.turn(to: edge.angleDeg) } }
    // Once a second: the system's appearance.
    if now - lastTick >= 1 {
      lastTick = now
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
    let theme = Theme.of(dark: dark).tinted(orbColour)
    guard theme != model.theme || stages.contains(where: { !$0.themed }) else { return }
    model.theme = theme
    transcriptModel.theme = theme
    for index in stages.indices {
      stages[index].view.apply(theme, contrast: model.display.increaseContrast)
      stages[index].themed = true
    }
    redrawWidgets()
    lightPill()
  }

  private func displayOptionsChanged() {
    model.display = .current
    transcriptModel.display = model.display
    for stage in stages { stage.view.apply(model.theme, contrast: model.display.increaseContrast) }
    lightPill()
    syncNotes()
    redrawReply()
    redrawWidgets()
  }

  /// VoiceOver hears state changes and questions; not captions, which Sosia is already saying.
  /// Has VoiceOver say `text`. Also for a reply shown on the island rather than spoken (plan 19).
  public func announce(_ text: String) {
    guard !text.isEmpty, let view = island?.contentView else { return }
    NSAccessibility.post(
      element: view, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  // MARK: - Panels

  struct StagePanel {
    let panel: OverlayPanel
    let view: StageView
    let frame: CGRect
    let scale: CGFloat
    let builtIn: Bool
    var themed = false
  }

  /// The panels that show while awake. The transcript box joins them when it is on.
  private var allPanels: [NSPanel] {
    stages.map(\.panel) + [island].compactMap { $0 } + (transcriptShown ? [transcriptPanel].compactMap { $0 } : [])
  }

  var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
  var activeScreen: NSScreen? { NSScreen.screens.first { $0.frame == activeScreenFrame } }
  var activeStage: StagePanel? { stages.first { $0.frame == activeScreenFrame } }

  private func stageIndex(ofAX point: CGPoint) -> Int? {
    ScreenSpace.screenIndex(ofAX: point, frames: stages.map(\.frame), primaryHeight: primaryHeight)
  }

  /// How many surfaces the edge light has now, for tests.
  var edgeStrips: Int { stages.reduce(0) { $0 + $1.view.stripRects.count } }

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
  func layoutIsland() {
    guard let island, let screen = activeScreen else { return }
    let target = panelFrame(on: screen)
    let current = island.frame
    placeTranscript()
    if isAwake { pointerMoved() }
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

  /// The island's glass on the screen, without its panel's margins.
  func islandFrame(on screen: NSScreen) -> CGRect {
    IslandPlacement.frame(
      screenFrame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
      menuBarThickness: NSStatusBar.system.thickness, size: model.groupSize)
  }

  /// The orb's middle on the screen while it sits over the pill (AppKit), or over the wide island's row.
  var orbCentre: CGPoint? {
    guard let screen = activeScreen else { return nil }
    let group = islandFrame(on: screen)
    let across =
      model.showsPill
      ? group.midX : group.midX - model.width / 2 + Tokens.Island.padding.left + Tokens.Island.orbColumn / 2
    let down = Tokens.Island.padding.top + (model.showsPill ? Tokens.Island.orbCell : Tokens.Island.rowHeight) / 2
    return CGPoint(x: across, y: group.maxY - down)
  }

  /// Puts the transcript box 8 pt under the island, centred on it, when it is on and Sosia is awake.
  static let transcriptLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)

  private func placeTranscript() {
    guard isAwake, !model.dozing, transcriptShown, let screen = activeScreen else { return }
    let island = islandFrame(on: screen)
    let margin = TranscriptView.margin
    let width = TranscriptView.width + margin.left + margin.right
    let height = TranscriptView.height(plan: transcriptModel.plan) + margin.top + margin.bottom
    let frame = CGRect(x: island.midX - width / 2, y: island.minY - 8 - height, width: width, height: height)
    let panel =
      transcriptPanel
      ?? {
        let panel = OverlayPanel(frame: frame, interactive: false)
        // One level under the other overlay panels: the box never covers the confirm card, the target's ring, the
        // ghost pointer or a drawing, however they are ordered.
        panel.level = Self.transcriptLevel
        panel.contentView = PassThroughHostingView(rootView: TranscriptView(model: transcriptModel))
        transcriptPanel = panel
        return panel
      }()
    // Only coming on screen shows faded captions again; a relayout while it shows does not.
    if !panel.isVisible { transcriptModel.reveals += 1 }
    panel.setFrame(frame, display: true)
    panel.alphaValue = 1
    panel.orderFrontRegardless()
  }

  private func panelFrame(on screen: NSScreen) -> CGRect {
    let frame = islandFrame(on: screen)
    let margin = IslandView.margin
    return CGRect(
      x: frame.minX - margin.left, y: frame.minY - margin.bottom, width: frame.width + margin.left + margin.right,
      height: frame.height + margin.top + margin.bottom)
  }

  /// Follows the pointer so the island's panel takes clicks only over the island, its card and the tasks beside it,
  /// and watches for clicks elsewhere, which close a task card. A panel that takes
  /// mouse events takes them over its whole frame, transparent or not, so it switches as the pointer comes and goes
  /// (plan 22's review). The handlers run on the main thread.
  func watchPointer() {
    guard pointerMonitors.isEmpty else { return }
    let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: moves, handler: { [weak self] event in MainActor.assumeIsolated { self?.pointerMoved(event) } })
    {
      pointerMonitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: moves,
      handler: { [weak self] event in
        MainActor.assumeIsolated { self?.pointerMoved(event) }
        return event
      })
    {
      pointerMonitors.append(local)
    }
    watchClicksElsewhere()
    pointerMoved()
  }

  /// Clicks in other apps close an open task card (plan 29). The monitor goes with the pointer's.
  private func watchClicksElsewhere() {
    if let clicks = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown],
      handler: { [weak self] event in MainActor.assumeIsolated { self?.clickedElsewhere(event) } })
    {
      pointerMonitors.append(clicks)
    }
  }

  func stopWatchingPointer() {
    pointerMonitors.forEach(NSEvent.removeMonitor)
    pointerMonitors = []
    island?.ignoresMouseEvents = true
    openPanels.forEach { $0.setOpen(false) }
    noteCardTouch()
  }

  private func noteCardTouch() {
    let isOn =
      openPanels.contains { !$0.panel.ignoresMouseEvents }
      || widgets.contains { !$0.panel.ignoresMouseEvents } || presentBar?.ignoresMouseEvents == false
    cardTouch.set(isOn)
  }

  /// A step of Sosia's own is about to use the pointer, or has done. Every note and widget is shut to it before this
  /// returns, so none of Sosia's own clicks, aimed at the app beneath, can land on one (plan 63). They stay shut until
  /// the owner moves the pointer, as the step's last events may still be on their way.
  public func usePointer(_ using: Bool) async {
    guard using else {
      pointerSteps = max(0, pointerSteps - 1)
      return
    }
    // A card the owner is pressing would get the end of Sosia's click. Moving it pauses Sosia, so this is seldom long.
    let limit = ContinuousClock.now + Self.pressWait
    while cardTouch.isOn, NSEvent.pressedMouseButtons & 1 == 1, .now < limit {
      try? await Task.sleep(for: .milliseconds(20))
      if Task.isCancelled { break }
    }
    pointerSteps += 1
    pointerIsOurs = true
    pointerMoved()
  }

  private static let pressWait: Duration = .seconds(3)

  /// `event` is the move that brought the pointer here, when there is one. A note or a widget opens to clicks only for
  /// the owner's own pointer, whoever is talking, and never during a pointer step of Sosia's.
  func pointerMoved(_ event: NSEvent? = nil, at mouse: CGPoint = NSEvent.mouseLocation) {
    if let event { pointerIsOurs = event.cgEvent.map(SyntheticMarker.isOurs) ?? false }
    if isAwake || model.dozing, let island, let screen = activeScreen {
      // Sosia's own pointer passes over the task icons and card, so a step's click lands in the app beneath them.
      let rects = model.hitRects(in: islandFrame(on: screen), withJobs: !pointerIsOurs)
      let over = rects.contains { $0.contains(mouse) }
      if island.ignoresMouseEvents == over { island.ignoresMouseEvents = !over }
    }
    let isOwners = !pointerIsOurs && pointerSteps == 0
    for panel in openPanels {
      // A note still being written has no close button yet.
      panel.setOpen(
        isAwake && isOwners && panel.card.isDone && NoteMetrics.hitRects(of: panel.box).contains { $0.contains(mouse) })
    }
    openWidgets(mouse: mouse, isOwners: isOwners)
    presentBar?.setOpen(isOwners && presentBar?.frame.contains(mouse) == true)
    noteCardTouch()
  }

  private func placeIsland(on screen: NSScreen) {
    activeScreenFrame = screen.frame
    model.screenWidth = screen.frame.width
    if island == nil {
      let panel = OverlayPanel(frame: panelFrame(on: screen), interactive: true)
      panel.contentView = FirstMouseHostingView(
        rootView: IslandView(model: model, orb: orbSurface, wave: wave, pillLight: pillLight))
      island = panel
    }
    island?.setFrame(panelFrame(on: screen), display: true)
  }

  private func screensChanged() {
    dropLostWidgets()
    guard isAwake else {
      // A timer can ring before the next wake, so its card needs a screen that is there.
      if !NSScreen.screens.contains(where: { $0.frame == activeScreenFrame }), let screen = Self.screenUnderMouse() {
        activeScreenFrame = screen.frame
      }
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
    // A note on a screen that went is dropped: the owner could not see or close it.
    let frames = screens.map(\.frame)
    let lost = screenNotes.filter { note in !frames.contains { $0.intersects(note.rect) } }
    if !lost.isEmpty {
      lost.forEach { dropMark($0.serial) }
      drawMarks()
    }
    if let screen = activeScreen { placeIsland(on: screen) }
    replaceReply()
    placeTranscript()
    for panel in allPanels {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
    // Dozing, the transcript box stays hidden (plan 37).
    if model.dozing { transcriptPanel?.orderOut(nil) }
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
