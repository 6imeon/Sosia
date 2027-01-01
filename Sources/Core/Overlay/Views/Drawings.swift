import AppKit
import QuartzCore

/// A point marker, a highlight box, a drawing or written text on the stage (docs/research/eyes-hands-safety.md §9,
/// draw-write-transcript.md §3–4), in the Edge look (docs/research/edge-look.md §6.3).
nonisolated struct Mark: Equatable {
  enum Kind: Equatable {
    case pointer
    case box
    /// Strokes in AppKit global points, like `rect`.
    case sketch(Sketch)
    /// A picture of filled and outlined parts (plan 97), in AppKit global points too.
    case picture(Picture)
    /// Text filling `rect`.
    case note(Note)
    /// A note in a box the owner can close, drawn in its own panel, not on the stage (plan 24).
    case screenNote(ScreenNote)
  }

  let serial: Int
  var kind: Kind
  /// AppKit global coordinates (origin bottom left of the primary screen). A drawing's bounds; a note's frame.
  var rect: CGRect
  /// A pointer's or box's tag.
  var label: String?
  var sticky: Bool
  /// The id and name the tools gave it; a drawing's label shares its drawing's (plan 14).
  var tag: MarkTag? = nil
  /// What the tools made, such as "circle", "writing" or "highlight"; nil for a drawing's label.
  var made: String? = nil

  /// Whether it draws the same as `other`: pinning or naming a mark doesn't change how it looks.
  func looksLike(_ other: Mark) -> Bool { kind == other.kind && rect == other.rect && label == other.label }

  /// How far `other` is this mark moved, when that is all that changed (plan 25): it slides there.
  func shift(to other: Mark) -> CGVector? {
    let dx = other.rect.minX - rect.minX
    let dy = other.rect.minY - rect.minY
    guard dx != 0 || dy != 0, label == other.label else { return nil }
    let moved = offsetBy(dx: dx, dy: dy)
    guard abs(moved.rect.width - other.rect.width) < 0.01, abs(moved.rect.height - other.rect.height) < 0.01 else {
      return nil
    }
    switch (moved.kind, other.kind) {
    case (.sketch(let a), .sketch(let b)):
      guard a.ink == b.ink, a.strokes.count == b.strokes.count else { return nil }
      for (one, two) in zip(a.strokes, b.strokes) {
        guard one.count == two.count, zip(one, two).allSatisfy({ hypot($0.x - $1.x, $0.y - $1.y) < 0.01 }) else {
          return nil
        }
      }
    case (.picture(let a), .picture(let b)):
      guard a.isSame(as: b) else { return nil }
    default:
      guard moved.kind == other.kind else { return nil }
    }
    return CGVector(dx: dx, dy: dy)
  }

  /// Strokes that draw themselves on when they come.
  var drawsItselfOn: Bool {
    switch kind {
    case .sketch, .picture: true
    case .pointer, .box, .note, .screenNote: false
    }
  }

  /// A note in its own panel, which the stage views leave out.
  var isScreenNote: Bool {
    if case .screenNote = kind { true } else { false }
  }

  /// A note with a line to what it is about.
  var isCallout: Bool {
    if case .screenNote(let note) = kind { note.line && note.anchor != nil } else { false }
  }

  /// Whether its words can change size: notes and writing can; a highlight's or pointer's tag cannot.
  var takesSize: Bool {
    switch kind {
    case .note, .screenNote: true
    case .pointer, .box, .sketch, .picture: false
    }
  }

  func offsetBy(dx: CGFloat, dy: CGFloat) -> Mark {
    var moved = self
    if case .sketch(let sketch) = kind { moved.kind = .sketch(sketch.offsetBy(dx: dx, dy: dy)) }
    if case .picture(let picture) = kind { moved.kind = .picture(picture.offsetBy(dx: dx, dy: dy)) }
    moved.rect = rect.offsetBy(dx: dx, dy: dy)
    return moved
  }
}

/// Written text: what it says, its size and colour, and the font the owner asked for (plan 27).
nonisolated struct Note: Equatable {
  var text: String
  var size: Writing.Size
  var ink: Ink
  var style = MarkTextStyle()
  /// The size it is drawn at when the owner's would not fit on its screen (plan 27).
  var shrunk: CGFloat? = nil
  /// Its lines are set in the middle, not from the left (plan 122).
  var isCentred = false
  /// Where its lines wrap, when not at the usual width.
  var wrap: CGFloat? = nil
  /// The shape its words stay inside.
  var inside: WordShape? = nil

  /// The size asked for: the owner's points, or the size word's.
  var asked: CGFloat { style.points ?? size.points }
  /// The size drawn.
  var points: CGFloat { shrunk ?? asked }
}

