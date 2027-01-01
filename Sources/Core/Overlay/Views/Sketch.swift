import AppKit

/// A colour the model may draw or write in (docs/research/draw-write-transcript.md §3.2): one of eight names, or any
/// hex colour (plan 27). Blue is the orb's body; the other names are macOS's system colours in their dark-mode
/// values, bright enough on light and dark backgrounds.
nonisolated public struct Ink: Sendable, Hashable, CustomStringConvertible {
  /// The name, or the hex as `#RRGGBB` (or `#RRGGBBAA` when not opaque), upper case.
  public let rawValue: String
  /// Nil for blue, which follows the theme.
  let fixed: RGBA?

  private init(name: String, _ fixed: RGBA?) {
    rawValue = name
    self.fixed = fixed
  }

  public static let blue = Ink(name: "blue", nil)
  public static let red = Ink(name: "red", RGBA(0xFF453A))
  public static let orange = Ink(name: "orange", RGBA(0xFF9F0A))
  public static let yellow = Ink(name: "yellow", RGBA(0xFFD60A))
  public static let green = Ink(name: "green", RGBA(0x30D158))
  public static let purple = Ink(name: "purple", RGBA(0xBF5AF2))
  public static let white = Ink(name: "white", RGBA(0xFFFFFF))
  public static let black = Ink(name: "black", RGBA(0x1C1C1E))

  /// The colours with names.
  public static let allCases: [Ink] = [.blue, .red, .orange, .yellow, .green, .purple, .white, .black]

  /// A name, in any case, or `#RGB`, `#RRGGBB` or `#RRGGBBAA`; nil for anything else.
  public init?(rawValue: String) {
    let text = rawValue.trimmingCharacters(in: .whitespaces)
    if let named = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(text) == .orderedSame }) {
      self = named
      return
    }
    guard text.hasPrefix("#") else { return nil }
    var digits = String(text.dropFirst())
    if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
    guard digits.count == 6 || digits.count == 8, digits.allSatisfy(\.isHexDigit),
      let value = UInt64(digits, radix: 16)
    else { return nil }
    let alpha = digits.count == 8 ? Double(value & 255) / 255 : 1
    let rgb = UInt32(digits.count == 8 ? value >> 8 : value)
    let colour = RGBA(rgb, alpha: alpha)
    self.init(name: "#" + (alpha < 1 ? digits : String(digits.prefix(6))).uppercased(), colour)
  }

  public var description: String { rawValue }

  /// As `#RRGGBB` for another app, less any see-through; blue is the day theme's.
  public var hex: String {
    let colour = fixed ?? Theme.day.body
    let digits = [colour.red, colour.green, colour.blue].map { part in
      let byte = String(Int((part * 255).rounded()), radix: 16)
      return byte.count == 1 ? "0" + byte : byte
    }
    return "#" + digits.joined()
  }

  public static func == (a: Ink, b: Ink) -> Bool { a.rawValue == b.rawValue }
  public func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}

