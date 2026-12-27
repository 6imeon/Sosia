import CoreGraphics
import Foundation

/// SVG path data as lines (plan 97): what a model writes best when it draws. Every command of SVG 1.1 is read: M, L, H, V,
/// C, S, Q, T, A and Z, absolute and relative.
nonisolated struct SVGPath: Equatable, Sendable {
  struct Line: Equatable, Sendable {
    var points: [CGPoint]
    /// Its end is joined to its start.
    var isClosed: Bool

    /// Whether it ends where it began, however that was said.
    var meets: Bool { isClosed || points.first == points.last }
  }

  var lines: [Line] = []

  /// The most commands in one path, and the furthest a number may be from nought.
  static let commandLimit = 400
  static let farthest = 100_000.0
  /// Straight steps to one curve: under a third of a point off, for any curve that fits on a screen.
  private static let steps = 32

  struct Bad: Error, Equatable { var words: String }

  init(_ text: String) throws(Bad) {
    var reader = Reader(text)
    var at = CGPoint.zero
    var start = CGPoint.zero
    var current: [CGPoint] = []
    // The last curve's second handle, which S and T bend on from, and which of the two it was.
    var handle: (point: CGPoint, isCubic: Bool)?
    var command: Character?
    var count = 0

    func finish(closed: Bool) {
      if current.count > 1 { lines.append(Line(points: current, isClosed: closed)) }
      current = []
    }
    func open() { if current.isEmpty { current = [at] } }

    while !reader.isAtEnd {
      if let letter = reader.command() {
        command = letter
      } else if command == nil || command == "Z" || command == "z" {
        throw Bad(words: "a path starts with M and has a letter before its numbers")
      }
      guard let letter = command else { break }
      count += 1
      guard count <= Self.commandLimit else { throw Bad(words: "a path has at most \(Self.commandLimit) commands") }
      guard count > 1 || letter == "M" || letter == "m" else { throw Bad(words: "a path starts with M") }
      let isRelative = letter.isLowercase
      let from = at
      func point() throws(Bad) -> CGPoint {
        let (x, y) = (try reader.number(), try reader.number())
        return isRelative ? CGPoint(x: from.x + x, y: from.y + y) : CGPoint(x: x, y: y)
      }
      func mirrored(isCubic: Bool) -> CGPoint {
        guard let handle, handle.isCubic == isCubic else { return from }
        return CGPoint(x: 2 * from.x - handle.point.x, y: 2 * from.y - handle.point.y)
      }
      var next: (point: CGPoint, isCubic: Bool)?
      switch letter.uppercased() {
      case "M":
        finish(closed: false)
        at = try point()
        start = at
        // More pairs after a move are lines.
        command = isRelative ? "l" : "L"
      case "L":
        open()
        at = try point()
        current.append(at)
      case "H":
        open()
        let x = try reader.number()
        at.x = isRelative ? at.x + x : x
        current.append(at)
      case "V":
        open()
        let y = try reader.number()
        at.y = isRelative ? at.y + y : y
        current.append(at)
      case "C", "S":
        open()
        let a = letter.uppercased() == "C" ? try point() : mirrored(isCubic: true)
        let b = try point()
        at = try point()
        current += Self.cubic(from, a, b, at)
        next = (b, true)
      case "Q", "T":
        open()
        let a = letter.uppercased() == "Q" ? try point() : mirrored(isCubic: false)
        at = try point()
        // The same curve, said with two handles.
        func third(_ end: CGPoint) -> CGPoint {
          CGPoint(x: end.x + (a.x - end.x) * 2 / 3, y: end.y + (a.y - end.y) * 2 / 3)
        }
        current += Self.cubic(from, third(from), third(at), at)
        next = (a, false)
      case "A":
        open()
        let radii = CGSize(width: abs(try reader.number()), height: abs(try reader.number()))
        let turn = try reader.number() * .pi / 180
        let (isLarge, isSweep) = (try reader.flag(), try reader.flag())
        at = try point()
        current += Self.arc(from, at, radii, turn: turn, isLarge: isLarge, isSweep: isSweep)
      case "Z":
        if current.last != start { current.append(start) }
        finish(closed: true)
        at = start
      default: throw Bad(words: "“\(letter)” isn't a path command")
      }
      handle = next
    }
    finish(closed: false)
    guard !lines.isEmpty else { throw Bad(words: "the path draws nothing") }
  }

  private static func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> [CGPoint] {
    (1...steps).map { step in
      let t = CGFloat(step) / CGFloat(steps)
      let u = 1 - t
      let (a, b, c, d) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
      return CGPoint(
        x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }
  }

  /// SVG's arc from one end to the other, by its centre (SVG 1.1, appendix F.6).
  private static func arc(
    _ from: CGPoint, _ to: CGPoint, _ radii: CGSize, turn: CGFloat, isLarge: Bool, isSweep: Bool
  ) -> [CGPoint] {
    guard radii.width > 0, radii.height > 0, from != to else { return [to] }
    let (cosine, sine) = (cos(turn), sin(turn))
    let (dx, dy) = ((from.x - to.x) / 2, (from.y - to.y) / 2)
    let (x, y) = (cosine * dx + sine * dy, -sine * dx + cosine * dy)
    var (rx, ry) = (radii.width, radii.height)
    // Radii too small to reach are made just big enough.
    let short = x * x / (rx * rx) + y * y / (ry * ry)
    if short > 1 { (rx, ry) = (rx * short.squareRoot(), ry * short.squareRoot()) }
    let under = rx * rx * y * y + ry * ry * x * x
    let scale = max(0, (rx * rx * ry * ry - under) / under).squareRoot() * (isLarge == isSweep ? -1 : 1)
    let (cx, cy) = (scale * rx * y / ry, -scale * ry * x / rx)
    let centre = CGPoint(
      x: cosine * cx - sine * cy + (from.x + to.x) / 2, y: sine * cx + cosine * cy + (from.y + to.y) / 2)
    let first = atan2((y - cy) / ry, (x - cx) / rx)
    var sweep = atan2((-y - cy) / ry, (-x - cx) / rx) - first
    if isSweep, sweep < 0 { sweep += 2 * .pi }
    if !isSweep, sweep > 0 { sweep -= 2 * .pi }
    let count = max(4, Int((abs(sweep) / (2 * .pi) * 64).rounded(.up)))
    return (1...count).map { step in
      guard step < count else { return to }
      let angle = first + sweep * CGFloat(step) / CGFloat(count)
      let (px, py) = (rx * cos(angle), ry * sin(angle))
      return CGPoint(x: centre.x + cosine * px - sine * py, y: centre.y + sine * px + cosine * py)
    }
  }

  /// Letters and numbers one at a time: "M10-5.5.5" is three numbers after its letter, and an arc's flags may touch
  /// what follows them.
  private struct Reader {
    private let text: [Character]
    private var index = 0

    init(_ text: String) { self.text = Array(text) }

    var isAtEnd: Bool { !text[index...].contains { !$0.isWhitespace && $0 != "," } }

    private mutating func skip() {
      while index < text.count, text[index].isWhitespace || text[index] == "," { index += 1 }
    }

    mutating func command() -> Character? {
      skip()
      guard index < text.count, text[index].isLetter else { return nil }
      defer { index += 1 }
      return text[index]
    }

    mutating func flag() throws(Bad) -> Bool {
      skip()
      guard index < text.count, text[index] == "0" || text[index] == "1" else {
        throw Bad(words: "an arc's flags are 0 or 1")
      }
      defer { index += 1 }
      return text[index] == "1"
    }

    mutating func number() throws(Bad) -> Double {
      skip()
      let start = index
      if index < text.count, "+-".contains(text[index]) { index += 1 }
      digits()
      if index < text.count, text[index] == "." {
        index += 1
        digits()
      }
      if index < text.count, "eE".contains(text[index]) {
        let before = index
        index += 1
        if index < text.count, "+-".contains(text[index]) { index += 1 }
        let power = index
        digits()
        if index == power { index = before }
      }
      guard let number = Double(String(text[start..<index])), number.isFinite, abs(number) <= farthest else {
        throw Bad(words: "a number is missing or too big in the path")
      }
      return number
    }

    private mutating func digits() {
      while index < text.count, text[index].isASCII, text[index].isNumber { index += 1 }
    }
  }
}
