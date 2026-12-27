import AXKit
import Brain
import CoreGraphics
import Foundation
import Overlay

/// Showing things on the overlay: pointing, highlights, drawings, notes, and changing them.
nonisolated extension SosiaToolHost {
  // MARK: - Showing

  /// The pointer's dot; or, given words, a small callout with an id, so it can be moved, resized and removed later
  /// like any note (found in the owner's check of plan 25).
  func point(_ args: ToolArgs) async throws -> ToolResult {
    let words = try args.string("label")?.trimmingCharacters(in: .whitespacesAndNewlines)
    let label = words?.isEmpty == false ? words : nil
    let at: CGPoint
    var frame: CGRect?
    if let id = try args.id() {
      let live = try await liveFrame(id)
      frame = live
      at = CGPoint(x: live.midX, y: live.midY)
    } else if let point = try args.point() {
      at = try quartz(point, args)
    } else {
      throw Failure("bad_args: give id, or x and y")
    }
    guard let label else {
      await parts.screen.point(at, nil)
      return .text("ok: pointing")
    }
    let anchor =
      frame
      ?? CGRect(
        x: at.x - Self.pointSpot / 2, y: at.y - Self.pointSpot / 2, width: Self.pointSpot, height: Self.pointSpot)
    let display = try Displays.current().first { $0.frame.contains(at) } ?? self.display(0)
    return try await placeNote(
      label, anchor: anchor, display: display, sticky: false, size: .small, line: true, tag: try newTag(args))
  }

  /// How big a spot a labelled point at x,y stands for, for its callout's line to end at.
  static let pointSpot: CGFloat = 8

  func highlight(_ args: ToolArgs) async throws -> ToolResult {
    let label = try args.string("label")
    let sticky = try args.bool("sticky") ?? false
    let rect: CGRect
    if let id = try args.id() {
      rect = try await liveFrame(id)
    } else if let model = try args.rect("rect") {
      rect = try quartz(model, args)
    } else {
      throw Failure("bad_args: give id or rect")
    }
    let tag = try newTag(args)
    await parts.screen.highlight(rect, label, sticky, tag)
    return .text(Self.made(tag, sticky ? "highlighted until cleared" : "highlighted for 8 s"))
  }

  /// How big a tick, cross or circle is round a bare point.
  static let pointMark: CGFloat = 32

  func draw(_ args: ToolArgs) async throws -> ToolResult {
    let name = try args.choice("shape", from: Set(DrawShape.allCases.map(\.rawValue)))
    guard let kind = name.flatMap(DrawShape.init(rawValue:)) else { throw Failure("bad_args: shape is required") }
    let ink = try self.ink(args)
    let label = try args.string("label").map { String($0.prefix(ToolSchemas.labelLimit)) }
    let sticky = try args.bool("sticky") ?? false
    let shape: Drawing.Shape
    if kind == .line {
      guard let points = try args.pairs("points", count: 2...50) else { throw Failure("bad_args: a line needs points") }
      shape = .line(try points.map { try quartz($0, args) })
    } else {
      let target = try await drawTarget(args)
      let box: CGRect
      switch target {
      case .rect(let rect): box = rect
      case .point(let point):
        let half = Self.pointMark / 2
        box = CGRect(x: point.x - half, y: point.y - half, width: Self.pointMark, height: Self.pointMark)
      }
      switch kind {
      case .arrow: shape = .arrow(head: target, tail: try args.pair("from").map { try quartz($0, args) })
      case .circle: shape = .circle(box)
      case .underline: shape = .underline(box)
      case .tick: shape = .tick(box)
      case .cross: shape = .cross(box)
      case .line: throw Failure("bad_args: a line needs points")
      }
    }
    let tag = try newTag(args)
    await parts.screen.draw(Drawing(shape, ink: ink, label: label, sticky: sticky, tag: tag))
    return .text(Self.made(tag, sticky ? "drawn until cleared" : "drawn for 8 s"))
  }

  /// What a drawing aims at: an element's live frame, a rect, or a point.
  private func drawTarget(_ args: ToolArgs) async throws -> Drawing.Target {
    if let id = try args.id() { return .rect(try await liveFrame(id)) }
    if let rect = try args.rect("rect") { return .rect(try quartz(rect, args)) }
    if let point = try args.point() { return .point(try quartz(point, args)) }
    throw Failure("bad_args: give id, rect, or x and y")
  }

  /// A model-space point on the call's display, in Quartz. While Sosia is limited to one screen, a point past its
  /// edge, which would land on another screen, is refused (plan 28).
  private func quartz(_ point: CGPoint, _ args: ToolArgs) throws -> CGPoint {
    let at = Geometry.toQuartz(point, on: try display(try args.display()))
    try checkFence(rect: CGRect(origin: at, size: .zero), "that point")
    return at
  }

  /// A model-space rect on the call's display, in Quartz, refused off the screen Sosia is limited to.
  private func quartz(_ rect: CGRect, _ args: ToolArgs) throws -> CGRect {
    let quartz = Geometry.toQuartz(rect, on: try display(try args.display()))
    try checkFence(rect: quartz, "that place")
    return quartz
  }

  func write(_ args: ToolArgs) async throws -> ToolResult {
    let text = try args.requiredString("text").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw Failure("bad_args: text is empty") }
    let place: Writing.Place
    if let id = try args.id() {
      place = .beside(try await liveFrame(id))
    } else if let point = try args.point() {
      place = .at(try quartz(point, args))
    } else {
      throw Failure("bad_args: give id, or x and y")
    }
    let size = try args.textSize()
    let style = try args.textStyle(points: size.points)
    let sticky = try args.bool("sticky") ?? false
    let ink = try ink(args)
    let tag = try newTag(args)
    let writing = Writing(
      text, place: place, ink: ink, size: size.word ?? .medium, style: style, sticky: sticky, tag: tag)
    let shrunk = await parts.screen.write(writing)
    let also = [shrunk.map(NotePlaced.shrunkWords), ToolArgs.missingTraits(style)].compactMap { $0 }
    return .text(
      Self.made(tag, (sticky ? "written until cleared" : "written for 15 s") + also.map { "; " + $0 }.joined()))
  }

  /// A note on the screen (plan 24): beside what it is about, or in empty space. The overlay places it, from the
  /// latest screenshot when Sosia can see the screen.
  func note(_ args: ToolArgs) async throws -> ToolResult {
    let text = try args.requiredString("text").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw Failure("bad_args: text is empty") }
    let (anchor, display) = try await notePlace(args)
    let sticky = try args.bool("sticky") ?? true
    let size = try args.textSize()
    let look = AskedLook(
      fill: try args.colour("color", allowAuto: true).ink, ink: try args.colour("text_color").ink,
      style: try args.textStyle(points: size.points))
    return try await placeNote(
      text, anchor: anchor, display: display, sticky: sticky, size: size.word ?? .medium,
      line: try args.bool("line") ?? true, tag: try newTag(args), look: look)
  }

  /// What a note is about, Quartz points, if anything, and the display it goes on.
  func notePlace(_ args: ToolArgs) async throws -> (anchor: CGRect?, display: DisplayInfo) {
    let id = try args.id()
    let rect = try args.rect("rect")
    if id != nil, rect != nil { throw Failure("bad_args: give id or rect, not both") }
    guard let id else { return (try rect.map { try quartz($0, args) }, try display(try args.display())) }
    let frame = try await liveFrame(id)
    let centre = CGPoint(x: frame.midX, y: frame.midY)
    return (frame, try Displays.current().first { $0.frame.contains(centre) } ?? display(0))
  }

  // MARK: - Changing marks

  /// The next mark id, with the call's name for the picture it belongs to.
  func newTag(_ args: ToolArgs) throws -> MarkTag {
    let name = try args.string("name").map {
      String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ToolSchemas.nameLimit))
    }
    return nextTag(name.flatMap { $0.isEmpty ? nil : $0 })
  }

  func nextTag(_ name: String?) -> MarkTag {
    let id = state.withLock { state in
      state.lastMark += 1
      return state.lastMark
    }
    return MarkTag(id: id, name: name)
  }

  /// "ok: m4 (clock), drawn until cleared".
  static func made(_ tag: MarkTag, _ words: String) -> String {
    "ok: \(MarkTag.word(tag.id))" + (tag.name.map { " (\($0))" } ?? "") + ", " + words
  }

  private static let changeKeys: Set<String> = [
    "id", "name", "color", "text_color", "font", "bold", "italic", "text", "size", "move", "to", "scale", "to_rect",
    "sticky",
    "remove",
  ]

  func changeMarks(_ args: ToolArgs) async throws -> ToolResult {
    let items = try args.objects("changes", limit: ToolSchemas.changeLimit) ?? []
    var changes: [MarkChange] = []
    var moveWords: [(target: MarkChange.Target, words: String)] = []
    var traitWords: [String] = []
    for item in items {
      let change = try ToolArgs(item, known: Self.changeKeys)
      let target: MarkChange.Target
      switch (try change.string("id"), try change.string("name")) {
      case (let id?, nil):
        guard id.first == "m", let number = Int(id.dropFirst()), number > 0 else {
          throw Failure("bad_args: a mark's id looks like m4")
        }
        target = .id(number)
      case (nil, let name?):
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure("bad_args: name is empty") }
        target = .name(name)
      default: throw Failure("bad_args: each change needs an id or a name, not both")
      }
      let (ink, auto) = try change.colour("color", allowAuto: true)
      let textInk = try change.colour("text_color").ink
      let text = try change.string("text").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      if text?.isEmpty == true { throw Failure("bad_args: text is empty; to take words away, remove the mark") }
      let sized = try change.textSize()
      let size = sized.word
      let style = try change.textStyle(points: sized.points, change: true)
      if let missing = ToolArgs.missingTraits(style) { traitWords.append("\(target): \(missing)") }
      var move: CGVector?
      if let n = try change.numbers("move", count: 2) {
        // Model space to Quartz points: the same scale as a point on the display.
        let display = try display(try args.display())
        let origin = Geometry.toQuartz(CGPoint.zero, on: display)
        let end = Geometry.toQuartz(CGPoint(x: n[0], y: n[1]), on: display)
        move = CGVector(dx: end.x - origin.x, dy: end.y - origin.y)
      }
      // A new target (plan 25): an element's live frame, or a rect on the display.
      var to: CGRect?
      var toWords: String?
      switch (try change.id("to"), try change.rect("to_rect")) {
      case (nil, nil): break
      case (let id?, nil):
        to = try await liveFrame(id)
        toWords = "\(target) moved to \(id)"
      case (nil, let rect?):
        to = try quartz(rect, args)
        toWords = "\(target) moved"
      default: throw Failure("bad_args: give to or to_rect, not both")
      }
      if to != nil, move != nil { throw Failure("bad_args: give move or to, not both") }
      let scale = try change.number("scale")
      if let scale, !(0.1...10).contains(scale) { throw Failure("bad_args: scale is from 0.1 to 10") }
      let sticky = try change.bool("sticky")
      let remove = try change.bool("remove") ?? false
      guard
        ink != nil || auto || textInk != nil || text != nil || size != nil || !style.isDefault || move != nil
          || to != nil || scale != nil || sticky != nil || remove
      else {
        throw Failure(
          "bad_args: say what to change about \(target): color, text_color, font, bold, italic, text, size, move, to, scale, "
            + "sticky or remove")
      }
      changes.append(
        MarkChange(
          target, ink: ink, textInk: textInk, autoColour: auto, text: text, size: size, style: style, move: move,
          to: to, scale: scale.map { CGFloat($0) }, sticky: sticky, remove: remove))
      if let toWords { moveWords.append((target, toWords)) }
    }
    // Quiet space by each new target, for a note moved there.
    var maps: [BusyMap] = []
    let displays = changes.contains { $0.to != nil } ? Displays.current() : []
    for target in changes.compactMap(\.to) {
      let centre = CGPoint(x: target.midX, y: target.midY)
      guard let display = displays.first(where: { $0.frame.contains(centre) }),
        !maps.contains(where: { $0.frame == display.frame })
      else { continue }
      if let map = await (parts.busyMap ?? screenBusyMap)(display) { maps.append(map) }
    }
    let busy = maps
    // A picture that was moved, scaled or removed isn't where its later pieces would go.
    if !changes.isEmpty, state.withLock({ $0.picture.map { $0.app == nil } ?? false }) { forgetPicture() }
    var report = await parts.screen.changeMarks(changes, busy)
    if report.missing.isEmpty {
      // Only for marks still there: one removed later in the same change wasn't moved.
      let stillThere = moveWords.filter { move in report.marks.contains { move.target.names($0) } }
      report.notes = stillThere.map { $0.words + "." } + report.notes + traitWords
    }
    return Self.words(report, changed: !changes.isEmpty)
  }

  /// The most marks listed back to the model.
  static let listLimit = 60

  /// What `change_marks` tells the model: what didn't match, what didn't apply, and what is on screen now.
  static func words(_ report: MarkReport, changed: Bool) -> ToolResult {
    let shown = report.marks.prefix(listLimit).map { mark in
      var line = "\(MarkTag.word(mark.id)) \(mark.made)"
      if let text = mark.text { line += " “\(String(text.prefix(40)))”" }
      if let ink = mark.ink { line += " \(ink.rawValue)" }
      if let style = mark.style { line += " (\(style))" }
      if mark.sticky { line += ", sticky" }
      if let name = mark.name { line += " (\(name))" }
      return line
    }
    var list = shown.isEmpty ? "Nothing Sosia drew is on screen." : "On screen: " + shown.joined(separator: "; ") + "."
    if report.marks.count > listLimit { list += " And \(report.marks.count - listLimit) more." }
    guard report.missing.isEmpty else {
      let names = report.missing.map(\.description).joined(separator: ", ")
      return .error("not_found: nothing on screen is \(names), so nothing was changed. \(list)")
    }
    guard report.outside.isEmpty else {
      let names = report.outside.map(\.description).joined(separator: ", ")
      return .error(
        "fenced: that would take \(names) off the one screen the user asked Sosia to use, so nothing was changed. "
          + list)
    }
    let notes = report.notes.isEmpty ? "" : " " + report.notes.joined(separator: "; ") + "."
    return .text((changed ? "ok: changed." : "ok.") + notes + " " + list)
  }

  /// Kept out of line: inlined into `draw`, the typed throw crashes the release compiler (Swift 6.4, coroutine split).
  @inline(never)
  private func ink(_ args: ToolArgs) throws -> Ink {
    try args.colour("color").ink ?? .blue
  }
}