/// Something to draw on the screen, in AX (Quartz) coordinates, as the tools give it.
nonisolated public struct Drawing: Sendable, Equatable {
  public enum Shape: Sendable, Equatable {
    /// An arrow whose head points at `head`: a point, or just outside a rect. Without a tail it comes from up and to
    /// the left.
    case arrow(head: Target, tail: CGPoint?)
    case circle(CGRect)
    case underline(CGRect)
    case tick(CGRect)
    case cross(CGRect)
    /// A line through 2 to 50 points.
    case line([CGPoint])
    /// A whole picture (plan 97).
    case picture([PicturePart])
  }

  public enum Target: Sendable, Equatable {
    case point(CGPoint)
    case rect(CGRect)
  }

  public var shape: Shape
  public var ink: Ink
  /// Written at an arrow's tail, by a line's middle, or under other shapes.
  public var label: String?
  /// Its label goes by an arrow's middle instead, clear of these: an arrow between a diagram's boxes (plan 122).
  public var labelClears: Clear?
  public var sticky: Bool
  /// Its id and name, so it can be changed later (plan 14).
  public var tag: MarkTag?

  /// What a label keeps off: a diagram's boxes and its other arrows.
  public struct Clear: Sendable, Equatable {
    public var boxes: [CGRect]
    public var lines: [[CGPoint]]

    public init(boxes: [CGRect], lines: [[CGPoint]]) {
      self.boxes = boxes
      self.lines = lines
    }
  }

  public init(
    _ shape: Shape, ink: Ink = .blue, label: String? = nil, labelClears: Clear? = nil, sticky: Bool = false,
    tag: MarkTag? = nil
  ) {
    self.shape = shape
    self.ink = ink
    self.label = label
    self.labelClears = labelClears
    self.sticky = sticky
    self.tag = tag
  }

  /// What the shape is called, for the list of marks.
  var made: String {
    switch shape {
    case .arrow: "arrow"
    case .circle: "circle"
    case .underline: "underline"
    case .tick: "tick"
    case .cross: "cross"
    case .line: "line"
    case .picture: "picture"
    }
  }
}

/// One part of a picture (plan 97): lines sharing an outline and a fill. In the coordinates of what holds it.
nonisolated public struct PicturePart: Sendable, Equatable {
  public var lines: [[CGPoint]]
  /// The outline's colour; nil for none.
  public var ink: Ink?
  /// What it is filled with; nil for nothing.
  public var fill: Ink?
  public var width: CGFloat

  public init(_ lines: [[CGPoint]], ink: Ink?, fill: Ink? = nil, width: CGFloat = 2) {
    self.lines = lines
    self.ink = ink
    self.fill = fill
    self.width = width
  }

  func mapped(_ change: (CGPoint) -> CGPoint) -> PicturePart {
    PicturePart(lines.map { $0.map(change) }, ink: ink, fill: fill, width: width)
  }

  var path: CGPath {
    let path = CGMutablePath()
    for line in lines where line.count > 1 {
      path.addLines(between: line)
      if line.first == line.last { path.closeSubpath() }
    }
    return path
  }
}

/// A picture as the overlay keeps it: its parts, back to front, in AppKit points.
nonisolated struct Picture: Equatable, Sendable {
  var parts: [PicturePart]

  /// Round everything drawn, the lines' own widths too.
  var bounds: CGRect {
    parts.reduce(.null) { all, part in
      let path = part.path
      guard !path.isEmpty else { return all }
      let room = part.ink == nil ? 0 : part.width / 2
      return all.union(path.boundingBoxOfPath.insetBy(dx: -room, dy: -room))
    }
  }

  func offsetBy(dx: CGFloat, dy: CGFloat) -> Picture {
    Picture(parts: parts.map { $0.mapped { CGPoint(x: $0.x + dx, y: $0.y + dy) } })
  }

  /// The same but for rounding: a picture that only moved.
  func isSame(as other: Picture) -> Bool {
    parts.count == other.parts.count
      && zip(parts, other.parts).allSatisfy { a, b in
        a.ink == b.ink && a.fill == b.fill && a.width == b.width && a.lines.count == b.lines.count
          && zip(a.lines, b.lines).allSatisfy { one, two in
            one.count == two.count && zip(one, two).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 0.01 }
          }
      }
  }

  /// The longest a whole picture takes to draw itself on, in seconds.
  static let longest = 6.0

  /// How long a part takes to draw on: its lines at a sketch's pace, quicker when the picture has many.
  func duration(of part: PicturePart) -> Double {
    let all = parts.reduce(0) { $0 + Self.pace($1) }
    return Self.pace(part) * min(1, Self.longest / max(all, 0.01))
  }

  private static func pace(_ part: PicturePart) -> Double {
    SketchGeometry.duration(of: part.lines.max { SketchGeometry.length($0) < SketchGeometry.length($1) } ?? [])
  }
}

