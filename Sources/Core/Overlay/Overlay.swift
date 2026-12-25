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
  private var orbColour = OrbColour.blue
  private let orbSurface = OrbSurface(
    frame: CGRect(origin: .zero, size: CGSize(width: Tokens.Island.orbDrawable, height: Tokens.Island.orbDrawable)))
  /// The pill's sound wave, moved each frame, and the light round it.
  private let wave = SoundWave(
    frame: CGRect(origin: .zero, size: CGSize(width: Tokens.Wave.width, height: Tokens.Wave.height)))
  private let pillLight = PillLight(frame: .zero)
  private var renderer: OverlayRenderer?
  /// The shaders compiling at launch; also awaited by `menuBarOrb` and `orbArt`, so they are built once.
  private var rendererLoading: Task<OverlayRenderer?, Never>?
  private let clock = FrameClock()
  private var orb = OrbAnimator()
  private var edge = EdgeAnimator()
  private var stages: [StagePanel] = []
  private var island: OverlayPanel?
  /// Pointer watchers while awake: the island's panel takes clicks only with the pointer over the island or its card.
  private var pointerMonitors: [Any] = []
  /// The screen the island and the edge light are on, kept for the whole session (§5.1: don't follow the mouse).
  private(set) var activeScreenFrame: CGRect?
  /// Bumped on every wake and sleep, so an older fade's completion can't act on a newer state.
  private var generation = 0
  private var observers: [NSObjectProtocol] = []
  private var marks: [Mark] = []
  private var markSerial = 0
  /// Each fading mark's timer, by serial.
  private var fades: [Int: Task<Void, Never>] = [:]
  private var confirmPanel: ConfirmPanel?
  /// The field for typing to Sosia (plan 69), and the words left in it when it last closed.
  private var typePanel: TypePanel?
  private var typeDraft = TypePanel.Draft()
  /// The field opened, or closed without a message.
  public var onTyping: ((Bool) -> Void)?
  /// The owner sent a message: its text, and the parts pasted into it.
  public var onTyped: ((_ text: String, _ pasted: [String]) -> Void)?
  /// Each note's panel, by its mark's serial (plan 24).
  private var notePanels: [Int: NotePanel] = [:]
  /// A panel made ahead of time for the next note (plan 54).
  private var spareNote: NotePanel?
  /// The reply shown on screen, and the last message the owner closed (plan 56; `ReplyNote.swift`).
  var replyNote: ReplyNote?
  var closedReply: Int?
  /// The room found for the next reply while the model thinks.
  var replyRoom: ReplyRoom?
  /// Counts the looks for it, so an older look that ends later is dropped.
  var replyRoomLooks = 0
  /// The widgets on screen or on their way, oldest first (plan 57; `WidgetPanel.swift`).
  var widgets: [WidgetPanel] = []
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
  private var writing: WrittenNote?
  /// What `onNotesChanged` last said.
  private var shownNotes: [ShownNote] = []
  /// The transcript box under the island, made when first shown.
  private var transcriptPanel: OverlayPanel?
  private let transcriptModel = TranscriptModel()
  /// Whether the transcript box shows while awake. Off unless the owner asks for it.
  public private(set) var transcriptShown = false
  /// The target of the confirm on screen (AppKit), ringed while it waits.
  private var confirmTarget: CGRect?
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
  static let noteCap = 4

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

  /// Sets the state, and optionally the current step's label (shown instead of the state's word).
  public func setPhase(_ phase: OverlayPhase, step: String? = nil) {
    let changed = phase != model.phase || step != model.step
    let starting = phase == .working && model.phase != .working && step == nil
    model.phase = phase
    model.step = step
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
  private var keepMarksTo: CGRect?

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
  /// itself; with speech on, Sosia says the question instead. An open card that changes is armed afresh, so a
  /// click aimed at its old buttons can't press its new ones.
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
      jobs.first(where: { $0.id == open }) != openBefore || model.jobLayout.card != placeBefore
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

  private func closeJob() {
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

  // MARK: - Marks

  /// Points at an AX point. One pointer mark at a time.
  public func point(at quartz: CGPoint, label: String?) {
    guard isAwake else { return }
    marks.removeAll { $0.kind == .pointer }
    add(.pointer, MarkGeometry.dot(at: quartz, primaryHeight: primaryHeight), label: label, sticky: false)
  }

  /// Draws a box round an AX rect. It fades after 8 s unless `sticky`.
  public func highlight(_ quartz: CGRect, label: String?, sticky: Bool, tag: MarkTag? = nil) {
    guard isAwake else { return }
    add(
      .box, MarkGeometry.cocoa(quartz, primaryHeight: primaryHeight), label: label, sticky: sticky, tag: tag,
      made: "highlight")
  }

  /// Draws a shape that draws itself on, with its label written by it. It fades after 8 s unless sticky.
  public func draw(_ drawing: Drawing) {
    guard isAwake else { return }
    let h = primaryHeight
    let screen = screenFrame(near: drawing) ?? .zero
    let seed = markSerial + 1
    let strokes: [[CGPoint]]
    var labelAt: (tail: CGPoint, head: CGPoint)?
    switch drawing.shape {
    case .arrow(let head, let tail):
      let target: Drawing.Target
      switch head {
      case .point(let point): target = .point(ScreenSpace.appKit(fromAX: point, primaryHeight: h))
      case .rect(let rect): target = .rect(MarkGeometry.cocoa(rect, primaryHeight: h))
      }
      let tail = tail.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) }
      strokes = SketchGeometry.arrow(head: target, tail: tail, screen: screen, seed: seed)
      if let shaft = strokes.first, let start = shaft.first, let end = shaft.last { labelAt = (start, end) }
    case .circle(let rect):
      strokes = SketchGeometry.circle(around: MarkGeometry.cocoa(rect, primaryHeight: h), seed: seed)
    case .underline(let rect): strokes = SketchGeometry.underline(MarkGeometry.cocoa(rect, primaryHeight: h))
    case .tick(let rect): strokes = SketchGeometry.tick(in: MarkGeometry.cocoa(rect, primaryHeight: h))
    case .cross(let rect): strokes = SketchGeometry.cross(in: MarkGeometry.cocoa(rect, primaryHeight: h))
    case .line(let points):
      strokes = SketchGeometry.line(through: points.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: h) })
    }
    let sketch = Sketch(strokes: strokes, ink: drawing.ink)
    guard !sketch.bounds.isNull else { return }
    let room = MarkGeometry.haloWidth
    add(
      .sketch(sketch), sketch.bounds.insetBy(dx: -room, dy: -room), label: nil, sticky: drawing.sticky,
      tag: drawing.tag, made: drawing.made)
    guard let label = drawing.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return }
    let size = NoteLayout.size(of: label, .small)
    let frame =
      labelAt.map { NoteLayout.frame(size: size, atTail: $0.tail, head: $0.head, screen: screen) }
      ?? NoteLayout.frame(size: size, under: sketch.bounds, screen: screen)
    add(
      .note(Note(text: label, size: .small, ink: drawing.ink)), frame, label: nil, sticky: drawing.sticky,
      tag: drawing.tag, life: Self.markLife)
  }

  /// Writes text on the screen. It fades after 15 s unless sticky. Returns the size its words were made when the
  /// size asked for didn't fit on the screen (plan 27).
  @discardableResult
  public func write(_ writing: Writing) -> CGFloat? {
    guard isAwake else { return nil }
    let text = writing.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    let h = primaryHeight
    var written = Note(text: text, size: writing.size, ink: writing.ink, style: writing.style)
    // The screen it goes on: its words wrap within it, however big the owner asked for them (plan 27).
    let spot: CGPoint
    switch writing.place {
    case .at(let point): spot = ScreenSpace.appKit(fromAX: point, primaryHeight: h)
    case .beside(let rect), .centred(let rect):
      let target = MarkGeometry.cocoa(rect, primaryHeight: h)
      spot = CGPoint(x: target.midX, y: target.midY)
    }
    let screen = screenFrame(containing: spot)
    let room = screen.insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap).size
    written = NoteLayout.fitted(written, in: room)
    let size = NoteLayout.size(of: written, within: room.width)
    let frame: CGRect
    switch writing.place {
    case .at:
      frame = NoteLayout.frame(size: size, at: spot, screen: screen)
    case .beside(let rect):
      frame = NoteLayout.frame(size: size, beside: MarkGeometry.cocoa(rect, primaryHeight: h), screen: screen)
    case .centred(let rect):
      frame = NoteLayout.frame(size: size, centredIn: MarkGeometry.cocoa(rect, primaryHeight: h), screen: screen)
    }
    add(
      .note(written), frame, label: nil, sticky: writing.sticky,
      tag: writing.tag, made: "writing", life: Self.noteLife)
    return written.shrunk
  }

  /// Puts a note beside its anchor, or in the emptiest spot near the island (plan 24). It never covers the anchor,
  /// the island, the transcript box, the confirm row or another note. Returns where it went, or nil when asleep or
  /// the text is empty. At most four notes show: a fifth replaces the oldest.
  @discardableResult
  public func note(_ request: NoteRequest) -> NotePlaced? {
    let text = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard isAwake, !text.isEmpty else { return nil }
    makeRoomForNote()
    let asked = Self.note(request, text: text)
    // The owner's size, unless it won't fit on the screen (plan 27).
    let room = noteRoom(anchor: request.anchor, display: request.display)
    var note = NoteMetrics.fitted(asked, in: room.visible.size)
    let spot = placeNote(
      size: NoteMetrics.size(of: note, within: NoteMetrics.textRoom(room.visible.size)), anchor: request.anchor,
      line: note.line, display: request.display, busy: request.busy)
    note.tone = spot.tone
    add(
      .screenNote(note),
      MarkGeometry.cocoa(spot.frame, primaryHeight: primaryHeight), label: nil, sticky: request.sticky,
      tag: request.tag, made: "note", life: NoteMetrics.life(of: text))
    return NotePlaced(
      frame: spot.frame, besideAnchor: spot.besideAnchor,
      shrunkTo: note.shrunk,
      contrast: note.look(auto: tone(of: note)).contrast)
  }

  /// At most four notes show: the oldest goes for a new one.
  private func makeRoomForNote() {
    let notes = screenNotes.sorted { $0.serial < $1.serial }
    for old in notes.prefix(max(0, notes.count - Self.noteCap + 1)) { dropMark(old.serial) }
  }

  private static func note(_ request: NoteRequest, text: String) -> ScreenNote {
    ScreenNote(
      text: text, tone: nil, anchor: request.anchor, size: request.size, line: request.line, fill: request.fill,
      ink: request.ink, style: request.style)
  }

  // MARK: - A note being written

  /// A note whose words are still coming (plan 54).
  private struct WrittenNote {
    let request: NoteRequest
    /// The room found for it, Quartz points: the card grows down from its top left.
    var spot: NotePlacer.Spot
    /// Its mark, once its first word is in.
    var serial: Int?
  }

  /// Finds a place for a note before its words are known: room for a likely one. Nothing shows until its first word.
  /// Returns false when asleep.
  @discardableResult
  public func startNote(_ request: NoteRequest) -> Bool {
    guard isAwake else { return false }
    if let open = writing { endNote(open.request.tag.id) }
    let room = noteRoom(anchor: request.anchor, display: request.display)
    let size = NoteMetrics.likely(
      Self.note(request, text: ""), within: NoteMetrics.textRoom(room.visible.size))
    let spot = placeNote(
      size: size, anchor: request.anchor, line: request.line, display: request.display, busy: request.busy)
    writing = WrittenNote(request: request, spot: spot)
    return true
  }

  /// The words of the note with this id so far. Whole words show; the last may still be half one.
  public func writeNote(_ id: Int, _ text: String) {
    guard isAwake, writing?.request.tag.id == id else { return }
    setWriting(NoteText.whole(String(text.prefix(ScreenNote.limit))))
  }

  /// The note's words are all in. Returns false when there is no such note, as when it was cleared or never had words.
  @discardableResult
  public func endNote(_ id: Int, _ text: String? = nil) -> Bool {
    guard writing?.request.tag.id == id else { return false }
    if let text { setWriting(String(text.prefix(ScreenNote.limit))) }
    let serial = writing?.serial
    if let spot = writing?.spot { settle(serial, in: spot) }
    writing = nil
    guard let mark = marks.first(where: { $0.serial == serial }) else { return false }
    drawMarks()
    if !mark.sticky { fade(mark.serial, after: Self.life(of: mark)) }
    if case .screenNote(let note) = mark.kind { announce("Note: \(NoteText.spoken(note.text))") }
    return true
  }

  /// The reply was cut: a note still being written goes at once.
  public func cutNote(_ id: Int) {
    guard let open = writing, open.request.tag.id == id else { return }
    writing = nil
    guard let serial = open.serial else { return }
    dropMark(serial)
    drawMarks()
  }

  /// A finished callout smaller than the room found for it goes to the side of that room by its control.
  private func settle(_ serial: Int?, in spot: NotePlacer.Spot) {
    guard spot.besideAnchor, let index = marks.firstIndex(where: { $0.serial == serial }),
      case .screenNote(let note) = marks[index].kind, let anchor = note.anchor
    else { return }
    let rect = NotePlacer.settled(marks[index].rect.size, in: spot.frame, by: anchor)
    marks[index].rect = MarkGeometry.cocoa(rect, primaryHeight: primaryHeight)
  }

  /// Puts the words on the card, and moves it if it outgrew its room and would cover something.
  private func setWriting(_ text: String) {
    guard var open = writing, !NoteText.paragraphs(text).isEmpty else { return }
    let room = noteRoom(anchor: open.request.anchor, display: open.request.display)
    let width = NoteMetrics.textRoom(room.visible.size)
    var note = NoteMetrics.fitted(Self.note(open.request, text: text), in: room.visible.size)
    let size = NoteMetrics.size(of: note, within: width)
    // Its display may have gone before its first word.
    if !NotePlacer.holds(open.spot.frame, size) || !room.visible.intersects(open.spot.frame) {
      let more = NoteMetrics.grown(size, from: open.spot.frame.size, font: NoteMetrics.font(of: note))
      let now = MarkGeometry.cocoa(open.spot.frame, primaryHeight: primaryHeight)
      let again = placeNote(
        size: more, anchor: open.request.anchor, line: note.line, display: open.request.display,
        busy: open.request.busy, stay: (open.serial, now))
      open.spot = NotePlacer.Spot(
        frame: again.frame, besideAnchor: again.besideAnchor,
        // It keeps its colour while it is written, wherever it goes.
        tone: open.serial == nil ? again.tone : open.spot.tone)
    }
    note.tone = open.spot.tone
    let rect = MarkGeometry.cocoa(CGRect(origin: open.spot.frame.origin, size: size), primaryHeight: primaryHeight)
    if let serial = open.serial {
      // Cleared or replaced while it was being written: it stays gone.
      guard let index = marks.firstIndex(where: { $0.serial == serial }) else {
        writing = nil
        return
      }
      marks[index].kind = .screenNote(note)
      marks[index].rect = rect
      writing = open
      drawMarks()
    } else {
      makeRoomForNote()
      open.serial = markSerial + 1
      writing = open
      // It fades, if it does, once it is finished.
      add(.screenNote(note), rect, label: nil, sticky: true, tag: open.request.tag, made: "note")
      if !open.request.sticky, let index = marks.firstIndex(where: { $0.serial == open.serial }) {
        marks[index].sticky = false
      }
    }
  }

  /// The screen a note will go on (AppKit) and its room there (Quartz points): the visible frame, less a small
  /// margin. On its anchor's screen, else the display asked for, else the active one.
  func noteRoom(anchor: CGRect?, display: CGRect?) -> (screen: CGRect, visible: CGRect) {
    let h = primaryHeight
    let centre = (anchor ?? display).map {
      ScreenSpace.appKit(fromAX: CGPoint(x: $0.midX, y: $0.midY), primaryHeight: h)
    }
    let screenFrame = centre.map { screenFrame(containing: $0) } ?? activeScreenFrame ?? .zero
    let screen = NSScreen.screens.first { $0.frame == screenFrame }
    let visible = ScreenSpace.ax(
      fromAppKit: (screen?.visibleFrame ?? screenFrame).insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap),
      primaryHeight: h)
    return (screenFrame, visible)
  }

  /// Where a note of `size` goes, Quartz points: on its anchor's screen, else the display asked for, else the active
  /// one; clear of its anchor, the island, the transcript box, the confirm row and its target, and the other notes.
  /// `stay` is where a rewritten note is now, AppKit points; that note is left out of the others. `forReply`: it is
  /// the reply's own note, which also keeps off what the notes and highlights are about.
  func placeNote(
    size: CGSize, anchor: CGRect?, line: Bool = false, display: CGRect?, busy: BusyMap?,
    stay: (serial: Int?, rect: CGRect)? = nil, leaving serial: Int? = nil, forReply: Bool = false,
    leavingWidget: Int? = nil
  ) -> NotePlacer.Spot {
    let h = primaryHeight
    let (screenFrame, visible) = noteRoom(anchor: anchor, display: display)
    var keepOut: [CGRect] = screenNotes.filter { $0.serial != stay?.serial && $0.serial != serial }.map { mark in
      // A note being written holds the room found for it.
      guard let open = writing, open.serial == mark.serial else { return mark.rect }
      return MarkGeometry.cocoa(open.spot.frame, primaryHeight: primaryHeight)
    }
    if forReply {
      keepOut += marks.compactMap { mark in
        if case .screenNote(let note) = mark.kind {
          return note.anchor.map { MarkGeometry.cocoa($0, primaryHeight: h) }
        }
        return mark.rect
      }
    } else if let reply = replyNote?.frame(primaryHeight: h) {
      keepOut.append(MarkGeometry.cocoa(reply, primaryHeight: h))
    }
    keepOut += widgets.filter { $0.id != leavingWidget }.compactMap(\.box)
    var home = CGPoint(x: visible.midX, y: visible.minY)
    if let active = activeScreen {
      // The whole island and its card, orb included, though only the pill and the card take clicks.
      let group = islandFrame(on: active)
      keepOut.append(group)
      if active.frame == screenFrame {
        home = ScreenSpace.ax(fromAppKit: CGPoint(x: group.midX, y: group.minY - 12), primaryHeight: h)
      }
    }
    if transcriptShown, let panel = transcriptPanel, panel.isVisible { keepOut.append(panel.frame) }
    if let panel = confirmPanel { keepOut.append(panel.frame) }
    if let confirmTarget { keepOut.append(confirmTarget) }
    return NotePlacer.place(
      size: size, anchor: anchor, line: line, home: home, visible: visible,
      keepOut: keepOut.map { ScreenSpace.ax(fromAppKit: $0, primaryHeight: h) }, busy: busy,
      stay: stay.map { ScreenSpace.ax(fromAppKit: $0.rect, primaryHeight: h) })
  }

  private var screenNotes: [Mark] { marks.filter(\.isScreenNote) }
  /// Marks Sosia just changed, with the timer that takes their frame away (plan 25).
  /// The dashed frames' timers, and whether each frame shows yet (plan 25).
  private var frameTimers: [Int: (task: Task<Void, Never>, shown: Bool)] = [:]

  /// The frame of the screen an AppKit point is on, else the active screen's.
  private func screenFrame(containing point: CGPoint) -> CGRect {
    // Inclusive of the top and right edges: a point at a screen's top (AX y = 0) belongs to it.
    let within = { (frame: CGRect) in
      point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }
    return NSScreen.screens.first { within($0.frame) }?.frame ?? activeScreenFrame ?? .zero
  }

  /// The screen a drawing is mostly on: the one holding its first point.
  private func screenFrame(near drawing: Drawing) -> CGRect? {
    let first: CGPoint
    switch drawing.shape {
    case .arrow(.point(let point), _): first = point
    case .arrow(.rect(let rect), _), .circle(let rect), .underline(let rect), .tick(let rect), .cross(let rect):
      first = CGPoint(x: rect.midX, y: rect.midY)
    case .line(let points):
      guard let point = points.first else { return nil }
      first = point
    }
    return screenFrame(containing: ScreenSpace.appKit(fromAX: first, primaryHeight: primaryHeight))
  }

  public func clearMarks() {
    marks = []
    writing = nil
    fades.values.forEach { $0.cancel() }
    fades = [:]
    frameTimers.values.forEach { $0.task.cancel() }
    frameTimers = [:]
    drawMarks()
  }

  /// Changes marks the tools made, by id or name, all or nothing (plan 14). Only what is named changes; the rest
  /// stays as it is. `busy` are maps of the screens notes may be moved onto, for placing them in quiet space.
  public func changeMarks(_ changes: [MarkChange], busy: [BusyMap] = []) -> MarkReport {
    let outcome = MarkEditor.apply(
      changes, to: marks, screens: NSScreen.screens.map(\.frame), visible: NSScreen.screens.map(\.visibleFrame),
      primaryHeight: primaryHeight,
      keepTo: keepMarksTo.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: primaryHeight) })
    guard outcome.report.missing.isEmpty else { return outcome.report }
    let left = Set(outcome.marks.map(\.serial))
    for (serial, timer) in fades where !left.contains(serial) {
      timer.cancel()
      fades[serial] = nil
    }
    for (serial, timer) in frameTimers where !left.contains(serial) {
      timer.task.cancel()
      frameTimers[serial] = nil
    }
    marks = outcome.marks
    var report = outcome.report
    let crowded = replaceRewrittenNotes(outcome.touched, retargeted: Set(outcome.retargeted), busy: busy)
    report.notes += crowded.map { "\(MarkTag.word($0)) found no room near its new target; it has a long line to it" }
    outcome.reshaped.forEach(showFrame)
    drawMarks()
    // A changed mark that fades gets its full time again, so the change is seen; a pinned one stops fading.
    for serial in outcome.touched {
      guard let mark = marks.first(where: { $0.serial == serial }) else { continue }
      if mark.sticky {
        fades.removeValue(forKey: serial)?.cancel()
      } else {
        fade(serial, after: Self.life(of: mark))
      }
    }
    return report
  }

  /// A rewritten note grew or shrank from its top-left: it stays there if that is still clear of its anchor and of
  /// Sosia's own things, else it is placed again. A note with a new target is placed again near it (plan 25).
  /// Returns the ids of moved notes that found no room near their new target.
  private func replaceRewrittenNotes(_ touched: [Int], retargeted: Set<Int>, busy: [BusyMap]) -> [Int] {
    var crowded: [Int] = []
    for index in marks.indices where touched.contains(marks[index].serial) {
      guard case .screenNote(var note) = marks[index].kind else { continue }
      let serial = marks[index].serial
      let rect = marks[index].rect
      let moving = retargeted.contains(serial)
      // A moved note looks for quiet space by its new target, and takes the tone of what is behind it there.
      let map = note.anchor.flatMap { anchor in
        busy.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
      }
      let spot = placeNote(
        size: rect.size, anchor: note.anchor, line: note.line,
        display: ScreenSpace.ax(fromAppKit: rect, primaryHeight: primaryHeight), busy: moving ? map : nil,
        stay: moving ? nil : (serial, rect), leaving: serial)
      marks[index].rect = MarkGeometry.cocoa(spot.frame, primaryHeight: primaryHeight)
      if moving, let tone = spot.tone {
        note.tone = tone
        marks[index].kind = .screenNote(note)
      }
      if moving, !spot.besideAnchor, let id = marks[index].tag?.id { crowded.append(id) }
    }
    return crowded
  }

  /// Shows the dashed frame round a mark Sosia just moved, resized or rewrote, once it has glided there, for 900 ms
  /// (plan 25). The frame shows while its entry holds `true`.
  private func showFrame(_ serial: Int) {
    frameTimers[serial]?.task.cancel()
    let glide = model.display.reduceMotion ? Duration.zero : .seconds(Tokens.Time.glide)
    let task = Task { [weak self] in
      guard (try? await Task.sleep(for: glide)) != nil, let self else { return }
      self.frameTimers[serial]?.shown = true
      self.drawMarks()
      guard (try? await Task.sleep(for: Tokens.Callout.frameShown)) != nil else { return }
      self.frameTimers[serial] = nil
      self.drawMarks()
    }
    frameTimers[serial] = (task, false)
  }

  /// How long a mark stays when it isn't sticky: words longer, for reading.
  private static func life(of mark: Mark) -> Duration {
    if case .screenNote(let note) = mark.kind { return NoteMetrics.life(of: note.text) }
    return mark.made == "writing" ? noteLife : markLife
  }

  var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

  private func add(
    _ kind: Mark.Kind, _ rect: CGRect, label: String?, sticky: Bool, tag: MarkTag? = nil, made: String? = nil,
    life: Duration = markLife
  ) {
    markSerial += 1
    let serial = markSerial
    marks.append(Mark(serial: serial, kind: kind, rect: rect, label: label, sticky: sticky, tag: tag, made: made))
    drawMarks()
    if !sticky { fade(serial, after: life) }
  }

  /// Removes the mark after `life`. A mark has one timer: a new one replaces the old.
  private func fade(_ serial: Int, after life: Duration) {
    fades[serial]?.cancel()
    fades[serial] = Task { [weak self] in
      guard (try? await Task.sleep(for: life)) != nil else { return }
      self?.removeMark(serial)
    }
  }

  private func removeMark(_ serial: Int) {
    fades[serial] = nil
    let before = marks.count
    marks.removeAll { $0.serial == serial && !$0.sticky }
    if marks.count != before { drawMarks() }
  }

  /// Takes a mark away, sticky or not, without drawing.
  private func dropMark(_ serial: Int) {
    marks.removeAll { $0.serial == serial }
    fades.removeValue(forKey: serial)?.cancel()
  }

  /// The owner's click on a note's close button.
  private func closeNote(_ serial: Int) {
    guard let mark = marks.first(where: { $0.serial == serial }) else { return }
    dropMark(serial)
    drawMarks()
    if let id = mark.tag?.id { onNoteClosed?(id) }
  }

  private func drawMarks() {
    syncNotes()
    let staged = marks.filter { !$0.isScreenNote }
    // Callouts' lines, note to target, and the frames round marks just changed: AppKit points.
    let callouts: [(serial: Int, note: CGRect, target: CGRect, look: NoteLook)] = screenNotes.compactMap { mark in
      guard case .screenNote(let note) = mark.kind, note.line, let anchor = note.anchor else { return nil }
      return (
        // From the card as it is now, which may still be growing.
        mark.serial, notePanels[mark.serial]?.box ?? mark.rect,
        MarkGeometry.cocoa(anchor, primaryHeight: primaryHeight),
        note.look(auto: tone(of: note))
      )
    }
    let changed = marks.filter { frameTimers[$0.serial]?.shown == true }
    for stage in stages {
      let view = stage.view.marks
      view.reduceMotion = model.display.reduceMotion
      view.show(MarkGeometry.local(staged, on: stage.frame))
      let (dx, dy) = (-stage.frame.minX, -stage.frame.minY)
      var lines: [Int: CalloutLine.Drawn] = [:]
      for callout in callouts where stage.frame.intersects(callout.note.union(callout.target)) {
        let path = CalloutLine.path(
          from: callout.note.offsetBy(dx: dx, dy: dy), to: callout.target.offsetBy(dx: dx, dy: dy))
        if let path { lines[callout.serial] = CalloutLine.Drawn(path: path, look: callout.look) }
      }
      view.showLines(lines)
      var frames: [Int: CGRect] = [:]
      for mark in changed where mark.rect.intersects(stage.frame) {
        frames[mark.serial] = mark.rect.offsetBy(dx: dx, dy: dy)
      }
      view.showFrames(frames)
    }
  }

  /// A note's tone: from the screen behind it, or the theme's when Sosia couldn't see the screen.
  func tone(of note: ScreenNote) -> NoteTone { note.tone ?? (model.theme.isNight ? .dark : .light) }

  /// Keeps one panel per note mark: new notes write themselves, changed ones follow, gone ones fade out.
  private func syncNotes() {
    let notes = screenNotes
    let keep = Set(notes.map(\.serial))
    for (serial, panel) in notePanels where !keep.contains(serial) {
      panel.close()
      notePanels[serial] = nil
    }
    var shown: [ShownNote] = []
    for mark in notes {
      guard case .screenNote(let note) = mark.kind else { continue }
      let serial = mark.serial
      let panel: NotePanel
      if let old = notePanels[serial] {
        panel = old
      } else {
        panel = takeSpareNote { [weak self] in self?.closeNote(serial) }
        notePanels[serial] = panel
      }
      let isOpen = writing?.serial == serial
      let centre = CGPoint(x: mark.rect.midX, y: mark.rect.midY)
      let room = noteRoom(
        anchor: nil,
        display: ScreenSpace.ax(
          fromAppKit: CGRect(origin: centre, size: .zero), primaryHeight: primaryHeight))
      panel.show(
        NoteCard.Content(
          note: note, look: note.look(auto: tone(of: note)), room: NoteMetrics.textRoom(room.visible.size),
          isOpen: isOpen, theme: noteTheme, display: model.display),
        at: CGPoint(x: mark.rect.minX, y: mark.rect.maxY), size: mark.rect.size, on: room.screen)
      // The model hears of a note once it is finished.
      if isOpen { continue }
      if let tag = mark.tag {
        let frame = ScreenSpace.ax(fromAppKit: mark.rect, primaryHeight: primaryHeight)
        shown.append(ShownNote(id: tag.id, name: tag.name, text: note.text, frame: frame, style: mark.styleSummary))
      }
    }
    if shown != shownNotes {
      shownNotes = shown
      onNotesChanged?(shown)
    }
    pace()
    if isAwake { pointerMoved() }
  }

  /// The colours of a note's light, the pill's and the spark: the orb's by day, as they are drawn over the screen.
  var noteTheme: Theme { Theme.day.tinted(orbColour) }

  /// The panel made ahead of time, or a new one.
  func takeSpareNote(onClose: @escaping () -> Void) -> NotePanel {
    let panel = spareNote ?? NotePanel()
    spareNote = nil
    panel.card.close.onClose = onClose
    readySpareNote()
    return panel
  }

  /// Makes the next note's panel once this one is up.
  private func readySpareNote() {
    Task { [weak self] in
      guard let self, self.isAwake, self.spareNote == nil else { return }
      let spare = NotePanel()
      spare.standBy()
      self.spareNote = spare
    }
  }

  /// Moves the notes still writing themselves on by a frame. A callout's line follows its card.
  private func stepNotes(dt: Double) {
    var grew = false
    var finished = false
    for (serial, panel) in notePanels where !panel.card.isDone {
      if panel.card.step(dt: dt), marks.contains(where: { $0.serial == serial && $0.isCallout }) { grew = true }
      finished = finished || panel.card.isDone
    }
    if let card = replyNote?.panel?.card, !card.isDone {
      card.step(dt: dt)
      finished = finished || card.isDone
    }
    if grew { drawMarks() }
    if finished {
      pace()
      // The pointer may already be over it: from now it takes clicks.
      if isAwake { pointerMoved() }
    }
  }

  /// Every note on screen, the reply's among them.
  private var openPanels: [NotePanel] { notePanels.values + [replyNote?.panel].compactMap { $0 } }

  /// The frame clock's speed: full while anything moves quickly.
  func pace() {
    clock.slow = (model.phase == .waiting || model.dozing) && openPanels.allSatisfy(\.card.isDone)
  }

  // MARK: - Confirm

  /// Shows the question in the island's ask row and in a tag beside the target, rings the target, dims the edge
  /// light, and takes Return or Esc (§6.5). `answer` is called once, with true only for the user's own Return or
  /// click. Asleep, it answers no at once.
  public func showConfirm(_ card: ConfirmCard, answer: @escaping (Bool) -> Void) {
    // While the owner types to Sosia, a question doesn't take the keyboard: the Return that sends their words must never
    // answer it. A click can, and it takes the keyboard once Return or Esc closes the field (SPEC §11).
    presentConfirm(card, takesKeys: typePanel == nil, answer: answer)
  }

  // MARK: - Typing (plan 69)

  /// Opens the field under the island, or closes it. Not while a question waits for Return.
  public func toggleTyping() {
    if let panel = typePanel {
      panel.end()
      return
    }
    guard isAwake, confirmPanel == nil, let screen = activeScreen ?? NSScreen.screens.first else { return }
    layoutIsland()
    let island = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    var top = CGPoint(x: island.midX, y: island.minY + IslandView.margin.bottom - 10)
    if transcriptShown, let transcript = transcriptPanel?.frame {
      top.y = min(top.y, transcript.minY + TranscriptView.margin.bottom - 10)
    }
    let half = TypePanel.width / 2 + 8
    top.x = min(max(top.x, screen.visibleFrame.minX + half), screen.visibleFrame.maxX - half)
    let panel = TypePanel(top: top, visible: screen.visibleFrame, draft: typeDraft, theme: model.theme)
    panel.onSend = { [weak self] text, pasted in
      self?.typeDraft = TypePanel.Draft()
      self?.closeTyping(byKey: true)
      self?.onTyped?(text, pasted)
    }
    panel.onClose = { [weak self] draft, byKey in
      self?.typeDraft = draft
      self?.closeTyping(byKey: byKey)
      self?.onTyping?(false)
    }
    typePanel = panel
    typingTouch.set(true)
    onTyping?(true)
    panel.orderFrontRegardless()
    panel.makeKey()
  }

  /// Closed with a key, the keyboard goes to a question that came meanwhile, which then waits afresh. A click elsewhere is
  /// a no to it, as it is without the field: the owner has moved on.
  private func closeTyping(byKey: Bool) {
    guard let panel = typePanel else { return }
    typePanel = nil
    typingTouch.set(false)
    panel.orderOut(nil)
    if byKey { confirmPanel?.takeKeys() } else { confirmPanel?.dismiss() }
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
    // One that can't be read whole can't be approved.
    guard ConfirmPanel.size(for: card).height <= screen.visibleFrame.height - 16 else {
      answer(false)
      return
    }
    model.ask = card
    layoutIsland()
    let islandFrame = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    // With no target, the card goes under the island, or under the transcript box when it shows.
    var fallback = CGPoint(x: islandFrame.midX, y: islandFrame.minY + IslandView.margin.bottom)
    if transcriptShown, let transcript = transcriptPanel?.frame {
      fallback.y = min(fallback.y, transcript.minY + TranscriptView.margin.bottom)
    }
    // Never over the field the owner is typing in, however tall it grows.
    if let field = typePanel?.frame { fallback.y = min(fallback.y, field.maxY - TypePanel.tallest) }
    let panel = ConfirmPanel(card: card, theme: model.theme, takesKeys: takesKeys)
    panel.setFrame(
      ConfirmPanel.frame(
        near: target, size: ConfirmPanel.size(for: card), screen: screen.frame, visible: screen.visibleFrame,
        fallback: fallback),
      display: false)
    panel.onAnswer = { [weak self] yes in
      self?.hideConfirm()
      // They answered with a click while typing to Sosia: the step waits for the field, so it goes, its words kept.
      if yes { self?.typePanel?.end() }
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
    if isAwake { edge.fade(to: model.dozing ? 0 : 1, now: CACurrentMediaTime()) }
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

  private var activeScreen: NSScreen? { NSScreen.screens.first { $0.frame == activeScreenFrame } }
  var activeStage: StagePanel? { stages.first { $0.frame == activeScreenFrame } }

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
  private func islandFrame(on screen: NSScreen) -> CGRect {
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
      || widgets.contains { !$0.panel.ignoresMouseEvents }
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
