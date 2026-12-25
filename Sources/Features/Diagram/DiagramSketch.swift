import CoreGraphics
import Foundation
import Overlay

/// A diagram drawn on Sosia's own overlay, over whatever app is in front, when no whiteboard app is (plan 20).
/// Each box is a sketched outline with its label in the middle; each link is an arrow. Every mark carries its box's
/// or link's name, so a change redraws only what it touches. Nothing is saved: the marks go when they are cleared.
nonisolated enum DiagramSketch {
  /// What the model is told the diagram is drawn in.
  static let whereDrawn = "Sosia's overlay (on the screen; it isn't saved in any app)"

  /// One mark to put on the overlay, without its id: the host gives each one.
  enum Mark: Equatable, Sendable {
    case drawing(Drawing)
    case writing(Writing)
  }

  /// The overlay's work for one call: the named marks to take away, then the marks to draw.
  struct Redraw: Equatable, Sendable {
    var remove: [String] = []
    var draw: [Mark] = []
  }

  /// The board without the boxes and links whose marks the user cleared: `shown` is the names of the marks on screen.
  static func stillShown(_ board: DiagramBoard, _ shown: Set<String>) -> DiagramBoard {
    var board = board
    for box in board.boxes where !shown.contains(name(of: box.name)) { board.remove(box.name) }
    for link in board.links where !shown.contains(name(of: link)) { board.remove(link) }
    return board
  }

  /// The marks' names: every mark of a box, or of a link, shares one.
  static func name(of box: String) -> String { "diagram:\(box)" }
  static func name(of link: DiagramLink) -> String { "diagram:\(link.from)→\(link.to)" }

  /// From one board to the next: boxes and links that went or changed are taken away, and the new and changed
  /// ones drawn. A link is drawn again when either of its boxes moved.
  static func redraw(from old: DiagramBoard, to new: DiagramBoard) -> Redraw {
    var redraw = Redraw()
    let goneBoxes = old.boxes.filter { new[$0.name] != $0 }
    let newBoxes = new.boxes.filter { old[$0.name] != $0 }
    let moved = Set(
      old.boxes.compactMap { box in new[box.name].flatMap { $0.frame == box.frame ? nil : box.name } })
    let stays = { (link: DiagramLink) in !moved.contains(link.from) && !moved.contains(link.to) }
    let goneLinks = old.links.filter { !new.links.contains($0) || !stays($0) }
    let newLinks = new.links.filter { !old.links.contains($0) || !stays($0) }

    redraw.remove = goneLinks.map(name(of:)) + goneBoxes.map { name(of: $0.name) }
    for box in newBoxes { redraw.draw += marks(of: box) }
    for link in newLinks {
      guard let from = new[link.from], let to = new[link.to] else { continue }
      redraw.draw.append(.drawing(arrow(link, from: from, to: to)))
    }
    return redraw
  }

  /// A box's outline and its label, in its colour.
  static func marks(of box: DiagramBox) -> [Mark] {
    let ink = ink(box.color)
    let tag = MarkTag(id: 0, name: name(of: box.name))
    return [
      .drawing(Drawing(.line(outline(box.shape, box.frame)), ink: ink, sticky: true, tag: tag)),
      .writing(Writing(box.label, place: .centred(in: box.frame), ink: ink, size: .small, sticky: true, tag: tag)),
    ]
  }

  /// An arrow from the edge of one box to the edge of the other, with the link's label at its tail.
  static func arrow(_ link: DiagramLink, from: DiagramBox, to: DiagramBox) -> Drawing {
    let tail = edge(of: from.frame, towards: to.centre)
    return Drawing(
      .arrow(head: .rect(to.frame), tail: tail), ink: ink(.none), label: link.label, sticky: true,
      tag: MarkTag(id: 0, name: name(of: link)))
  }

  /// The points round a shape, closed.
  static func outline(_ shape: BoxShape, _ frame: CGRect) -> [CGPoint] {
    switch shape {
    case .box:
      return [
        CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
        CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY),
        CGPoint(x: frame.minX, y: frame.minY),
      ]
    case .diamond:
      return [
        CGPoint(x: frame.midX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.midY),
        CGPoint(x: frame.midX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.midY),
        CGPoint(x: frame.midX, y: frame.minY),
      ]
    case .ellipse:
      return (0...ellipseSteps).map { step in
        let angle = 2 * CGFloat.pi * CGFloat(step) / CGFloat(ellipseSteps)
        return CGPoint(x: frame.midX + frame.width / 2 * cos(angle), y: frame.midY + frame.height / 2 * sin(angle))
      }
    }
  }

  static let ellipseSteps = 36
  /// How far outside a box an arrow starts.
  static let arrowGap: CGFloat = 6

  /// Where the line from the middle of `rect` towards `point` leaves it, a little outside.
  static func edge(of rect: CGRect, towards point: CGPoint) -> CGPoint {
    let outer = rect.insetBy(dx: -arrowGap, dy: -arrowGap)
    let dx = point.x - outer.midX
    let dy = point.y - outer.midY
    guard dx != 0 || dy != 0 else { return CGPoint(x: outer.midX, y: outer.midY) }
    let scaleX = dx == 0 ? CGFloat.infinity : outer.width / 2 / abs(dx)
    let scaleY = dy == 0 ? CGFloat.infinity : outer.height / 2 / abs(dy)
    let scale = min(scaleX, scaleY)
    return CGPoint(x: outer.midX + dx * scale, y: outer.midY + dy * scale)
  }

  /// The nearest pen colour: the overlay has no fills or greys.
  static func ink(_ color: BoxColor) -> Ink {
    switch color {
    case .none, .blue, .cyan: .blue
    case .white, .grey: .white
    case .yellow: .yellow
    case .orange: .orange
    case .red, .pink: .red
    case .violet: .purple
    case .teal, .green: .green
    }
  }
}