/// Text to put on the screen, in AX (Quartz) coordinates.
nonisolated public struct Writing: Sendable, Equatable {
  public enum Place: Sendable, Equatable {
    /// The text's top left corner.
    case at(CGPoint)
    /// Under the rect, left-aligned, or over it when there is no room below.
    case beside(CGRect)
    /// In the middle of the rect, on one line: a word of a picture.
    case centred(in: CGRect)
    /// In the middle of a shape and inside it, on as many lines as it takes, smaller if need be: a diagram box's label
    /// (plans 20 and 122).
    case inside(CGRect, Outline)
  }

  public enum Outline: Sendable, Equatable {
    case box, ellipse, diamond
  }

  public enum Size: String, Sendable, CaseIterable {
    case small, medium, large

    var points: CGFloat {
      switch self {
      case .small: 15
      case .medium: 20
      case .large: 28
      }
    }
  }

  public var text: String
  public var place: Place
  public var ink: Ink
  public var size: Size
  /// The font, bold, italic and size in points the owner asked for (plan 27).
  public var style: MarkTextStyle
  public var sticky: Bool
  /// Its id and name, so it can be changed later (plan 14).
  public var tag: MarkTag?

  /// The most characters written: longer text is cut.
  public static let limit = 200

  public init(
    _ text: String, place: Place, ink: Ink = .blue, size: Size = .medium, style: MarkTextStyle = MarkTextStyle(),
    sticky: Bool = false, tag: MarkTag? = nil
  ) {
    self.text = String(text.prefix(Self.limit))
    self.place = place
    self.ink = ink
    self.size = size
    self.style = style
    self.sticky = sticky
    self.tag = tag
  }
}

/// A drawing as strokes: polylines in AppKit points, drawn in order.
nonisolated struct Sketch: Equatable, Sendable {
  var strokes: [[CGPoint]]
  var ink: Ink

  var bounds: CGRect {
    let points = strokes.flatMap { $0 }
    guard let first = points.first else { return .null }
    return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
  }

  func offsetBy(dx: CGFloat, dy: CGFloat) -> Sketch {
    Sketch(strokes: strokes.map { $0.map { CGPoint(x: $0.x + dx, y: $0.y + dy) } }, ink: ink)
  }
}

