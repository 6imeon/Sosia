import AXKit
import AppKit
import Brain
import CoreGraphics
import Eyes
import Hands
import Overlay
import Safety
import Synchronization

/// Pictures with curves (plan 97): in the whiteboard in front, with the pencil of the app in front, or on the screen.
nonisolated extension SosiaToolHost {
  func sketch(_ args: ToolArgs) async throws -> ToolResult {
    // A picture begun anew, even one whose call turns out wrong: what follows must not join the one before.
    if !["more", "last"].contains(try args.string("piece")) { forgetPicture() }
    let because = try args.because()
    var request = try PictureRequest(args)
    let place = try args.rect("at")
    let app = try? frontApp()
    let begun = request.piece?.goesOn == true ? state.withLock { $0.picture } : nil
    if request.piece?.goesOn == true, begun == nil {
      throw Failure("not_begun: no picture to add to; send the picture again from piece first")
    }
    if let begun { try begun.carryOn(&request, isPlaced: place != nil, hasBox: args.has("box"), in: app) }
    var snapshot: UISnapshot?
    if request.how != .screen, AXIsProcessTrusted(), let app { snapshot = try? await look(app) }
    if let app, let snapshot, request.how != .screen {
      let surface = Whiteboards.driver(for: Whiteboards.window(in: snapshot))
      if request.how == .pencil || surface != nil {
        guard let canvas = Whiteboards.canvas(in: snapshot) else {
          throw Failure("not_found: \(app.name) has no window to draw in")
        }
        let area = surface.map { Whiteboards.drawable(canvas, $0.insets) } ?? canvas
        if let begun, begun.surface != surface?.name || begun.area != area && place == nil {
          throw Failure(BegunPicture.moved)
        }
        let display =
          args.has("display") ? try self.display(try args.display()) : begun?.display ?? snapshot.display
        let rect = place.map { Geometry.toQuartz($0, on: display) } ?? begun?.rect ?? request.middle(of: area)
        if begun == nil {
          state.withLock {
            $0.picture = BegunPicture(
              name: request.name, box: request.box, how: request.how, rect: rect, display: display, app: app,
              surface: surface?.name, area: area)
          }
        }
        let spot = Spot(app: app, surface: surface, area: area, rect: rect, display: display)
        let drawn = Drawn()
        let step =
          request.how == .pencil
          ? try await pencilStep(request, because, spot, drawn, try await readyHands())
          : try await pasteStep(request, because, spot, drawn, in: snapshot, try await readyHands())
        var result = await perform(step, approved: false)
        // Stopped part-way, by the owner or by something in the way: the model hears what is there, so it never draws
        // that twice.
        if let left = drawn.unfinished { result.content.append(.text(left)) }
        return withNotes(result)
      }
    }
    guard request.how != .pencil else {
      throw Failure("not_found: open the app to draw in first, and pick its pencil")
    }
    // The rest of a picture in an app never goes on the screen instead.
    guard begun?.app == nil else { throw Failure(BegunPicture.moved) }
    return withNotes(try await pictureOnScreen(request, place, args, begun, on: snapshot?.display))
  }

  /// A picture that was begun: where it is, so its later pieces go there without saying so again (plan 98).
  struct BegunPicture {
    var name: String?
    var box: CGSize
    var how: PictureRequest.How
    /// Quartz.
    var rect: CGRect
    var display: DisplayInfo
    /// The app it is in; nil for the screen.
    var app: AppInfo?
    /// The whiteboard there, and the part of its window to draw in.
    var surface: String?
    var area: CGRect?

    static let moved =
      "moved: that isn't the canvas the picture was begun on, or its window moved; look, then sketch the rest with at"

    /// Makes a later piece part of it. A piece that names another picture, or a place of its own, keeps what it says.
    func carryOn(_ request: inout PictureRequest, isPlaced: Bool, hasBox: Bool, in front: AppInfo?) throws {
      if let asked = request.name, let name, asked != name {
        throw Failure("not_begun: the picture begun is “\(name)”; use its name, or begin “\(asked)” with piece first")
      }
      if let app, app.pid != front?.pid {
        throw Failure("not_in_front: the picture is in \(app.name); bring it to the front, then sketch the rest")
      }
      request.name = name ?? request.name
      if !hasBox { request.box = box }
      request.how = app == nil ? .screen : how
    }
  }

  /// The next piece must begin a picture.
  func forgetPicture() { state.withLock { $0.picture = nil } }

  /// Where a picture goes in an app.
  private struct Spot {
    var app: AppInfo
    /// The whiteboard, when Sosia knows it.
    var surface: (any WhiteboardDriver)?
    /// The part of the window to draw in.
    var area: CGRect
    var rect: CGRect
    var display: DisplayInfo

    /// How far a press may reach: the drawing's part, and a little round it.
    var reach: CGRect { area.insetBy(dx: -Whiteboards.pressReach, dy: -Whiteboards.pressReach) }

    /// Still that app's own window, and inside its canvas.
    var lands: @Sendable (CGPoint) -> Bool {
      let (reach, pid) = (reach, app.pid)
      return { reach.contains($0) && WindowOwner.at($0)?.pid == pid }
    }
  }

  static func zoom(in snapshot: UISnapshot) -> CGFloat? {
    PictureDrivers.zoom(in: snapshot.nodes.flatMap { [$0.label, $0.value].compactMap { $0 } })
  }

  /// The parts on screen, once it is sure they are on the canvas and on a screen Sosia may use.
  private func placed(_ request: PictureRequest, _ spot: Spot) throws -> [PictureRequest.Item] {
    let items = request.placed(in: spot.rect)
    guard spot.reach.contains(items.frame) else {
      let room = Geometry.toModel(spot.area, on: spot.display)
      throw Failure(
        "no_room: the picture goes past the canvas; the room to draw in is [\(Int(room.minX)),\(Int(room.minY)),"
          + "\(Int(room.width)),\(Int(room.height))]")
    }
    try checkFence(rect: items.frame, "that place")
    return items
  }

  /// In a whiteboard Sosia knows: real shapes, pasted.
  private func pasteStep(
    _ request: PictureRequest, _ because: Provenance, _ spot: Spot, _ drawn: Drawn, in snapshot: UISnapshot,
    _ hands: Hands
  ) async throws -> Step {
    let items = try placed(request, spot)
    let opening = Whiteboards.spotBesideMenu(in: snapshot, area: spot.area, clear: spot.lands)
    guard let surface = spot.surface,
      let runs = PictureDrivers.runs(
        items, in: surface, opening: opening, zoom: Self.zoom(in: snapshot), together: request.together)
    else { throw Failure("not_found: Sosia can't draw pictures there; try how pencil") }
    let aim = CGPoint(x: items.frame.midX, y: items.frame.midY)
    let words = request.words
    var step = try step(
      request, because, spot, drawn, runs, kind: .diagram(labels: words), facts: await hands.facts(at: aim).facts,
      aim: aim, hands)
    step.typed = words.isEmpty ? nil : words
    return step
  }

  /// The most strokes in one picture: each is looked at before it is drawn.
  static let strokeLimit = 300

  /// With the mouse, in the app in front. A stroke is a drag, and in the wrong place a drag moves things: so none may
  /// begin or end on a control, every one is judged, and the one the rules like least is the one that is asked about.
  private func pencilStep(
    _ request: PictureRequest, _ because: Provenance, _ spot: Spot, _ drawn: Drawn, _ hands: Hands
  ) async throws -> Step {
    let runs = PictureDrivers.pencil(try placed(request, spot))
    let strokes = runs.joined().compactMap { gesture -> (first: CGPoint, last: CGPoint)? in
      guard case .stroke(let places) = gesture, let first = places.first, let last = places.last else { return nil }
      return (first, last)
    }
    guard !strokes.isEmpty else {
      throw Failure("bad_args: a pencil draws paths, and this picture has only words")
    }
    guard strokes.count <= Self.strokeLimit else {
      throw Failure("bad_args: a pencil draws at most \(Self.strokeLimit) lines in one picture; leave out the smallest")
    }
    var worst: (rank: Int, kind: ActionKind, facts: TargetFacts, stroke: (first: CGPoint, last: CGPoint))?
    for stroke in strokes {
      if let halt = parts.stop.halted { throw Failure(halt.words) }
      var ends: [TargetFacts] = []
      for end in [stroke.first, stroke.last] {
        var facts = await hands.facts(at: end).facts
        guard !Hands.controlRoles.contains(facts.role ?? "") else {
          throw Failure(
            "not_a_canvas: a stroke would touch \(facts.label.map { "“\($0)”" } ?? "a control"), not the drawing; "
              + "put the picture clear of it with at")
        }
        facts.onWhiteboardCanvas = onWhiteboardCanvas(end, facts, in: spot.app)
        ends.append(facts)
      }
      let kind = ActionKind.drag(to: ends[1])
      let rank = Self.rank(
        RiskRules.evaluate(ProposedAction(kind, target: ends[0], because: because), safetyContext()))
      if rank > worst?.rank ?? -1 { worst = (rank, kind, ends[0], stroke) }
    }
    guard let worst else { throw Failure("bad_args: nothing to draw") }
    var step = try step(
      request, because, spot, drawn, runs, kind: worst.kind, facts: worst.facts, aim: worst.stroke.first, hands)
    step.drop = worst.stroke.last
    step.touches = strokes.flatMap { [$0.first, $0.last] }
    return step
  }

  /// How little the rules like a step: one they block comes before one they ask about.
  static func rank(_ verdict: RiskVerdict) -> Int {
    switch verdict {
    case .allow: 0
    case .confirm: 1
    case .block: 2
    }
  }

  private func step(
    _ request: PictureRequest, _ because: Provenance, _ spot: Spot, _ drawn: Drawn, _ runs: [[Gesture]],
    kind: ActionKind, facts: TargetFacts, aim: CGPoint, _ hands: Hands
  ) throws -> Step {
    let gestures = Array(runs.joined())
    for point in gestures.flatMap({ [$0.points.first, $0.points.last].compactMap { $0 } }) {
      if let owner = WindowOwner.at(point), owner.pid != spot.app.pid {
        throw Failure(
          "covered: a window of \(owner.name) is over the canvas; bring \(spot.app.name) to the front first")
      }
    }
    drawn.begin(runs.map(\.count))
    let (app, isPencil) = (spot.app, request.how == .pencil)
    let place = Geometry.toModel(spot.rect, on: spot.display)
    let isFollowed = request.piece?.isFollowed == true
    let leftOut =
      isPencil && request.items.contains(where: \.isMoreThanOutline)
      ? "The pencil draws outlines only: fills and words were left out. " : ""
    let said =
      isFollowed
      ? leftOut + Self.pieceDrawn
      : "Picture\(request.name.map { " “\($0)”" } ?? "") drawn in \(spot.surface?.name ?? app.name) at "
        + "[\(Int(place.minX)),\(Int(place.minY)),\(Int(place.width)),\(Int(place.height))]. "
        + leftOut
        + (ScreenCapture.allowed ? Self.checkThePicture : "")
    var step = Step(
      tool: "sketch", kind: kind, facts: facts, app: app, because: because,
      hashParts: ["sketch", app.bundleID ?? app.name, String(describing: request), "\(spot.rect)"], aim: aim,
      presses: true
    ) { () throws(HandsError) in
      // Strokes and pastes keep their own time, so only a breath between them.
      var result = try await hands.perform(
        gestures, in: app, gap: min(self.parts.pace.current.keyGap, .milliseconds(40)), lands: spot.lands,
        done: { drawn.finished($0) })
      result.said = said
      return result
    }
    step.isFollowed = isFollowed
    return step
  }

  static let pieceDrawn = "ok: this piece is drawn; go on with the next."

  static let checkThePicture =
    "Look at the screenshot once: if a part is plainly wrong, click it, press delete, and sketch that part again; else "
    + "leave it."

  /// How far a picture got, for one that was stopped.
  private final class Drawn: Sendable {
    private struct Count {
      /// After how many gestures each part is done.
      var ends: [Int] = []
      var done = 0
    }
    private let count = Mutex(Count())

    func begin(_ runs: [Int]) {
      count.withLock { $0.ends = runs.reduce(into: []) { $0.append(($0.last ?? 0) + $1) } }
    }
    func finished(_ gestures: Int) { count.withLock { $0.done = gestures } }

    /// What to say of a picture that is there only in part; nil for a whole one, or none.
    var unfinished: String? {
      let (parts, all) = count.withLock { count in (count.ends.count { $0 <= count.done }, count.ends.count) }
      guard parts > 0, parts < all else { return nil }
      return
        "The first \(parts) of this call's \(all) parts are drawn. To finish the picture, sketch only the rest, with piece last."
    }
  }

  /// On Sosia's overlay: one mark that draws itself on, and its words. It only draws, as `draw` does, so it doesn't pass
  /// the gate. A picture with the name of one already there takes its place.
  private func pictureOnScreen(
    _ request: PictureRequest, _ place: CGRect?, _ args: ToolArgs, _ begun: BegunPicture?, on seen: DisplayInfo?
  ) async throws -> ToolResult {
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    let display =
      try args.has("display")
      ? self.display(try args.display()) : try begun?.display ?? seen ?? self.display(0)
    let rect =
      place.map { Geometry.toQuartz($0, on: display) } ?? begun?.rect
      ?? request.middle(of: Whiteboards.drawable(display.frame))
    let items = request.placed(in: rect)
    guard display.frame.intersects(items.frame) else { throw Failure("bad_args: that place is off the screen") }
    if parts.fence.current != nil {
      for item in items { try checkFence(rect: item.frame, "that place") }
    }
    if let name = request.name, begun == nil {
      // Only a picture's name: a note or a box that happens to share it stays.
      let marks = await parts.screen.changeMarks([], []).marks
      if marks.contains(where: { $0.made == "picture" && MarkChange.Target.name(name).names($0) }) {
        _ = await parts.screen.changeMarks([MarkChange(.name(name), remove: true)], [])
      }
    }
    // One of its own for a picture without a name, so changing one never changes another.
    let name = request.name ?? "picture \(state.withLock { $0.lastMark } + 1)"
    if begun == nil {
      state.withLock {
        $0.picture = BegunPicture(name: name, box: request.box, how: .screen, rect: rect, display: display)
      }
    }
    var ids: [String] = []
    // Runs of shapes are one mark each; words between them go on in their turn, so what is behind stays behind.
    var shapes: [PicturePart] = []
    func flush() async {
      guard !shapes.isEmpty else { return }
      let tag = nextTag(name)
      ids.append(MarkTag.word(tag.id))
      await parts.screen.draw(Drawing(.picture(shapes), sticky: true, tag: tag))
      shapes = []
    }
    for item in items {
      switch item {
      case .shape(let shape):
        shapes.append(PicturePart(shape.lines.map(\.points), ink: shape.ink, fill: shape.fill, width: shape.width))
      case .words(let words):
        await flush()
        let tag = nextTag(name)
        ids.append(MarkTag.word(tag.id))
        let size = min(FontChoice.largest, max(FontChoice.smallest, words.size))
        let spot = CGRect(origin: words.at, size: .zero)
        _ = await parts.screen.write(
          Writing(
            words.text, place: .centred(in: spot), ink: words.ink, style: MarkTextStyle(points: size), sticky: true,
            tag: tag))
      }
    }
    await flush()
    if request.piece?.isFollowed == true { return .text(Self.pieceDrawn) }
    return .text(
      "ok: drawn on the screen as “\(name)” (\(ids.joined(separator: ", "))), until cleared. change_marks with its name "
        + "moves, scales or removes it whole; sketch with the same name draws it anew.")
  }
}

nonisolated extension PictureRequest.Item {
  /// A fill, or words: what a pencil leaves out.
  fileprivate var isMoreThanOutline: Bool { if case .shape(let shape) = self { shape.fill != nil } else { true } }
}
