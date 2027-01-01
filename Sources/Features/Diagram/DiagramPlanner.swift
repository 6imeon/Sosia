import AXKit
import Brain
import CoreGraphics
import Foundation
import Hands

/// One `diagram` call: what to take away, change, add and join, by name (plan 20).
nonisolated struct DiagramRequest: Equatable, Sendable {
  struct Add: Equatable, Sendable {
    var name: String
    var label: String
    var color: BoxColor
    var shape: BoxShape
    var place: DiagramLayout.Place
  }

  struct Change: Equatable, Sendable {
    var name: String
    var label: String?
    var color: BoxColor?
  }

  var adds: [Add] = []
  var links: [DiagramLink] = []
  var changes: [Change] = []
  var removes: [String] = []
  /// Take away everything drawn before, first (plan 39).
  var clear = false

  /// Enough for a whole diagram in one call (plan 39): Sosia still draws it a piece at a time.
  static let addLimit = 30
  static let linkLimit = 40
  static let changeLimit = 20
  static let nameLimit = 30
  static let labelLimit = 60

  static let addKeys: Set<String> = ["name", "label", "color", "shape", "below", "above", "right_of", "left_of", "at"]
  static let linkKeys: Set<String> = ["from", "to", "label"]
  static let changeKeys: Set<String> = ["name", "label", "color"]

  /// Reads the arguments. `at` stays in model space; the host turns it into screen points.
  init(_ args: ToolArgs) throws(ToolArgs.Bad) {
    for value in try args.objects("add", limit: Self.addLimit) ?? [] {
      let add = try ToolArgs(value, known: Self.addKeys)
      let sides = BoxSide.allCases.filter { add.has($0.rawValue) }
      guard sides.count + (add.has("at") ? 1 : 0) <= 1 else {
        throw ToolArgs.Bad(words: "bad_args: give one of below, above, right_of, left_of or at for each box")
      }
      var place = DiagramLayout.Place.anywhere
      if let side = sides.first { place = .beside(side, of: try Self.name(add.requiredString(side.rawValue))) }
      if let at = try add.pair("at") { place = .at(at) }
      adds.append(
        Add(
          name: try Self.name(add.requiredString("name")), label: try Self.label(add.requiredString("label")),
          color: try add.choice("color", of: BoxColor.self) ?? .none,
          shape: try add.choice("shape", of: BoxShape.self) ?? .box,
          place: place))
    }
    for value in try args.objects("link", limit: Self.linkLimit) ?? [] {
      let link = try ToolArgs(value, known: Self.linkKeys)
      links.append(
        DiagramLink(
          from: try Self.name(link.requiredString("from")), to: try Self.name(link.requiredString("to")),
          label: try link.string("label").map(Self.label)))
    }
    for value in try args.objects("change", limit: Self.changeLimit) ?? [] {
      let change = try ToolArgs(value, known: Self.changeKeys)
      let parsed = Change(
        name: try Self.name(change.requiredString("name")), label: try change.string("label").map(Self.label),
        color: try change.choice("color", of: BoxColor.self))
      guard parsed.label != nil || parsed.color != nil else {
        throw ToolArgs.Bad(
          words: "bad_args: say what to change about \(parsed.name): label or color", logged: "bad_args: change")
      }
      changes.append(parsed)
    }
    let removes = try args.strings("remove") ?? []
    guard removes.count <= Self.changeLimit else {
      throw ToolArgs.Bad(words: "bad_args: remove at most \(Self.changeLimit) boxes in one call")
    }
    self.removes = try removes.map(Self.name)
    clear = try args.bool("clear") ?? false
    guard !clear || (changes.isEmpty && removes.isEmpty) else {
      throw ToolArgs.Bad(words: "bad_args: clear takes everything away; give only add and link with it")
    }
    guard clear || !(adds.isEmpty && links.isEmpty && changes.isEmpty && removes.isEmpty) else {
      throw ToolArgs.Bad(words: "bad_args: give add, link, change, remove or clear")
    }
  }

  /// A box's handle: lower case, spaces as underscores.
  static func name(_ text: String) throws(ToolArgs.Bad) -> String {
    let name = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "_")
    guard (1...nameLimit).contains(name.count),
      name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" })
    else {
      throw ToolArgs.Bad(words: "bad_args: a box's name is 1 to \(nameLimit) letters, digits, _ or -, such as speed")
    }
    return name
  }

  /// A label on one line, as a box shows it.
  static func label(_ text: String) throws(ToolArgs.Bad) -> String {
    let label = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    guard (1...labelLimit).contains(label.count) else {
      throw ToolArgs.Bad(words: "bad_args: a label is 1 to \(labelLimit) characters")
    }
    return label
  }

  /// The request with each `at` turned from model space into screen points on `display`.
  func onScreen(_ display: DisplayInfo) -> DiagramRequest {
    var request = self
    for index in request.adds.indices {
      if case .at(let point) = request.adds[index].place {
        request.adds[index].place = .at(Geometry.toQuartz(point, on: display))
      }
    }
    return request
  }

  /// Every label this call writes, for the gate's checks, less those Sosia wrote before (`drawn`): starting again
  /// with `clear` writes them over its own words on the screen, which the owner already let through (plan 39).
  func labels(besides drawn: Set<String> = []) -> String {
    (adds.map(\.label) + changes.compactMap(\.label) + links.compactMap(\.label)).filter { !drawn.contains($0) }
      .joined(separator: "\n")
  }
}