/// Shapes into strokes (draw-write-transcript.md §3.1). Pure and in AppKit points (y up), so it is tested without a
/// display. A small drift, from the mark's serial, gives circles and arrows a drawn feel and redraws the same.
nonisolated enum SketchGeometry {
  /// A circle sits this far outside what it rings.
  static let circlePad: CGFloat = 10
  /// An arrow's head stops this far outside a rect it points at.
  static let arrowGap: CGFloat = 6
  /// An arrow with no tail comes from this far up and to the left.
  static let arrowReach = CGSize(width: 110, height: 90)
  static let barb: CGFloat = 16
  static let barbAngle: CGFloat = 28 * .pi / 180
  /// How far a circle's radius drifts, as a share of it.
  static let drift: CGFloat = 0.03

  /// The point an arrow aims at, and where its tail is: given, or up and to the left, turned round to stay on
  /// `screen`.
  static func arrow(head target: Drawing.Target, tail given: CGPoint?, screen: CGRect, seed: Int) -> [[CGPoint]] {
    let aim: CGPoint
    switch target {
    case .point(let point): aim = point
    case .rect(let rect): aim = CGPoint(x: rect.midX, y: rect.midY)
    }
    let tail = given ?? defaultTail(for: target, screen: screen)
    var head = aim
    if case .rect(let rect) = target {
      head = exit(from: aim, towards: tail, of: rect.insetBy(dx: -arrowGap, dy: -arrowGap)) ?? aim
    }
    let length = hypot(head.x - tail.x, head.y - tail.y)
    guard length > 1 else { return [] }
    // A gentle bend: the control point is lifted off the middle by a tenth of the length, to one side or the other.
    let side: CGFloat = seed.isMultiple(of: 2) ? 1 : -1
    let normal = CGPoint(x: -(head.y - tail.y) / length, y: (head.x - tail.x) / length)
    let control = CGPoint(
      x: (head.x + tail.x) / 2 + normal.x * length * 0.1 * side,
      y: (head.y + tail.y) / 2 + normal.y * length * 0.1 * side)
    // Clamped before the conversion: a huge length would trap `Int(_:)`.
    let samples = Int(max(8, min(40, length / 12)))
    let shaft = (0...samples).map { quadratic(tail, control, head, t: CGFloat($0) / CGFloat(samples)) }
    // The barbs follow the curve's direction at the head.
    let dx = head.x - control.x
    let dy = head.y - control.y
    let span = max(hypot(dx, dy), 0.0001)
    let back = CGPoint(x: -dx / span, y: -dy / span)
    let left = rotate(back, by: barbAngle)
    let right = rotate(back, by: -barbAngle)
    let barbs = [
      CGPoint(x: head.x + left.x * barb, y: head.y + left.y * barb), head,
      CGPoint(x: head.x + right.x * barb, y: head.y + right.y * barb),
    ]
    return [shaft, barbs]
  }

  /// Up and to the left of the target; flipped across when that would leave the screen.
  static func defaultTail(for target: Drawing.Target, screen: CGRect) -> CGPoint {
    let corner: CGPoint
    switch target {
    case .point(let point): corner = point
    case .rect(let rect): corner = CGPoint(x: rect.minX, y: rect.maxY)
    }
    let room = screen.insetBy(dx: 20, dy: 20)
    var tail = CGPoint(x: corner.x - arrowReach.width, y: corner.y + arrowReach.height)
    if tail.x < room.minX {
      let right = if case .rect(let rect) = target { rect.maxX } else { corner.x }
      tail.x = right + arrowReach.width
    }
    if tail.y > room.maxY {
      let bottom = if case .rect(let rect) = target { rect.minY } else { corner.y }
      tail.y = bottom - arrowReach.height
    }
    return tail
  }

  /// Where the segment from `inside` (in the rect) towards `outside` leaves the rect; nil if `outside` is in it too.
  static func exit(from inside: CGPoint, towards outside: CGPoint, of rect: CGRect) -> CGPoint? {
    guard !rect.contains(outside) else { return nil }
    let dx = outside.x - inside.x
    let dy = outside.y - inside.y
    var t: CGFloat = 1
    if dx > 0 { t = min(t, (rect.maxX - inside.x) / dx) }
    if dx < 0 { t = min(t, (rect.minX - inside.x) / dx) }
    if dy > 0 { t = min(t, (rect.maxY - inside.y) / dy) }
    if dy < 0 { t = min(t, (rect.minY - inside.y) / dy) }
    return CGPoint(x: inside.x + dx * t, y: inside.y + dy * t)
  }

  /// An ellipse round the rect that clears its corners, from about 200° on for 380°, so its ends overlap as a pen's
  /// would.
  static func circle(around rect: CGRect, seed: Int) -> [[CGPoint]] {
    let a = rect.width / 2 * 2.squareRoot() + circlePad
    let b = rect.height / 2 * 2.squareRoot() + circlePad
    let start = (200 + CGFloat(seed % 20)) * .pi / 180
    let sweep: CGFloat = 380 * .pi / 180
    let phase = CGFloat(seed % 360) * .pi / 180
    let steps = 72
    let points = (0...steps).map { step -> CGPoint in
      let angle = start + sweep * CGFloat(step) / CGFloat(steps)
      let wobble = 1 + drift * sin(2 * angle + phase)
      return CGPoint(x: rect.midX + a * wobble * cos(angle), y: rect.midY + b * wobble * sin(angle))
    }
    return [points]
  }

  /// A line 4 pt under the rect, from its left edge to its right, sagging a little in the middle.
  static func underline(_ rect: CGRect) -> [[CGPoint]] {
    let y = rect.minY - 4
    let sag = min(4, rect.width * 0.02)
    let steps = 16
    let points = (0...steps).map { step -> CGPoint in
      let t = CGFloat(step) / CGFloat(steps)
      return CGPoint(x: rect.minX + rect.width * t, y: y - sag * sin(t * .pi))
    }
    return [points]
  }

  /// The size of a tick or cross for a target: 80 % of its shorter side, from 20 to 48 pt.
  static func markSize(for rect: CGRect) -> CGFloat {
    min(48, max(20, min(rect.width, rect.height) * 0.8))
  }

  /// Two strokes, short then long, meeting at the bottom.
  static func tick(in rect: CGRect) -> [[CGPoint]] {
    let s = markSize(for: rect)
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let bottom = CGPoint(x: c.x - 0.12 * s, y: c.y - 0.3 * s)
    return [
      [CGPoint(x: c.x - 0.42 * s, y: c.y + 0.02 * s), bottom],
      [bottom, CGPoint(x: c.x + 0.45 * s, y: c.y + 0.38 * s)],
    ]
  }

  static func cross(in rect: CGRect) -> [[CGPoint]] {
    let h = markSize(for: rect) / 2
    let c = CGPoint(x: rect.midX, y: rect.midY)
    return [
      [CGPoint(x: c.x - h, y: c.y + h), CGPoint(x: c.x + h, y: c.y - h)],
      [CGPoint(x: c.x + h, y: c.y + h), CGPoint(x: c.x - h, y: c.y - h)],
    ]
  }

  /// One smooth stroke through the points (Catmull–Rom), keeping both ends where they were given.
  static func line(through points: [CGPoint]) -> [[CGPoint]] {
    guard points.count > 2 else { return points.count == 2 ? [points] : [] }
    var out: [CGPoint] = [points[0]]
    for index in 0..<(points.count - 1) {
      let p0 = points[max(index - 1, 0)]
      let p1 = points[index]
      let p2 = points[index + 1]
      let p3 = points[min(index + 2, points.count - 1)]
      for step in 1...8 {
        out.append(catmullRom(p0, p1, p2, p3, t: CGFloat(step) / 8))
      }
    }
    return [out]
  }

  static func quadratic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, t: CGFloat) -> CGPoint {
    let u = 1 - t
    return CGPoint(
      x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x, y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y)
  }

  static func catmullRom(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, t: CGFloat) -> CGPoint {
    let t2 = t * t
    let t3 = t2 * t
    func axis(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
      0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
    }
    return CGPoint(x: axis(p0.x, p1.x, p2.x, p3.x), y: axis(p0.y, p1.y, p2.y, p3.y))
  }

  static func rotate(_ v: CGPoint, by angle: CGFloat) -> CGPoint {
    CGPoint(x: v.x * cos(angle) - v.y * sin(angle), y: v.x * sin(angle) + v.y * cos(angle))
  }

  /// The length of a stroke, for its pace.
  static func length(_ stroke: [CGPoint]) -> CGFloat {
    zip(stroke, stroke.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
  }

  /// How long a stroke takes to draw: its length at 1,400 pt/s, from 0.16 to 0.6 s.
  static func duration(of stroke: [CGPoint]) -> Double {
    min(0.6, max(0.16, Double(length(stroke)) / 1400))
  }
}

