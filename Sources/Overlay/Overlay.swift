import AppKit
import SwiftUI
import os

/// The overlay other modules drive (docs/research/edge-look.md §8.3, plan 01's subset). It shows what it is
/// told and holds no business logic.
public final class Overlay {
  /// Called when the user presses Stop on the island.
  public var onStop: (() -> Void)?

  public private(set) var isAwake = false
  public var phase: OverlayPhase { model.phase }

  /// The island's size in plan 01, and with a caption under it (plan 05).
  static let islandSize = CGSize(width: 280, height: 40)
  static let captionedSize = CGSize(width: 360, height: 84)
  static let fadeIn = 0.18
  static let fadeOut = 0.24
  static let log = Logger(subsystem: "app.sosia", category: "overlay")

  private let model = IslandModel()
  private var stages: [StagePanel] = []
  private var island: OverlayPanel?
  /// The screen the island is on, kept for the whole session (edge-look.md §5.1: don't follow the mouse).
  private var islandScreenFrame: CGRect?
  /// Bumped on every wake and sleep, so an older fade's completion can't act on a newer state.
  private var generation = 0
  private var screenObserver: NSObjectProtocol?
  private var marks: [Mark] = []
  private var markSerial = 0
  private var confirmPanel: ConfirmPanel?
  /// The box round the target of the confirm on screen.
  private var confirmMark: Int?
  /// How long a mark stays unless it is sticky (research §9).
  static let markLife: Duration = .seconds(8)