/// One change to the drawing, in the order it is made. A driver turns each into its app's gestures.
nonisolated enum DiagramEdit: Equatable, Sendable {
  /// A link that goes with a box being taken away, found by its middle.
  case removeLink(at: CGPoint)
  case remove(DiagramBox)
  case recolour(DiagramBox, to: BoxColor)
  case relabel(DiagramBox, to: String)
  /// New boxes, already laid out, with the links that join only them.
  case add([DiagramBox], links: [DiagramLink])
  /// A link to or from a box that was there before this call.
  case link(DiagramLink, from: DiagramBox, to: DiagramBox)
}

/// Turns a request into edits and the board as it will be (plan 20). All or nothing: a name that isn't there, or
/// a box with no room, changes nothing.
nonisolated enum DiagramPlanner {
  struct Plan: Sendable {
    var gestures: [Gesture]
    var board: DiagramBoard
    /// Where the first gesture lands: the ghost pointer goes there first.
    var aim: CGPoint?
    /// After how many gestures each edit is done, with the board as it is then: a run stopped part-way keeps what it
    /// drew.
    var checkpoints: [(done: Int, board: DiagramBoard)]

    /// The board once `done` gestures have run.
    func board(after done: Int) -> DiagramBoard? {
      checkpoints.last { $0.done <= done }?.board
    }
  }

  struct Refused: Error, Equatable {
    let words: String

    static func notFound(_ what: String, _ board: DiagramBoard, in whereDrawn: String) -> Refused {
      Refused(words: "not_found: no box \(what), so nothing was done. \(board.render(in: whereDrawn))")
    }
  }

  /// The request as one app's gestures. `opening` is where to press first, when the canvas has its own menu up.
  static func plan(
    _ request: DiagramRequest, on board: DiagramBoard, area: CGRect, driver: some WhiteboardDriver,
    opening: CGPoint? = nil
  ) throws(Refused) -> Plan {
    let steps = try apply(
      request, on: board, area: area, in: driver.name, oneAtATime: driver.drawsOneAtATime, words: driver.arrowWords)
    var gestures = steps.isEmpty ? [] : opening.map(driver.opening) ?? []
    let ready = gestures.count
    var checkpoints: [(done: Int, board: DiagramBoard)] = [(0, board)]
    for step in steps {
      gestures += driver.paced(driver.gestures(for: step.edit, on: step.board), isFirst: checkpoints.count == 1)
      checkpoints.append((gestures.count, step.board))
    }
    return Plan(
      gestures: gestures, board: steps.last?.board ?? board,
      aim: gestures.dropFirst(ready).lazy.flatMap(\.points).first,
      checkpoints: checkpoints)
  }

  /// The request as edits, each with the board after it. `whereDrawn` names the app or the overlay, for the model's
  /// list. `oneAtATime` (plan 39): each new box is its own edit, and each arrow follows as soon as both its boxes
  /// are there, so the diagram grows as a person would draw it. `words` is the size of the words on an arrow, for boxes
  /// joined sideways to go far enough apart for them; nil leaves the usual gap.
  static func apply(
    _ request: DiagramRequest, on board: DiagramBoard, area: CGRect, in whereDrawn: String, oneAtATime: Bool = false,
    words: CGFloat? = nil
  ) throws(Refused) -> [(edit: DiagramEdit, board: DiagramBoard)] {
    var board = board
    var steps: [(edit: DiagramEdit, board: DiagramBoard)] = []
    let list = { (board: DiagramBoard) in board.render(in: whereDrawn) }

    // Clearing is every box taken away, each with its links, so it takes only what Sosia drew.
    for name in request.clear ? board.boxes.map(\.name) : request.removes {
      guard let box = board[name] else { throw .notFound(name, board, in: whereDrawn) }
      for link in board.links where link.joins(name) {
        guard let middle = board.middle(of: link) else { continue }
        board.remove(link)
        steps.append((.removeLink(at: middle), board))
      }
      board.remove(name)
      steps.append((.remove(box), board))
    }

    for change in request.changes {
      guard let box = board[change.name] else { throw .notFound(change.name, board, in: whereDrawn) }
      if let color = change.color {
        board.update(change.name) { $0.color = color }
        steps.append((.recolour(box, to: color), board))
      }
      if let label = change.label, let now = board[change.name] {
        board.update(change.name) { $0.label = label }
        steps.append((.relabel(now, to: label), board))
      }
    }

    let added = Set(request.adds.map(\.name))
    for add in request.adds where board[add.name] != nil {
      throw Refused(words: "bad_args: \(add.name) is already drawn; use change, or another name. \(list(board))")
    }
    guard added.count == request.adds.count else { throw Refused(words: "bad_args: two new boxes have the same name") }
    for add in request.adds {
      if case .beside(_, let parent) = add.place, board[parent] == nil, !added.contains(parent) {
        throw .notFound("\(parent) to put \(add.name) beside", board, in: whereDrawn)
      }
    }
    var joined = board
    for link in request.links {
      for end in [link.from, link.to] where board[end] == nil && !added.contains(end) {
        throw .notFound("\(end) to link", board, in: whereDrawn)
      }
      guard link.from != link.to else { throw Refused(words: "bad_args: a link joins two different boxes") }
      guard !joined.joined(link.from, link.to) else {
        throw Refused(words: "bad_args: \(link.from) and \(link.to) are already joined. \(list(board))")
      }
      joined.add(link)
    }
    guard let adds = parentsFirst(request.adds) else {
      throw Refused(words: "bad_args: boxes can't each be placed beside the other")
    }

    if !adds.isEmpty {
      let frames: [String: CGRect]
      do {
        frames = try place(adds, links: request.links, on: board, area: area, words: words)
      } catch {
        throw Refused(
          words: "no_room: \(error.name) would go off the visible area, so nothing was done; "
            + "ask the user to pan or zoom out, or put it elsewhere")
      }
      let boxes = adds.compactMap { add in
        frames[add.name].map {
          DiagramBox(name: add.name, label: add.label, color: add.color, shape: add.shape, frame: $0)
        }
      }
      if oneAtATime {
        for box in boxes {
          board.add(box)
          steps.append((.add([box], links: []), board))
          drawReadyLinks(request.links, on: &board, &steps)
        }
      } else {
        let inner = request.links.filter { added.contains($0.from) && added.contains($0.to) }
        for box in boxes { board.add(box) }
        for link in inner { board.add(link) }
        steps.append((.add(boxes, links: inner), board))
      }
    }
    drawReadyLinks(request.links, on: &board, &steps)
    return steps
  }

  /// Lays the new boxes out with room for the words on their arrows, or with less of it when the canvas is too small.
  private static func place(
    _ adds: [DiagramRequest.Add], links: [DiagramLink], on board: DiagramBoard, area: CGRect, words: CGFloat?
  ) throws(DiagramLayout.NoRoom) -> [String: CGRect] {
    let requests = adds.map { DiagramLayout.Request(name: $0.name, place: $0.place) }
    let existing = board.boxes.map { (name: $0.name, frame: $0.frame) }
    let labelled = links.filter { $0.label != nil }
    if let words, !labelled.isEmpty {
      for share in [1, 0.5] as [CGFloat] {
        let frames = try? DiagramLayout.place(requests, existing: existing, area: area) { a, b in
          let label = labelled.first { $0.joins(a) && $0.joins(b) }?.label
          return label.map { DiagramLayout.gap(for: $0, size: words) * share } ?? 0
        }
        if let frames { return frames }
      }
    }
    return try DiagramLayout.place(requests, existing: existing, area: area)
  }

  /// Draws, in order, each of `links` whose two boxes are on the board and that isn't drawn yet.
  private static func drawReadyLinks(
    _ links: [DiagramLink], on board: inout DiagramBoard, _ steps: inout [(edit: DiagramEdit, board: DiagramBoard)]
  ) {
    for link in links where !board.links.contains(link) {
      guard let from = board[link.from], let to = board[link.to] else { continue }
      board.add(link)
      steps.append((.link(link, from: from, to: to), board))
    }
  }

  /// The new boxes with each one after the box it goes beside, when that is new too; nil if two wait on each other.
  static func parentsFirst(_ adds: [DiagramRequest.Add]) -> [DiagramRequest.Add]? {
    var waiting = adds
    var ordered: [DiagramRequest.Add] = []
    while !waiting.isEmpty {
      let ready = waiting.filter { add in
        guard case .beside(_, let parent) = add.place else { return true }
        return !waiting.contains { $0.name == parent }
      }
      guard !ready.isEmpty else { return nil }
      ordered += ready
      waiting.removeAll { add in ready.contains { $0.name == add.name } }
    }
    return ordered
  }
}