/// Converting the tools' Quartz rects to AppKit's, and placing marks on a screen. Pure, so it can be tested without
/// a display.
enum MarkGeometry {
  static func cocoa(_ quartz: CGRect, primaryHeight: CGFloat) -> CGRect {
    ScreenSpace.appKit(fromAX: quartz, primaryHeight: primaryHeight)
  }

  /// The marks that touch `screen`, in that screen's own coordinates. One across two screens has its tag on the one with
  /// most of it, as each keeps a tag inside itself (plan 122).
  static func local(_ marks: [Mark], on screen: CGRect, of screens: [CGRect] = []) -> [Mark] {
    func share(_ mark: Mark, _ screen: CGRect) -> CGFloat {
      let shared = mark.rect.intersection(screen)
      return shared.isNull ? 0 : shared.width * shared.height
    }
    return marks.compactMap { mark in
      guard mark.rect.insetBy(dx: -1, dy: -1).intersects(screen) else { return nil }
      var here = mark.offsetBy(dx: -screen.minX, dy: -screen.minY)
      if mark.label != nil, screens.contains(where: { share(mark, $0) > share(mark, screen) }) { here.label = nil }
      return here
    }
  }

  /// A tag's frame: under what it names, over it when there is no room below, at its foot when there is none above
  /// either, and always inside `screen` (plan 122).
  static func tag(_ size: CGSize, for rect: CGRect, on screen: CGRect) -> CGRect {
    let room = screen.insetBy(dx: NoteLayout.gap, dy: NoteLayout.gap)
    var frame = CGRect(
      x: (rect.midX - size.width / 2).rounded(), y: (rect.minY - NoteLayout.gap - size.height).rounded(),
      width: size.width, height: size.height)
    if frame.minY < room.minY { frame.origin.y = (rect.maxY + NoteLayout.gap).rounded() }
    if frame.maxY > room.maxY { frame.origin.y = (rect.minY + NoteLayout.gap).rounded() }
    return NoteLayout.keep(frame, on: screen)
  }

  /// A point marker's square around the point.
  static func dot(at point: CGPoint, primaryHeight: CGFloat) -> CGRect {
    let flipped = ScreenSpace.appKit(fromAX: point, primaryHeight: primaryHeight)
    return CGRect(x: flipped.x - dotSize / 2, y: flipped.y - dotSize / 2, width: dotSize, height: dotSize)
  }

  /// The marker's dot: 10 pt.
  static let dotSize: CGFloat = 10
  /// Boxes and the target ring sit 3 pt outside what they mark.
  static let outset: CGFloat = 3

  /// A highlight box's corner radius: min(14, height / 2).
  static func boxRadius(for rect: CGRect) -> CGFloat { min(14, rect.height / 2) }

  /// A drawing's stroke, and the halo under it that keeps it readable on any background.
  static let strokeWidth: CGFloat = 4
  static let haloWidth: CGFloat = 7
}

extension Theme {
  /// The colour an ink draws in: blue follows the orb's body.
  func color(of ink: Ink) -> RGBA { ink.fixed ?? body }

  /// The halo under a stroke or text: light by day, dark at night, and always the opposite of white or black ink.
  func halo(for ink: Ink) -> RGBA {
    switch ink {
    case .white: RGBA(0x101218, alpha: 0.85)
    case .black: RGBA(0xFFFFFF, alpha: 0.85)
    default: isNight ? RGBA(0x101218, alpha: 0.85) : RGBA(0xFFFFFF, alpha: 0.85)
    }
  }
}

/// Draws one screen's marks. Layers only: it never takes a click.
final class MarksView: NSView {
  private var theme = Theme.day
  private var shown: [Mark] = []
  private var layers: [Int: CALayer] = [:]
  /// Callout lines and the frames round just-changed marks, by mark serial (plan 25).
  private var lineLayers: [Int: CALayer] = [:]
  private var lines: [Int: CalloutLine.Drawn] = [:]
  private var frameLayers: [Int: CALayer] = [:]
  private var frames: [Int: CGRect] = [:]
  /// When each drawing now drawing itself on is all there, by mark serial.
  private var drawnBy: [Int: CFTimeInterval] = [:]
  /// With Reduce Motion, drawings fade in instead of drawing themselves on, and nothing slides.
  var reduceMotion = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// The layer drawn for a mark, for tests.
  func drawn(_ serial: Int) -> CALayer? { layers[serial] }