  public init() {
    model.onStop = { [weak self] in self?.onStop?() }
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
      MainActor.assumeIsolated { self?.screensChanged() }
    }
  }

  private var allPanels: [OverlayPanel] { stages.map(\.panel) + [island].compactMap { $0 } }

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
    buildStages()
    placeIsland(on: target)
    setPhase(.listening)
    for panel in allPanels {
      panel.orderFrontRegardless()
      fade(panel, to: 1, duration: Self.fadeIn)
    }
    return true
  }

  /// Hides the overlay.
  public func sleep() {
    isAwake = false
    generation += 1
    let current = generation
    hideConfirm()
    clearMarks()
    setPhase(.idle)
    setCaption(nil)
    for panel in allPanels {
      fade(panel, to: 0, duration: Self.fadeOut) { [weak panel, weak self] in
        guard let self, self.generation == current else { return }
        panel?.orderOut(nil)
      }
    }
  }

  /// Sets the state, and optionally the current step's label (shown instead of the state word).
  public func setPhase(_ phase: OverlayPhase, step: String? = nil) {
    model.phase = phase
    model.step = step
  }

  /// Shows a line or two of words under the state: what the user is saying, then Sosia's reply, or a notice. Nil
  /// hides it.
  public func setCaption(_ text: String?) {
    let caption = text.flatMap { $0.isEmpty ? nil : $0 }
    guard caption != model.caption else { return }
    let resize = (caption == nil) != (model.caption == nil)
    model.caption = caption
    guard resize, let screen = islandScreen else { return }
    placeIsland(on: screen)
  }

  // MARK: - Marks

  /// Points at a Quartz point (origin top left of the primary screen). One pointer at a time.
  public func point(at quartz: CGPoint, label: String?) {
    guard isAwake else { return }
    marks.removeAll { $0.kind == .pointer }
    _ = add(.pointer, MarkGeometry.dot(at: quartz, primaryHeight: primaryHeight), label: label, sticky: false)
  }

  /// Draws a box round a Quartz rect. It fades after 8 s unless `sticky`.
  public func highlight(_ quartz: CGRect, label: String?, sticky: Bool) {
    guard isAwake else { return }
    _ = add(.box, MarkGeometry.cocoa(quartz, primaryHeight: primaryHeight), label: label, sticky: sticky)
  }

  public func clearMarks() {
    marks = []
    confirmMark = nil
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
    for stage in stages {
      (stage.panel.contentView as? StageView)?.marks.show(MarkGeometry.local(marks, on: stage.screenFrame))
    }
  }

  // MARK: - Confirm

  /// Shows the confirm row beside the target and takes Return or Esc (research §7.3). `answer` is called once,
  /// with true only for the user's own Return or click on the button. Asleep, it answers no at once.
  public func showConfirm(_ card: ConfirmCard, answer: @escaping (Bool) -> Void) {
    hideConfirm()
    guard isAwake else {
      answer(false)
      return
    }
    let target = card.frame.map { MarkGeometry.cocoa($0, primaryHeight: primaryHeight) }
    let screens = NSScreen.screens
    let screen =
      target.flatMap { rect in screens.first { $0.frame.intersects(rect) } } ?? islandScreen ?? screens.first
    guard let screen else {
      answer(false)
      return
    }
    let islandFrame = island?.frame ?? CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 0, height: 0)
    let panel = ConfirmPanel(card: card)
    panel.setFrame(
      ConfirmPanel.frame(
        near: target, screen: screen.frame, visible: screen.visibleFrame,
        fallback: CGPoint(x: islandFrame.midX, y: islandFrame.minY)),
      display: false)
    panel.onAnswer = { [weak self] yes in
      self?.hideConfirm()
      answer(yes)
    }
    confirmPanel = panel
    if let target { confirmMark = add(.box, target, label: nil, sticky: true) }
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    panel.makeKey()
  }

  /// Takes the confirm row away and gives the keyboard back.
  public func hideConfirm() {
    guard let panel = confirmPanel else { return }
    confirmPanel = nil
    panel.onAnswer = nil
    panel.orderOut(nil)
    if let confirmMark {
      self.confirmMark = nil
      removeMark(confirmMark)
    }
  }

  // MARK: - Panels

  private struct StagePanel {
    let panel: OverlayPanel
    let screenFrame: CGRect
  }

  private func buildStages() {
    let frames = NSScreen.screens.map(\.frame)
    if stages.map(\.screenFrame) == frames { return }
    stages.forEach { $0.panel.orderOut(nil) }
    stages = frames.map { frame in
      let panel = OverlayPanel(frame: frame, interactive: false)
      panel.contentView = StageView(frame: CGRect(origin: .zero, size: frame.size))
      return StagePanel(panel: panel, screenFrame: frame)
    }
    drawMarks()
  }

  /// The screen the island is on, if it is still connected.
  private var islandScreen: NSScreen? { NSScreen.screens.first { $0.frame == islandScreenFrame } }

  private func placeIsland(on screen: NSScreen) {
    islandScreenFrame = screen.frame
    let frame = IslandPlacement.frame(
      screenFrame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
      menuBarThickness: NSStatusBar.system.thickness, size: model.caption == nil ? Self.islandSize : Self.captionedSize)
    if let island {
      island.setFrame(frame, display: true)
      return
    }
    let panel = OverlayPanel(frame: frame, interactive: true)
    panel.contentView = FirstMouseHostingView(rootView: IslandView(model: model))
    island = panel
  }

  private func screensChanged() {
    guard isAwake else {
      stages.forEach { $0.panel.orderOut(nil) }
      stages = []
      return
    }
    buildStages()
    // Stay on the island's screen if it is still there (matched by its old frame, then by any screen at the
    // same origin); otherwise move to the screen under the mouse.
    let screens = NSScreen.screens
    let same =
      screens.first { $0.frame == islandScreenFrame }
      ?? screens.first { $0.frame.origin == islandScreenFrame?.origin }
    if let screen = same ?? Self.screenUnderMouse() { placeIsland(on: screen) }
    for panel in allPanels {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
    }
  }

  private func fade(
    _ panel: NSPanel, to alpha: CGFloat, duration: Double, completion: (@MainActor () -> Void)? = nil
  ) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      panel.animator().alphaValue = alpha
    } completionHandler: {
      // Safe: AppKit runs animation-group completion handlers on the main thread.
      MainActor.assumeIsolated { completion?() }
    }
  }

  static func screenUnderMouse() -> NSScreen? {
    let screens = NSScreen.screens
    guard let index = IslandPlacement.screenIndex(containing: NSEvent.mouseLocation, frames: screens.map(\.frame))
    else { return nil }
    return screens[index]
  }
}
