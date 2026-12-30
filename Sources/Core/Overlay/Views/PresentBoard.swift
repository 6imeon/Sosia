import SwiftUI

/// A diagram on a board of its own, in place of what is presented (plan 113). Boxes are where they were laid out, in any
/// measure: all of it is shown as big as fits.
nonisolated public struct PresentBoard: Equatable, Sendable {
  public enum Shape: Sendable { case box, ellipse, diamond }
  public enum Hue: Sendable { case plain, blue, teal, green, yellow, orange, red, violet }

  public struct Box: Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var hue: Hue
    public var shape: Shape
    public var frame: CGRect

    public init(id: String, label: String, hue: Hue = .plain, shape: Shape = .box, frame: CGRect) {
      (self.id, self.label, self.hue, self.shape, self.frame) = (id, label, hue, shape, frame)
    }
  }

  public struct Link: Equatable, Sendable, Identifiable {
    public var from: String
    public var to: String
    public var label: String?
    public var id: String { "\(from)→\(to)" }

    public init(from: String, to: String, label: String? = nil) {
      (self.from, self.to, self.label) = (from, to, label)
    }
  }

  public var boxes: [Box]
  public var links: [Link]

  public init(boxes: [Box], links: [Link]) { (self.boxes, self.links) = (boxes, links) }

  /// How much bigger than laid out it may get: one box alone doesn't fill the wall.
  static let mostGrown: CGFloat = 1.9
  /// Room for the bar below, and a margin all round, by the screen's size.
  static let margin = CGSize(width: 0.07, height: 0.13)

  /// As big as fits on a screen, in its middle.
  func fitted(in size: CGSize) -> (board: PresentBoard, scale: CGFloat) {
    guard let first = boxes.first else { return (self, 1) }
    let bounds = boxes.dropFirst().reduce(first.frame) { $0.union($1.frame) }
    let room = CGSize(
      width: size.width * (1 - 2 * Self.margin.width), height: size.height * (1 - 2 * Self.margin.height))
    let scale = min(Self.mostGrown, room.width / max(bounds.width, 1), room.height / max(bounds.height, 1))
    var board = self
    for index in boxes.indices {
      let frame = boxes[index].frame
      board.boxes[index].frame = CGRect(
        x: size.width / 2 + (frame.minX - bounds.midX) * scale, y: size.height / 2 + (frame.minY - bounds.midY) * scale,
        width: frame.width * scale, height: frame.height * scale)
    }
    return (board, scale)
  }

  /// An arrow from one box's edge to another's: straight, or round what is between them.
  struct Route: Equatable {
    var start: CGPoint
    var bend: CGPoint?
    var end: CGPoint

    /// Where its words go.
    var middle: CGPoint {
      guard let bend else { return CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2) }
      return CGPoint(x: (start.x + 2 * bend.x + end.x) / 4, y: (start.y + 2 * bend.y + end.y) / 4)
    }
  }

  func route(_ link: Link) -> Route? {
    guard let from = boxes.first(where: { $0.id == link.from }), let to = boxes.first(where: { $0.id == link.to })
    else {
      return nil
    }
    let (a, b) = (CGPoint(x: from.frame.midX, y: from.frame.midY), CGPoint(x: to.frame.midX, y: to.frame.midY))
    let gap = from.frame.height * 0.1
    let isInTheWay = boxes.contains { box in
      box.id != from.id && box.id != to.id && Self.crosses(a, b, box.frame.insetBy(dx: -gap, dy: -gap))
    }
    guard isInTheWay else {
      return Route(start: Self.edge(of: from, towards: b, gap), bend: nil, end: Self.edge(of: to, towards: a, gap))
    }
    let length = max(hypot(b.x - a.x, b.y - a.y), 1)
    // On the side with fewer boxes; else to its left as it goes, so that the way back bends the other way.
    let sides = boxes.map { box in
      let side = (b.x - a.x) * (box.frame.midY - a.y) - (b.y - a.y) * (box.frame.midX - a.x)
      return abs(side) < length ? 0 : side < 0 ? 1 : -1
    }
    let away = from.frame.height * (sides.reduce(0, +) > 0 ? -2.6 : 2.6)
    let bend = CGPoint(
      x: (a.x + b.x) / 2 + (b.y - a.y) / length * away, y: (a.y + b.y) / 2 - (b.x - a.x) / length * away)
    return Route(start: Self.edge(of: from, towards: bend, gap), bend: bend, end: Self.edge(of: to, towards: bend, gap))
  }

  static func edge(of box: Box, towards point: CGPoint, _ gap: CGFloat) -> CGPoint {
    let middle = CGPoint(x: box.frame.midX, y: box.frame.midY)
    let (dx, dy) = (point.x - middle.x, point.y - middle.y)
    let (x, y) = (abs(dx) / (box.frame.width / 2 + gap), abs(dy) / (box.frame.height / 2 + gap))
    let out: CGFloat =
      switch box.shape {
      case .box: max(x, y)
      case .ellipse: hypot(x, y)
      case .diamond: x + y
      }
    return out > 0 ? CGPoint(x: middle.x + dx / out, y: middle.y + dy / out) : middle
  }

  /// Whether the line from `a` to `b` goes through `rect`.
  static func crosses(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
    var (first, last): (CGFloat, CGFloat) = (0, 1)
    for (start, way, low, high) in [
      (a.x, b.x - a.x, rect.minX, rect.maxX), (a.y, b.y - a.y, rect.minY, rect.maxY),
    ] {
      guard way != 0 else {
        if start < low || start > high { return false }
        continue
      }
      let (one, two) = ((low - start) / way, (high - start) / way)
      (first, last) = (max(first, min(one, two)), min(last, max(one, two)))
    }
    return first < last
  }
}