  func apply(_ theme: Theme) {
    guard theme != self.theme else { return }
    self.theme = theme
    let marks = shown
    shown = []
    layers.values.forEach { $0.removeFromSuperlayer() }
    layers = [:]
    show(marks, animated: false)
    let (lines, frames) = (self.lines, self.frames)
    (Array(lineLayers.values) + Array(frameLayers.values)).forEach { $0.removeFromSuperlayer() }
    (self.lines, lineLayers, self.frames, frameLayers) = ([:], [:], [:], [:])
    showLines(lines, animated: false)
    showFrames(frames, animated: false)
  }

  /// Replaces what is drawn with `marks`, in this view's coordinates. New marks fade in over 200 ms; drawings draw
  /// themselves on. A mark that is still here but changed (recoloured, rewritten, moved) is swapped for its new
  /// look with a fade, and every other mark is left exactly as it is (plan 14).
  func show(_ marks: [Mark], animated: Bool = true) {
    guard let layer else { return }
    let keep = Set(marks.map(\.serial))
    for (serial, old) in layers where !keep.contains(serial) {
      old.removeFromSuperlayer()
      layers[serial] = nil
      drawnBy[serial] = nil
    }
    let before = Dictionary(shown.map { ($0.serial, $0) }, uniquingKeysWith: { first, _ in first })
    var changed: Set<Int> = []
    var slides: [Int: CGVector] = [:]
    for mark in marks {
      guard let old = layers[mark.serial], let was = before[mark.serial], !was.looksLike(mark) else { continue }
      layers[mark.serial] = nil
      changed.insert(mark.serial)
      // A mark that only moved slides from its old place (plan 25); with Reduce Motion it jumps.
      if let shift = was.shift(to: mark) {
        old.removeFromSuperlayer()
        if animated, !reduceMotion { slides[mark.serial] = shift }
        continue
      }
      fadeOut(old, animated: animated)
    }
    for mark in marks where layers[mark.serial] == nil {
      let drawn = draw(mark, over: Self.behind(mark, in: marks))
      layers[mark.serial] = drawn
      layer.addSublayer(drawn)
      if let shift = slides[mark.serial] {
        slide(drawn, from: shift)
        continue
      }
      guard animated, before[mark.serial].map({ $0.shift(to: mark) == nil }) ?? true else { continue }
      if mark.drawsItselfOn, !reduceMotion, !changed.contains(mark.serial) {
        drawnBy[mark.serial] = drawOn(drawn)
        continue
      }
      fadeIn(drawn, at: shapeEnds(for: mark, in: marks))
    }
    shown = marks
  }

  /// When words begin to show: as the drawing just before them of the same name is finished, so none waits alone for its
  /// shape, and they are there no later than all of it is (plan 122). Nil for at once.
  private func shapeEnds(for mark: Mark, in marks: [Mark]) -> CFTimeInterval? {
    guard case .note = mark.kind, let tag = mark.tag else { return nil }
    let shape = marks.prefix { $0.serial != mark.serial }.last { earlier in
      earlier.drawsItselfOn
        && (earlier.tag?.id == tag.id || tag.name != nil && earlier.tag?.name == tag.name)
    }
    guard let end = shape.flatMap({ drawnBy[$0.serial] }) else { return nil }
    let start = end - Tokens.Time.markFade
    return start > CACurrentMediaTime() ? start : nil
  }

  /// Slides a layer drawn at its new place in from `shift` back, over 250 ms.
  private func slide(_ drawn: CALayer, from shift: CGVector) {
    let move = CABasicAnimation(keyPath: "transform.translation")
    move.fromValue = NSValue(size: CGSize(width: -shift.dx, height: -shift.dy))
    move.toValue = NSValue(size: .zero)
    move.duration = Tokens.Time.glide
    move.timingFunction = Curves.easeOutTiming
    drawn.add(move, forKey: "slide")
  }

  // MARK: Callout lines and frames (plan 25)

