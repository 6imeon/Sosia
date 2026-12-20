import CoreGraphics
import Eyes
import Foundation

// A diagram drawn in a whiteboard app while the user explains (docs/plan/20-live-diagrams.md). The board is Sosia's
// memory of what it drew: each box by name, where it is on screen, and the links between boxes. It doesn't depend on
// the app: a whiteboard driver turns its changes into the app's own gestures.

nonisolated enum BoxShape: String, CaseIterable, Sendable {
  case box, ellipse, diamond
}

/// The colours a box can be filled with: light shades, as whiteboards use for fills.
nonisolated enum BoxColor: String, CaseIterable, Sendable {
  case none, white, grey, yellow, orange, red, pink, violet, blue, cyan, teal, green
}

/// Where a new box goes relative to another.
nonisolated enum BoxSide: String, CaseIterable, Sendable {
  case below, above
  case rightOf = "right_of"
  case leftOf = "left_of"
}

nonisolated struct DiagramBox: Equatable, Sendable {
  /// The handle the model and the user use, such as `speed`.
  var name: String
  var label: String
  var color: BoxColor
  var shape: BoxShape
  /// On screen, in Quartz points, as last drawn or found.
  var frame: CGRect

  var centre: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

  /// Halfway between this box's centre and another's: the middle of a straight link.
  func halfway(to other: DiagramBox) -> CGPoint {
    CGPoint(x: (centre.x + other.centre.x) / 2, y: (centre.y + other.centre.y) / 2)
  }
}

extension [DiagramBox] {
  /// The rect round all the boxes; zero when there are none.
  nonisolated var bounds: CGRect {
    guard let first else { return .zero }
    return dropFirst().reduce(first.frame) { $0.union($1.frame) }
  }
}

nonisolated struct DiagramLink: Equatable, Sendable {
  var from: String
  var to: String
  var label: String?

  func joins(_ name: String) -> Bool { from == name || to == name }
}