/// Where written text goes and how big it is (draw-write-transcript.md §4). Pure but for font metrics.
nonisolated enum NoteLayout {
  /// Text wraps at this width.
  static let maxWidth: CGFloat = 360
  /// The gap between a target and text placed beside it.
  static let gap: CGFloat = 8

  /// SF Pro Rounded semibold, or the owner's choice (plan 27).
  static func font(of note: Note) -> NSFont {
    FontChoice.font(note.style, size: note.points, weight: .semibold, design: .rounded)
  }

  /// The text's size when wrapped at `maxWidth`.
  static func size(of text: String, _ size: Writing.Size) -> CGSize {
    self.size(of: Note(text: text, size: size, ink: .blue))
  }

  /// The text's size, wrapped at its own `wrap` or `maxWidth`, and never wider than `room`. A size in points grows the
  /// wrap with it (plan 27); the size words wrap as they always have.
  static func size(of note: Note, within room: CGFloat = .infinity) -> CGSize {
    let attributed = NSAttributedString(string: note.text, attributes: [.font: font(of: note)])
    let wrap = min(note.wrap ?? usualWrap(note), max(room - 2, note.points), widest)
    let bounds = attributed.boundingRect(
      with: CGSize(width: wrap, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
    return CGSize(width: ceil(bounds.width) + 2, height: ceil(bounds.height) + 2)
  }

  static func usualWrap(_ note: Note) -> CGFloat {
    maxWidth * (note.style.points == nil ? 1 : max(1, note.points / Writing.Size.medium.points))
  }

  /// Wider than any line: the text system is not asked to measure within infinity.
  private static let widest: CGFloat = 1_000_000

  /// The writing at the largest size up to its own whose text fits `room` (AppKit, the screen less a margin),
  /// stepping down by a tenth, to 6 pt at least (plan 27). Fitting starts again from the owner's size each time,
  /// so shorter words grow back. Words inside a shape fit that instead.
  static func fitted(_ note: Note, in room: CGSize) -> Note {
    if let shape = note.inside { return fitted(note, inside: shape) }
    var note = note
    note.shrunk = nil
    guard room.width > 0, room.height > 0 else { return note }
    var points = min(note.asked, room.height)
    note.shrunk = points < note.asked ? points : nil
    while size(of: note, within: room.width).height > room.height, points > FontChoice.smallest {
      points = max(FontChoice.smallest, (points * 0.9).rounded(.down))
      note.shrunk = points
    }
    return note
  }

  /// The text's frame (AppKit), kept on `screen`. `topLeft` and `target` are AppKit too.
  static func frame(size: CGSize, at topLeft: CGPoint, screen: CGRect) -> CGRect {
    keep(CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height), on: screen)
  }

  /// Under `target`, left-aligned; over it when there is no room below.
  static func frame(size: CGSize, beside target: CGRect, screen: CGRect) -> CGRect {
    var frame = CGRect(
      x: target.minX, y: target.minY - gap - size.height, width: size.width, height: size.height)
    if frame.minY < screen.minY + gap { frame.origin.y = target.maxY + gap }
    return keep(frame, on: screen)
  }

  /// In the middle of `target`.
  static func frame(size: CGSize, centredIn target: CGRect, screen: CGRect) -> CGRect {
    keep(
      CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height),
      on: screen)
  }

  /// Text under a drawing, centred on it.
  static func frame(size: CGSize, under bounds: CGRect, screen: CGRect) -> CGRect {
    frame(size: size, beside: bounds.insetBy(dx: (bounds.width - size.width) / 2, dy: 0), screen: screen)
  }

  /// Text at an arrow's tail: centred on it, on the side away from the head.
  static func frame(size: CGSize, atTail tail: CGPoint, head: CGPoint, screen: CGRect) -> CGRect {
    let y = tail.y >= head.y ? tail.y + gap : tail.y - gap - size.height
    return keep(CGRect(x: tail.x - size.width / 2, y: y, width: size.width, height: size.height), on: screen)
  }

  /// Moved, not cut, to stay inside the screen (less a margin).
  static func keep(_ frame: CGRect, on screen: CGRect) -> CGRect {
    let room = screen.insetBy(dx: gap, dy: gap)
    var frame = frame
    frame.origin.x = min(max(frame.minX, room.minX), max(room.minX, room.maxX - frame.width))
    frame.origin.y = min(max(frame.minY, room.minY), max(room.minY, room.maxY - frame.height))
    return frame
  }
}