  /// Draws a line for each callout, in this view's coordinates. A line that moved animates to its new path with the
  /// note's glide; a new one fades in; a gone one fades out.
  func showLines(_ new: [Int: CalloutLine.Drawn], animated: Bool = true) {
    guard let layer else { return }
    for (serial, old) in lineLayers where new[serial] == nil || new[serial]?.look != lines[serial]?.look {
      lineLayers[serial] = nil
      fadeOut(old, animated: animated && !reduceMotion)
    }
    for (serial, line) in new {
      if let drawn = lineLayers[serial] {
        guard lines[serial] != line else { continue }
        reshape(drawn, to: line.path, animated: animated && !reduceMotion)
      } else {
        let drawn = lineLayer(line)
        lineLayers[serial] = drawn
        layer.addSublayer(drawn)
        if animated { fadeIn(drawn) }
      }
    }
    lines = new
  }

  /// A dashed frame with eight handles round each mark just changed, in this view's coordinates.
  func showFrames(_ new: [Int: CGRect], animated: Bool = true) {
    guard let layer else { return }
    for (serial, old) in frameLayers where new[serial] != frames[serial] {
      frameLayers[serial] = nil
      fadeOut(old, animated: animated && !reduceMotion)
    }
    for (serial, rect) in new where frameLayers[serial] == nil {
      let drawn = frameLayer(round: rect)
      frameLayers[serial] = drawn
      layer.addSublayer(drawn)
    }
    frames = new
  }

  /// The line in the note's fill, edged in its ink, so it reads where the note does.
  private func lineLayer(_ drawn: CalloutLine.Drawn) -> CALayer {
    let group = CALayer()
    group.frame = bounds
    let curve = CalloutLine.cgPath(drawn.path)
    let fill = drawn.look.fill
    let edge = drawn.look.ink.opacity(Tokens.Callout.haloAlpha)
    let halo = strokeLayer(curve, color: edge, width: Tokens.Callout.haloWidth)
    let line = strokeLayer(curve, color: fill, width: Tokens.Callout.lineWidth)
    let dot = CAShapeLayer()
    dot.frame = bounds
    dot.path = Self.dot(at: drawn.path.start)
    dot.fillColor = fill.cgColor
    dot.strokeColor = edge.cgColor
    dot.lineWidth = 1
    [halo, line, dot].forEach(group.addSublayer)
    return group
  }