nonisolated struct DiagramBoard: Equatable, Sendable {
  /// The app drawn in, and where in it: the whiteboard's name, so a draw.io tab and an Excalidraw tab in one browser
  /// keep apart. A board starts afresh anywhere else. The overlay's board has pid 0.
  var pid: pid_t
  var surface: String
  private(set) var boxes: [DiagramBox] = []
  private(set) var links: [DiagramLink] = []

  init(pid: pid_t = 0, surface: String = "") {
    self.pid = pid
    self.surface = surface
  }

  func isFor(pid: pid_t, surface: String) -> Bool { self.pid == pid && self.surface == surface }

  subscript(name: String) -> DiagramBox? { boxes.first { $0.name == name } }

  mutating func add(_ box: DiagramBox) {
    boxes.removeAll { $0.name == box.name }
    boxes.append(box)
  }

  mutating func add(_ link: DiagramLink) {
    links.append(link)
  }

  /// Whether the two boxes are already joined, either way round.
  func joined(_ a: String, _ b: String) -> Bool {
    links.contains { ($0.from == a && $0.to == b) || ($0.from == b && $0.to == a) }
  }

  /// Takes one link away, leaving its boxes.
  mutating func remove(_ link: DiagramLink) {
    links.removeAll { $0 == link }
  }

  mutating func update(_ name: String, _ change: (inout DiagramBox) -> Void) {
    guard let index = boxes.firstIndex(where: { $0.name == name }) else { return }
    change(&boxes[index])
  }

  /// Takes a box away, and every link to it.
  mutating func remove(_ name: String) {
    boxes.removeAll { $0.name == name }
    links.removeAll { $0.joins(name) }
  }

  /// The middle of a link: where a click selects it.
  func middle(of link: DiagramLink) -> CGPoint? {
    guard let from = self[link.from], let to = self[link.to] else { return nil }
    return from.halfway(to: to)
  }

  /// Every box moved by the same amount: the user panned the canvas.
  mutating func shift(by delta: CGVector) {
    for index in boxes.indices { boxes[index].frame = boxes[index].frame.offsetBy(dx: delta.dx, dy: delta.dy) }
  }

  /// The most boxes listed back to the model.
  static let listLimit = 40

  /// What the model is told: every box by name, and the links.
  func render(in app: String) -> String {
    guard !boxes.isEmpty else { return "The diagram in \(app) is empty." }
    let shown = boxes.prefix(Self.listLimit).map { box in
      var line = "\(box.name) “\(box.label)”"
      if box.color != .none { line += " \(box.color.rawValue)" }
      if box.shape != .box { line += " \(box.shape.rawValue)" }
      return line
    }
    var words = "Diagram in \(app): " + shown.joined(separator: "; ") + "."
    if boxes.count > Self.listLimit { words += " And \(boxes.count - Self.listLimit) more." }
    if !links.isEmpty {
      words +=
        " Links: "
        + links.map { "\($0.from) → \($0.to)" + ($0.label.map { " “\($0)”" } ?? "") }.joined(separator: ", ") + "."
    }
    return words
  }

  /// What a reading of the canvas says about the boxes (plan 39).
  enum Presence: Equatable {
    /// These boxes' labels were read near where the boxes were.
    case shown(Set<String>)
    /// The drawing was taken away.
    case gone
    /// Can't tell: nothing was read, or the labels are elsewhere on the canvas. The board stays as it was.
    case unknown
  }

  /// Whether the boxes are still on screen. `seen` is nil when the canvas couldn't be read. `afterClearKeys`: Sosia
  /// pressed ⌘A then Delete in this app since the last call. Otherwise an empty reading proves nothing, as labels
  /// too small to read give one too, so the drawing counts as gone only when text was read and none of it is a
  /// label, anywhere on the canvas.
  func presence(in seen: [SeenText]?, afterClearKeys: Bool) -> Presence {
    guard !boxes.isEmpty else { return .unknown }
    guard let seen else { return afterClearKeys ? .gone : .unknown }
    let near = Set(boxes.filter { LabelSpotter.find($0.label, in: seen, near: $0.centre) != nil }.map(\.name))
    if !near.isEmpty { return .shown(near) }
    if afterClearKeys { return .gone }
    let anywhere = boxes.contains { LabelSpotter.find($0.label, in: seen, near: $0.centre, reach: .infinity) != nil }
    return !seen.isEmpty && !anywhere ? .gone : .unknown
  }

  /// The same app and place with nothing drawn.
  func emptied() -> DiagramBoard { DiagramBoard(pid: pid, surface: surface) }

  /// Only `names`, with the links between them: the rest are forgotten, not clicked away.
  func keeping(_ names: Set<String>) -> DiagramBoard {
    var board = self
    for box in boxes where !names.contains(box.name) { board.remove(box.name) }
    return board
  }

  /// Every label Sosia wrote on the board.
  var labels: Set<String> { Set(boxes.map(\.label) + links.compactMap(\.label)) }

  /// The board after reading the screen: each box found by its label goes where it is now, and the others move as
  /// the found ones did (the user panned). Nothing found, or nothing read, leaves the board as it was.
  func refound(_ names: [String], in seen: [SeenText]) -> DiagramBoard {
    var found: [String: CGPoint] = [:]
    for name in names {
      guard let box = self[name], let spot = LabelSpotter.find(box.label, in: seen, near: box.centre) else { continue }
      found[name] = CGPoint(x: spot.midX, y: spot.midY)
    }
    guard !found.isEmpty else { return self }
    let moves = found.compactMap { name, point in
      self[name].map { CGVector(dx: point.x - $0.centre.x, dy: point.y - $0.centre.y) }
    }
    let typical = Self.median(moves)
    var board = self
    board.shift(by: typical)
    for (name, point) in found {
      board.update(name) { box in
        box.frame.origin = CGPoint(x: point.x - box.frame.width / 2, y: point.y - box.frame.height / 2)
      }
    }
    return board
  }

  private static func median(_ moves: [CGVector]) -> CGVector {
    func middle(_ values: [CGFloat]) -> CGFloat {
      let sorted = values.sorted()
      return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }
    return CGVector(dx: middle(moves.map(\.dx)), dy: middle(moves.map(\.dy)))
  }
}
