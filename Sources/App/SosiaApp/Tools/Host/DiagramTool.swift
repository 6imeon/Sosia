import AXKit
import AppKit
import Brain
import CoreGraphics
import Eyes
import Hands
import Overlay
import Safety

/// Diagrams, on a whiteboard or on the overlay (plans 20 and 21).
nonisolated extension SosiaToolHost {
  /// Draws or changes a diagram, box by box and by name (plan 20): in the whiteboard app in front when Sosia knows
  /// how to draw in it, else on the overlay over whatever is in front.
  func diagram(_ args: ToolArgs) async throws -> ToolResult {
    let because = try args.because()
    let request = try DiagramRequest(args)
    let say = try args.say()
    if task == nil, parts.present?.isOn == true { return try await diagramForRoom(request, say) }
    let isThere = await boardLoads()
    if let untold = await tell(say) { return untold }
    let app = try? frontApp()
    var snapshot: UISnapshot?
    if AXIsProcessTrusted(), let app { snapshot = try? await look(app) }
    do {
      if isThere, let app, let snapshot, var driver = Whiteboards.driver(for: Whiteboards.window(in: snapshot)) {
        driver.zoom = await zoom(in: snapshot, driver)
        switch try await whiteboardStep(request, because, in: app, snapshot, driver, try await readyHands()) {
        case .step(let step): return withNotes(await perform(step, approved: false))
        case .nothingToDo(let words): return withNotes(.text("ok: " + words))
        }
      }
      return withNotes(try await drawOnOverlay(request, on: try snapshot?.display ?? display(0)))
    } catch {
      return withNotes(.error(Failure.words(error)))
    }
  }

  /// While Sosia presents: on the presentation's own board, never in an app, whatever is in front (plan 113). One that is no
  /// longer on the screen isn't gone on with: the next question has a drawing of its own.
  private func diagramForRoom(_ request: DiagramRequest, _ say: String?) async throws -> ToolResult {
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    let before = await parts.showWays.isDrawn() ? state.withLock { $0.shownDiagram } : nil
    let after: DiagramBoard
    do {
      after =
        try DiagramPlanner.apply(
          DiagramShowing.placed(request), on: before ?? DiagramBoard(), area: DiagramShowing.area,
          in: DiagramShowing.whereDrawn
        ).last?.board ?? before ?? DiagramBoard()
    } catch { throw Failure(error.words) }
    // As its sentence begins.
    if let untold = await tell(say) { return untold }
    guard await parts.showWays.draw(DiagramShowing.board(after)) else {
      return .notDone("not_shown: the script is running, so nothing was drawn")
    }
    state.withLock { $0.shownDiagram = after }
    return .text("ok: " + after.render(in: DiagramShowing.whereDrawn))
  }

  /// What a diagram call comes to in a whiteboard app: gestures to make, or nothing, as when clearing a drawing
  /// that is already gone.
  enum WhiteboardCall {
    case step(Step)
    case nothingToDo(String)
  }

  /// The diagram as gestures in a whiteboard app. Boxes drawn before are found on screen by their labels first, in
  /// case the user panned. Every place Sosia will press is checked before it starts, and again before each gesture:
  /// it must be on the whiteboard's canvas, clear of its panels, with no other window over it.
  private func whiteboardStep(
    _ request: DiagramRequest, _ because: Provenance, in app: AppInfo, _ snapshot: UISnapshot,
    _ driver: any WhiteboardDriver, _ hands: Hands
  ) async throws -> WhiteboardCall {
    guard let canvas = Whiteboards.canvas(in: snapshot) else {
      throw Failure("not_found: \(driver.name)'s canvas isn't on screen")
    }
    let display = snapshot.display
    let request = request.onScreen(display)
    let area = Whiteboards.drawable(canvas, driver.insets)
    let (cleared, held) = state.withLock { state in
      defer { state.whiteboardKeysCleared = false }
      return (state.whiteboardKeysCleared, state.whiteboard)
    }
    var board =
      held.flatMap { $0.isFor(pid: app.pid, surface: driver.name) ? $0 : nil }
      ?? DiagramBoard(pid: app.pid, surface: driver.name)
    let drawnLabels = board.labels
    let zoomBefore = board.zoom
    board = board.zoomed(to: driver.zoom ?? zoomBefore, around: CGPoint(x: canvas.midX, y: canvas.midY))
    let afterZoom = board.zoom != zoomBefore
    // Every box is looked for, so new ones go clear of where the others are now, and a drawing taken away is
    // forgotten (plan 39): otherwise Sosia would draw arrows to boxes that are gone. Without Screen Recording the
    // boxes are taken to be where they were drawn.
    let drawn = board
    let seen =
      board.boxes.isEmpty
      ? nil
      : try? await parts.capture.readText(in: canvas, on: display) { seen in
        // A label not found is looked for more carefully before it is taken to be gone.
        let names = Set(drawn.boxes.map(\.name))
        return drawn.presence(in: seen, afterClearKeys: cleared, afterZoom: afterZoom) == .shown(names)
      }
    let note: String
    switch board.presence(in: seen, afterClearKeys: cleared, afterZoom: afterZoom) {
    case .shown(let names):
      board = board.refound(Array(names), in: seen ?? [], afterZoom: afterZoom)
      // Clearing clicks only boxes read on screen just now, so a click never lands on the owner's own work
      // where one of Sosia's boxes used to be.
      if request.clear { board = board.keeping(names) }
      note = ""
    case .gone:
      board = board.emptied()
      state.withLock { $0.whiteboard = board }
      note = "The diagram drawn before is no longer on screen, so Sosia starts a new one. "
    case .unknown:
      note = ""
    }
    let plan: DiagramPlanner.Plan
    do {
      let opening = Whiteboards.spotBesideMenu(in: snapshot, area: area) { WindowOwner.at($0)?.pid == app.pid }
      plan = try DiagramPlanner.plan(
        request, on: board, area: driver.roomForBoxes(in: canvas), driver: driver, opening: opening)
    } catch {
      throw Failure(note + error.words)
    }
    guard let aim = plan.aim else {
      state.withLock { $0.whiteboard = plan.board }
      return .nothingToDo(note + plan.board.render(in: driver.name))
    }
    let reach = area.insetBy(dx: -Whiteboards.pressReach, dy: -Whiteboards.pressReach)
    let points = plan.gestures.flatMap(\.points)
    guard points.allSatisfy(reach.contains) else {
      throw Failure(
        "no_room: a box Sosia would press is off \(driver.name)'s visible canvas or under its panels; ask the user to "
          + "scroll it into view, or remove it and draw it again")
    }
    for point in points {
      if let owner = WindowOwner.at(point), owner.pid != app.pid {
        throw Failure("covered: a window of \(owner.name) is over the canvas; bring \(driver.name) to the front first")
      }
    }
    let pid = app.pid
    let lands: @Sendable (CGPoint) -> Bool = { point in
      reach.contains(point) && WindowOwner.at(point)?.pid == pid
    }
    let facts = await hands.facts(at: aim).facts
    let labels = request.labels(besides: drawnLabels)
    let before = board
    return .step(
      Step(
        tool: "diagram", kind: .diagram(labels: labels), facts: facts, app: app, because: because,
        hashParts: ["diagram", app.bundleID ?? app.name, String(describing: request)],
        typed: labels.isEmpty ? nil : labels, aim: aim, presses: true
      ) { () throws(HandsError) in
        // Each finished edit is kept as it lands, so a run stopped part-way still knows what it drew.
        var result: StepResult
        do throws(HandsError) {
          result = try await hands.perform(
            plan.gestures, in: app, gap: self.parts.pace.current.drawingGap, lands: lands,
            done: { done in
              guard let board = plan.board(after: done) else { return }
              self.state.withLock { $0.whiteboard = board }
            })
        } catch {
          // The model hears what landed, so it finishes the drawing rather than undoing it.
          guard case .failed(let words) = error else { throw error }
          let drawn = self.state.withLock { $0.whiteboard } ?? before
          throw .failed(Self.drawingStopped(words, drawn: drawn.render(in: driver.name)))
        }
        self.state.withLock { $0.whiteboard = plan.board }
        // Only with a screenshot to check: without Screen Recording there is none (plan 39).
        let check = ScreenCapture.allowed ? " " + Self.checkTheDrawing : ""
        result.said = note + plan.board.render(in: driver.name) + check
        return result
      })
  }

  /// After a drawing lands: the model checks it, and mends a part that came out wrong by hand rather than saying it
  /// can't (the owner's second test of plan 39).
  static let checkTheDrawing =
    "Check the screenshot: if a box overlaps another or an arrow runs through a label, drag that box into place, "
    + "or click the arrow and drag its end's handle."

  /// A drawing that stopped part-way: why, what is on the board, and how to finish it.
  static func drawingStopped(_ why: String, drawn: String) -> String {
    "\(why). \(drawn) To finish, call diagram again with only the boxes and links not listed; keep what is drawn."
  }

  /// The diagram on the overlay. It only draws, as `draw` and `write` do, so it doesn't pass the gate. Boxes and
  /// links whose marks were cleared are gone from the board too.
  private func drawOnOverlay(_ request: DiagramRequest, on display: DisplayInfo) async throws -> ToolResult {
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    let shown = Set(await parts.screen.changeMarks([], []).marks.compactMap(\.name))
    let board = DiagramSketch.stillShown(state.withLock { $0.overlayDiagram } ?? DiagramBoard(), shown)
    let after: DiagramBoard
    do {
      after =
        try DiagramPlanner.apply(
          request.onScreen(display), on: board, area: Whiteboards.drawable(display.frame),
          in: DiagramSketch.whereDrawn, words: DiagramSketch.arrowWords
        ).last?.board ?? board
    } catch {
      throw Failure(error.words)
    }
    let redraw = DiagramSketch.redraw(from: board, to: after)
    let gone = redraw.remove.filter(shown.contains).map { MarkChange(.name($0), remove: true) }
    if !gone.isEmpty { _ = await parts.screen.changeMarks(gone, []) }
    for mark in redraw.draw {
      switch mark {
      case .drawing(var drawing):
        drawing.tag = nextTag(drawing.tag?.name)
        await parts.screen.draw(drawing)
      case .writing(var writing):
        writing.tag = nextTag(writing.tag?.name)
        _ = await parts.screen.write(writing)
      }
    }
    state.withLock { $0.overlayDiagram = after }
    return .text("ok: " + after.render(in: DiagramSketch.whereDrawn))
  }
}