  private static func dot(at point: CGPoint) -> CGPath {
    let radius = Tokens.Callout.dot / 2
    return CGPath(
      ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius),
      transform: nil)
  }

  private func reshape(_ group: CALayer, to path: CalloutLine.Path, animated: Bool) {
    let shapes = (group.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
    for (index, shape) in shapes.enumerated() {
      let next = index == shapes.count - 1 ? Self.dot(at: path.start) : CalloutLine.cgPath(path)
      if animated {
        let change = CABasicAnimation(keyPath: "path")
        change.fromValue = shape.presentation()?.path ?? shape.path
        change.toValue = next
        change.duration = Tokens.Time.glide
        change.timingFunction = Curves.easeOutTiming
        shape.add(change, forKey: "path")
      }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      shape.path = next
      CATransaction.commit()
    }
  }

  private func frameLayer(round rect: CGRect) -> CALayer {
    let group = CALayer()
    group.frame = bounds
    let frame = rect.insetBy(dx: -Tokens.Callout.frameInset, dy: -Tokens.Callout.frameInset)
    let dashed = strokeLayer(CGPath(rect: frame, transform: nil), color: theme.body, width: 1)
    dashed.lineDashPattern = Tokens.Callout.frameDash.map { NSNumber(value: Double($0)) }
    dashed.lineCap = .butt
    group.addSublayer(dashed)
    let size = Tokens.Callout.handle
    let xs = [frame.minX, frame.midX, frame.maxX]
    let ys = [frame.minY, frame.midY, frame.maxY]
    for x in xs {
      for y in ys where !(x == frame.midX && y == frame.midY) {
        let handle = CALayer()
        handle.frame = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
        handle.backgroundColor = CGColor(gray: 1, alpha: 1)
        handle.borderColor = theme.body.cgColor
        handle.borderWidth = 1
        group.addSublayer(handle)
      }
    }
    return group
  }

  private func fadeIn(_ drawn: CALayer, at start: CFTimeInterval? = nil) {
    let fadeIn = CABasicAnimation(keyPath: "opacity")
    if let start {
      fadeIn.beginTime = start
      // Hidden until then.
      fadeIn.fillMode = .backwards
    }
    fadeIn.fromValue = 0
    fadeIn.toValue = 1
    fadeIn.duration = Tokens.Time.markFade
    fadeIn.timingFunction = Curves.easeOutTiming
    drawn.add(fadeIn, forKey: "fade")
  }

  /// The old look of a changed mark goes as its new look comes, so the change reads as one.
  private func fadeOut(_ old: CALayer, animated: Bool) {
    guard animated else {
      old.removeFromSuperlayer()
      return
    }
    CATransaction.begin()
    CATransaction.setCompletionBlock { old.removeFromSuperlayer() }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = old.presentation()?.opacity ?? old.opacity
    fade.toValue = 0
    fade.duration = Tokens.Time.markFade
    fade.timingFunction = Curves.easeOutTiming
    old.opacity = 0
    old.add(fade, forKey: "fade")
    CATransaction.commit()
  }

  /// The fills of the earlier pieces of the same picture (plan 98). A halo over one would show as a pale edge, round an
  /// eye or along a whisker, so it is left out there.
  static func behind(_ mark: Mark, in marks: [Mark]) -> [CGPath] {
    guard case .picture = mark.kind, let name = mark.tag?.name else { return [] }
    return marks.prefix { $0.serial != mark.serial }.flatMap { earlier -> [CGPath] in
      guard case .picture(let picture) = earlier.kind, earlier.tag?.name == name else { return [] }
      return picture.parts.filter { $0.fill != nil }.map(\.path)
    }
  }

  private func draw(_ mark: Mark, over behind: [CGPath] = []) -> CALayer {
    let group = CALayer()
    group.frame = bounds
    switch mark.kind {
    case .pointer:
      // A 10 pt dot in the orb's body with a 2 pt white ring and the ripple's glow.
      let dot = CALayer()
      dot.frame = mark.rect
      dot.cornerRadius = mark.rect.width / 2
      dot.backgroundColor = theme.body.cgColor
      dot.borderColor = CGColor(gray: 1, alpha: 1)
      dot.borderWidth = 2
      dot.shadowColor = theme.glow.cgColor
      dot.shadowOpacity = 0.9
      dot.shadowRadius = 8
      dot.shadowOffset = .zero
      group.addSublayer(dot)
    case .box:
      let box = CALayer()
      box.frame = mark.rect.insetBy(dx: -MarkGeometry.outset, dy: -MarkGeometry.outset)
      box.cornerRadius = MarkGeometry.boxRadius(for: box.frame)
      box.borderColor = theme.body.opacity(0.85).cgColor
      box.borderWidth = 2
      box.backgroundColor = theme.glow.opacity(0.12).cgColor
      group.addSublayer(box)
    case .sketch(let sketch):
      for stroke in sketch.strokes {
        let path = Self.path(stroke)
        let halo = strokeLayer(path, color: theme.halo(for: sketch.ink), width: MarkGeometry.haloWidth)
        let line = strokeLayer(path, color: theme.color(of: sketch.ink), width: MarkGeometry.strokeWidth)
        line.shadowColor = theme.color(of: sketch.ink).cgColor
        line.shadowOpacity = 0.45
        line.shadowRadius = 6
        line.shadowOffset = .zero
        // Each pair draws on together, one stroke after another.
        let pair = CALayer()
        pair.frame = bounds
        pair.setValue(SketchGeometry.duration(of: stroke), forKey: Self.durationKey)
        pair.addSublayer(halo)
        pair.addSublayer(line)
        group.addSublayer(pair)
      }
    case .picture(let picture):
      // A thin halo behind it all keeps a dark line readable on a dark screen; it comes last, once the picture is there.
      let halo = CALayer()
      halo.frame = bounds
      halo.name = Self.haloName
      for part in picture.parts {
        guard let ink = part.ink else { continue }
        halo.addSublayer(strokeLayer(part.path, color: theme.halo(for: ink).opacity(0.4), width: part.width + 2))
      }
      let covered = behind.filter { picture.bounds.intersects($0.boundingBoxOfPath) }
      if !covered.isEmpty {
        let clear = CAShapeLayer()
        clear.frame = bounds
        clear.path = covered.reduce(CGPath(rect: bounds, transform: nil)) { $0.subtracting($1) }
        halo.mask = clear
      }
      group.addSublayer(halo)
      // Back to front, each part once the one behind it is there. A picture keeps its own colours, so no glow.
      for part in picture.parts {
        let layer = CALayer()
        layer.frame = bounds
        layer.setValue(picture.duration(of: part), forKey: Self.durationKey)
        let path = part.path
        if let fill = part.fill {
          let shape = CAShapeLayer()
          shape.frame = bounds
          shape.path = path
          shape.fillColor = theme.color(of: fill).cgColor
          shape.strokeColor = nil
          layer.addSublayer(shape)
        }
        if let ink = part.ink {
          layer.addSublayer(strokeLayer(path, color: theme.color(of: ink), width: part.width))
        }
        group.addSublayer(layer)
      }
    case .note(let note):
      group.addSublayer(text(note, in: mark.rect))
    case .screenNote:
      // In its own panel (plan 24); the overlay never hands one to a stage.
      break
    }
    if let label = mark.label, !label.isEmpty { group.addSublayer(tag(label, under: mark.rect)) }
    return group
  }

  private static let durationKey = "sosia.duration"
  private static let haloName = "sosia.halo"

  private static func path(_ stroke: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    guard let first = stroke.first else { return path }
    path.move(to: first)
    for point in stroke.dropFirst() { path.addLine(to: point) }
    return path
  }

  private func strokeLayer(_ path: CGPath, color: RGBA, width: CGFloat) -> CAShapeLayer {
    let layer = CAShapeLayer()
    layer.frame = bounds
    layer.path = path
    layer.fillColor = nil
    layer.strokeColor = color.cgColor
    layer.lineWidth = width
    layer.lineCap = .round
    layer.lineJoin = .round
    return layer
  }

  /// Draws a sketch's strokes on in turn, each at its own pace, with the ease-out curve. Core Animation runs it in
  /// the render server: nothing here ticks per frame. Returns when all of it is there.
  private func drawOn(_ group: CALayer) -> CFTimeInterval {
    var start = CACurrentMediaTime()
    for pair in group.sublayers ?? [] where pair.name != Self.haloName {
      let duration = pair.value(forKey: Self.durationKey) as? Double ?? 0.3
      for case let shape as CAShapeLayer in pair.sublayers ?? [] {
        // A fill comes in as its outline is drawn round it.
        if shape.strokeColor == nil {
          let appear = CABasicAnimation(keyPath: "opacity")
          appear.fromValue = 0
          appear.toValue = 1
          appear.beginTime = start + duration / 2
          appear.duration = duration / 2
          appear.fillMode = .backwards
          shape.add(appear, forKey: "draw")
          continue
        }
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.beginTime = start
        draw.duration = duration
        draw.timingFunction = Curves.easeOutTiming
        // Hidden until its turn comes.
        draw.fillMode = .backwards
        shape.add(draw, forKey: "draw")
      }
      start += duration
    }
    for halo in group.sublayers ?? [] where halo.name == Self.haloName {
      let appear = CABasicAnimation(keyPath: "opacity")
      appear.fromValue = 0
      appear.toValue = 1
      appear.beginTime = start
      appear.duration = Tokens.Time.markFade
      appear.fillMode = .backwards
      halo.add(appear, forKey: "draw")
      return start + Tokens.Time.markFade
    }
    return start
  }

  /// Written text: SF Pro Rounded semibold in its ink, wrapped, with a soft halo round each letter.
  private func text(_ note: Note, in frame: CGRect) -> CALayer {
    let layer = CATextLayer()
    layer.frame = frame
    layer.string = NSAttributedString(
      string: note.text,
      attributes: [.font: NoteLayout.font(of: note), .foregroundColor: theme.color(of: note.ink).nsColor])
    layer.isWrapped = true
    layer.alignmentMode = note.isCentred ? .center : .left
    layer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    layer.shadowColor = theme.halo(for: note.ink).opacity(1).cgColor
    layer.shadowOpacity = 1
    layer.shadowRadius = 3
    layer.shadowOffset = .zero
    return layer
  }

  /// A small glass tag by the mark: padding 7 × 11, radius 13, 12.5 pt semibold.
  private func tag(_ text: String, under rect: CGRect) -> CALayer {
    let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    let words = String(text.prefix(60))
    let size = (words as NSString).size(withAttributes: [.font: font])
    let tag = CALayer()
    tag.frame = MarkGeometry.tag(
      CGSize(width: (size.width + 22).rounded(.up), height: (size.height + 14).rounded(.up)), for: rect, on: bounds)
    tag.cornerRadius = 13
    tag.backgroundColor = theme.window.opacity(0.92).cgColor
    tag.borderColor = theme.glassLine.cgColor
    tag.borderWidth = 0.5
    tag.shadowColor = theme.shadow.cgColor
    tag.shadowOpacity = 1
    tag.shadowRadius = 10
    tag.shadowOffset = CGSize(width: 0, height: -4)
    let label = CATextLayer()
    label.string = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: theme.ink.nsColor])
    label.alignmentMode = .center
    label.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    label.frame = CGRect(x: 11, y: 7, width: tag.frame.width - 22, height: size.height)
    tag.addSublayer(label)
    return tag
  }
}