extension PresentBoard.Hue {
  /// Light enough to read on the dark.
  nonisolated var colour: RGBA {
    switch self {
    case .plain: RGBA(0xAEB6C6)
    case .blue: RGBA(0x6FA8FF)
    case .teal: RGBA(0x4FD1C5)
    case .green: RGBA(0x6BD48A)
    case .yellow: RGBA(0xF2CF5B)
    case .orange: RGBA(0xFF9F5A)
    case .red: RGBA(0xFF7F7A)
    case .violet: RGBA(0xB79BFF)
    }
  }
}

/// The board, drawn: what is new comes in, and what is there moves over for it.
struct PresentBoardView: View {
  let board: PresentBoard
  let size: CGSize
  let motion: Bool

  var body: some View {
    let (board, scale) = board.fitted(in: size)
    ZStack(alignment: .topLeading) {
      ForEach(board.links) { link in
        if let route = board.route(link) {
          Arrow(route: route, head: 13 * scale)
            .stroke(.white.opacity(0.62), style: StrokeStyle(lineWidth: 2.2 * scale, lineCap: .round, lineJoin: .round))
            .transition(.opacity)
          if let label = link.label {
            Text(label).font(.system(size: 16 * scale, weight: .medium)).foregroundStyle(.white.opacity(0.88))
              .multilineTextAlignment(.center).lineLimit(3).fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, 6 * scale).padding(.vertical, 2 * scale).background(PresentView.ground.color)
              .frame(width: 138 * scale).position(route.middle).transition(.opacity)
          }
        }
      }
      ForEach(board.boxes) { box in
        BoardBox(box: box, scale: scale)
          .position(x: box.frame.midX, y: box.frame.midY)
          .transition(motion ? .scale(scale: 0.86).combined(with: .opacity) : .opacity)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .animation(motion ? .easeInOut(duration: 0.45) : nil, value: board)
  }
}

private struct BoardBox: View {
  let box: PresentBoard.Box
  let scale: CGFloat

  var body: some View {
    let colour = box.hue.colour
    let shape: AnyShape =
      switch box.shape {
      case .box: AnyShape(RoundedRectangle(cornerRadius: 13 * scale, style: .continuous))
      case .ellipse: AnyShape(Ellipse())
      case .diamond: AnyShape(Diamond())
      }
    Text(box.label).font(.system(size: 18 * scale, weight: .semibold)).foregroundStyle(.white)
      .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
      .padding(.horizontal, (box.shape == .box ? 12 : 30) * scale)
      .frame(width: box.frame.width, height: box.frame.height)
      .background { shape.fill(colour.opacity(0.17).color) }
      // Under the tint, so an arrow behind it doesn't show through.
      .background { shape.fill(PresentView.ground.color) }
      .overlay { shape.stroke(colour.opacity(0.9).color, lineWidth: 2 * scale) }
  }
}

nonisolated private struct Diamond: Shape {
  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: CGPoint(x: rect.midX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
      path.closeSubpath()
    }
  }
}

nonisolated private struct Arrow: Shape {
  let route: PresentBoard.Route
  let head: CGFloat

  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: route.start)
      if let bend = route.bend { path.addQuadCurve(to: route.end, control: bend) } else { path.addLine(to: route.end) }
      let before = route.bend ?? route.start
      let way = atan2(route.end.y - before.y, route.end.x - before.x)
      for turn in [CGFloat.pi * 0.83, -CGFloat.pi * 0.83] {
        path.move(to: route.end)
        path.addLine(to: CGPoint(x: route.end.x + head * cos(way + turn), y: route.end.y + head * sin(way + turn)))
      }
    }
  }
}
