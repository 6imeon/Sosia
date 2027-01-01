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
  func halfway(to other: DiagramBox) -> CGPoint { along(other, 0.5) }

  func along(_ other: DiagramBox, _ share: CGFloat) -> CGPoint {
    CGPoint(
      x: centre.x + (other.centre.x - centre.x) * share, y: centre.y + (other.centre.y - centre.y) * share)
  }
}

extension DiagramBox {
  /// How far outside a box an arrow is begun or dropped, at 100%. Excalidraw takes it up to 14 points out at 100%, and up to 8
  /// at 50%.
  nonisolated private static let clearance: CGFloat = 7

  /// A label of three lines or more makes Excalidraw's box taller. Where it breaks the lines is a guess, at about 18 letters, so
  /// this is halfway: near enough for an arrow to take hold whether or not the guess is right.
  nonisolated private var likelyHeight: CGFloat {
    var (lines, letters) = (1, 0)
    for word in label.split(separator: " ") {
      if letters > 0, letters + 1 + word.count > 18 { (lines, letters) = (lines + 1, 0) }
      letters += word.count + (letters > 0 ? 1 : 0)
    }
    return (frame.height + max(frame.height, CGFloat(25 * lines + 10))) / 2
  }

  /// Where the line from the middle towards `point` leaves the box, a little outside, with the canvas at `zoom`.
  nonisolated func edge(towards point: CGPoint, zoom: CGFloat) -> CGPoint {
    let clear = max(4, Self.clearance * min(1, zoom))
    let (a, b) = (frame.width / 2 + clear, likelyHeight / 2 + clear)
    let (dx, dy) = (point.x - centre.x, point.y - centre.y)
    let (x, y) = (abs(dx) / a, abs(dy) / b)
    // How far out `point` is, in box sizes; at 1 it is on the edge.
    let out: CGFloat =
      switch shape {
      case .box: max(x, y)
      case .ellipse: hypot(x, y)
      case .diamond: x + y
      }
    return out > 0 ? CGPoint(x: centre.x + dx / out, y: centre.y + dy / out) : centre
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
  /// The canvas's zoom when the boxes were last placed or found.
  private(set) var zoom: CGFloat = 1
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

  /// Where a click selects a link: its middle, or the nearest place on it with no other box there, nor another link's words
  /// (plan 122).
  func middle(of link: DiagramLink) -> CGPoint? {
    guard let from = self[link.from], let to = self[link.to], let share = clearShare(of: link) else { return nil }
    return from.along(to, share)
  }

  /// How far along a link that is, from 0 to 1.
  func clearShare(of link: DiagramLink) -> CGFloat? {
    guard let from = self[link.from], let to = self[link.to] else { return nil }
    let boxes = boxes.filter { !link.joins($0.name) }.map { $0.frame.insetBy(dx: -Self.nearBox, dy: -Self.nearBox) }
    let words = links.compactMap { other -> CGRect? in
      guard other != link, other.label != nil, let a = self[other.from], let b = self[other.to] else { return nil }
      return CGRect(origin: a.halfway(to: b), size: .zero).insetBy(
        dx: -Self.nearWords.width, dy: -Self.nearWords.height)
    }
    let ends = [from, to].map { $0.frame.insetBy(dx: -Self.nearBox, dy: -Self.nearBox) }
    for step in 1..<46 {
      // 0.5, then a little further out each time, to one side and the other.
      let share = 0.5 + CGFloat(step / 2) * 0.02 * (step.isMultiple(of: 2) ? -1 : 1)
      let spot = from.along(to, share)
      if share != 0.5, ends.contains(where: { $0.contains(spot) }) { continue }
      if !boxes.contains(where: { $0.contains(spot) }), !words.contains(where: { $0.contains(spot) }) { return share }
    }
    return 0.5
  }

  /// An arrow begins and ends this far outside its boxes.
  private static let nearBox: CGFloat = 8
  private static let nearWords = CGSize(width: 50, height: 14)

  /// Every box moved by the same amount: the user panned the canvas.
  mutating func shift(by delta: CGVector) {
    for index in boxes.indices { boxes[index].frame = boxes[index].frame.offsetBy(dx: delta.dx, dy: delta.dy) }
  }

  /// The boxes as they are with the canvas at `zoom`: every one grown or shrunk from `middle`, as a zoom by key does. One made
  /// at the pointer moves them elsewhere too, so they are then looked for by their labels.
  func zoomed(to zoom: CGFloat, around middle: CGPoint) -> DiagramBoard {
    guard zoom != self.zoom, zoom > 0 else { return self }
    var board = self
    let by = zoom / self.zoom
    for index in boxes.indices {
      let frame = boxes[index].frame
      board.boxes[index].frame = CGRect(
        x: middle.x + (frame.minX - middle.x) * by, y: middle.y + (frame.minY - middle.y) * by,
        width: frame.width * by, height: frame.height * by)
    }
    board.zoom = zoom
    return board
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
  /// `afterZoom`: the boxes may be anywhere, or their labels too small to read, so none read proves nothing.
  func presence(in seen: [SeenText]?, afterClearKeys: Bool, afterZoom: Bool = false) -> Presence {
    guard !boxes.isEmpty else { return .unknown }
    guard let seen else { return afterClearKeys ? .gone : .unknown }
    let reach = afterZoom ? .infinity : LabelSpotter.reach
    let near = Set(
      boxes.filter { LabelSpotter.find($0.label, in: seen, near: $0.centre, reach: reach) != nil }.map(\.name))
    if !near.isEmpty { return .shown(near) }
    if afterClearKeys { return .gone }
    if afterZoom { return .unknown }
    let anywhere = boxes.contains { LabelSpotter.find($0.label, in: seen, near: $0.centre, reach: .infinity) != nil }
    return !seen.isEmpty && !anywhere ? .gone : .unknown
  }

  /// The same app and place with nothing drawn.
  func emptied() -> DiagramBoard {
    var board = DiagramBoard(pid: pid, surface: surface)
    board.zoom = zoom
    return board
  }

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
  func refound(_ names: [String], in seen: [SeenText], afterZoom: Bool = false) -> DiagramBoard {
    let reach = afterZoom ? .infinity : LabelSpotter.reach
    var found: [String: CGPoint] = [:]
    for name in names {
      guard let box = self[name], let spot = LabelSpotter.find(box.label, in: seen, near: box.centre, reach: reach)
      else { continue }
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