/// The light round the thing waiting for Return (edge-look.md §1.5, §6.4): a 2 pt ring 3 pt outside the target,
/// radius 14, in the edge light's conic colours, turning with it, and a soft glow outside.
final class TargetRing {
  let layer = CALayer()
  private let gradient = CAGradientLayer()
  private let ringMask = CAShapeLayer()
  private let glow = CAShapeLayer()
  private let glowMask = CAShapeLayer()

  init() {
    layer.opacity = 0
    gradient.type = .conic
    gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
    // Stops: 0° clear, 60° glow, 120° body, 180° clear, 260° glow, 330° clear.
    gradient.locations = [0, 60, 120, 180, 260, 330, 360].map { NSNumber(value: $0 / 360.0) }
    ringMask.fillColor = nil
    ringMask.strokeColor = CGColor(gray: 0, alpha: 1)
    ringMask.lineWidth = 2
    gradient.mask = ringMask
    glow.fillColor = nil
    glow.lineWidth = 2
    glow.shadowOffset = .zero
    glow.shadowRadius = 17
    glow.shadowOpacity = 1
    // The glow is outside the ring only, as CSS's box-shadow is: the inside is masked off.
    glowMask.fillRule = .evenOdd
    glowMask.fillColor = CGColor(gray: 0, alpha: 1)
    glow.mask = glowMask
    layer.addSublayer(glow)
    layer.addSublayer(gradient)
  }

  func apply(_ theme: Theme) {
    without {
      let clear = theme.glow.opacity(0).cgColor
      gradient.colors = [clear, theme.glow.cgColor, theme.body.cgColor, clear, theme.glow.cgColor, clear, clear]
      glow.strokeColor = theme.glow.opacity(0.55).cgColor
      glow.shadowColor = theme.glow.opacity(0.55).cgColor
    }
  }

  /// Rings `target` (local points), or hides when nil.
  func show(around target: CGRect?) {
    guard let target else {
      without { layer.opacity = 0 }
      return
    }
    // The mockup's ring: from 1 to 3 pt outside the target, 14 pt round its outer edge. Its glow is the target's
    // own box-shadow (0 0 34px 2px): from the target's edge outwards.
    let outer = target.insetBy(dx: -MarkGeometry.outset, dy: -MarkGeometry.outset)
    let room: CGFloat = 60
    without {
      layer.frame = outer.insetBy(dx: -room, dy: -room)
      let ring = CGRect(origin: CGPoint(x: room, y: room), size: outer.size)
      let inner = ring.insetBy(dx: MarkGeometry.outset, dy: MarkGeometry.outset)
      gradient.frame = layer.bounds
      ringMask.frame = layer.bounds
      ringMask.path = CGPath(
        roundedRect: ring.insetBy(dx: 1, dy: 1), cornerWidth: 13, cornerHeight: 13, transform: nil)
      glow.frame = layer.bounds
      glow.path = CGPath(roundedRect: inner.insetBy(dx: -1, dy: -1), cornerWidth: 12, cornerHeight: 12, transform: nil)
      glowMask.frame = layer.bounds
      let mask = CGMutablePath()
      mask.addRect(layer.bounds)
      mask.addRoundedRect(in: inner, cornerWidth: 11, cornerHeight: 11)
      glowMask.path = mask
      layer.opacity = 1
    }
  }

  /// Turns the colours to start at `degrees`, clockwise from 12 o'clock, as the edge light does.
  func turn(to degrees: Double) {
    let radians = degrees * .pi / 180
    // Unit coordinates are y up here: 12 o'clock is +y.
    without {
      gradient.endPoint = CGPoint(x: 0.5 + 0.5 * sin(radians), y: 0.5 + 0.5 * cos(radians))
    }
  }
}
