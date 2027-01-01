import CoreGraphics
import Foundation
import Hands
import Overlay

/// One `sketch` call (plan 97): a picture as parts, back to front, in a box of its own, and where it goes.
nonisolated struct PictureRequest: Equatable, Sendable {
  enum Item: Equatable, Sendable {
    case shape(Shape)
    case words(Words)
  }

  struct Shape: Equatable, Sendable {
    var lines: [SVGPath.Line]
    /// The outline's colour; nil for none.
    var ink: Ink?
    var fill: Ink?
    var width: CGFloat
  }

  struct Words: Equatable, Sendable {
    var text: String
    /// Their middle.
    var at: CGPoint
    var ink: Ink
    var size: CGFloat
  }

  enum How: String, CaseIterable, Sendable {
    /// The whiteboard in front if Sosia can draw in it, else the screen.
    case auto
    /// With the mouse in the app in front, whatever it is.
    case pencil
    /// On Sosia's overlay.
    case screen
  }

  /// Which piece of a picture this call is (plan 98). The model writes a picture for many seconds, so it comes in pieces,
  /// and the first is drawn while the rest is written.
  enum Piece: String, CaseIterable, Sendable {
    case first, more, last

    /// It adds to a picture already begun.
    var goesOn: Bool { self != .first }
    /// Another comes after it.
    var isFollowed: Bool { self != .last }
  }

  var name: String?
  var items: [Item]
  /// For each item, what it is a part of: the moon and its word (plan 99). Those side by side with one name stay
  /// together when it is moved.
  var groups: [String?]
  /// The size of the box the parts are drawn in.
  var box = CGSize(width: 400, height: 400)
  var how = How.auto
  /// In a whiteboard, all in one paste, grouped.
  var together = false
  /// Nil for a whole picture.
  var piece: Piece?

  static let partLimit = 80
  static let pathLimit = 6000
  static let wordsLimit = 80
  static let widest: CGFloat = 60
  static let partKeys: Set<String> = ["path", "text", "at", "size", "stroke", "fill", "width", "group"]

  init(_ args: ToolArgs) throws(ToolArgs.Bad) {
    name = try args.string("name").map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }
    if name?.isEmpty == true { name = nil }
    if let size = try args.numbers("box", count: 2) {
      guard size.allSatisfy({ (1...10_000).contains($0) }) else {
        throw ToolArgs.Bad(words: "bad_args: box is [width, height], each 1 to 10000")
      }
      box = CGSize(width: size[0], height: size[1])
    }
    how = try args.choice("how", of: How.self) ?? .auto
    together = try args.bool("together") ?? false
    piece = try args.choice("piece", of: Piece.self)
    (items, groups) = ([], [])
    for (index, value) in (try args.objects("parts", limit: Self.partLimit) ?? []).enumerated() {
      do {
        let part = try ToolArgs(value, known: Self.partKeys)
        items.append(try Self.item(part))
        groups.append(try part.string("group").flatMap { $0.isEmpty ? nil : String($0.prefix(40)) })
      } catch {
        // Which of many parts was wrong, so only that one is written again.
        throw ToolArgs.Bad(words: error.words + " (part \(index + 1))")
      }
    }
    guard !items.isEmpty else { throw ToolArgs.Bad(words: "bad_args: parts needs at least one part") }
  }

  private static func item(_ part: ToolArgs) throws(ToolArgs.Bad) -> Item {
    if let text = try part.string("text") {
      let words = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
      guard (1...wordsLimit).contains(words.count), !part.has("path") else {
        throw ToolArgs.Bad(words: "bad_args: a part has a path, or text of 1 to \(wordsLimit) characters")
      }
      guard let at = try part.numbers("at", count: 2) else {
        throw ToolArgs.Bad(words: "bad_args: text needs at, its middle [x,y] in the box")
      }
      let size = try part.number("size") ?? 24
      guard (1...1000).contains(size), at.allSatisfy({ abs($0) <= SVGPath.farthest }) else {
        throw ToolArgs.Bad(words: "bad_args: size is 1 to 1000, and at is in the box")
      }
      return .words(
        Words(
          text: words, at: CGPoint(x: at[0], y: at[1]), ink: try colour("stroke", part, .black) ?? .black, size: size))
    }
    let data = try part.requiredString("path")
    guard data.count <= pathLimit else {
      throw ToolArgs.Bad(words: "bad_args: a path is at most \(pathLimit) characters; split it into parts")
    }
    let path: SVGPath
    do { path = try SVGPath(data) } catch { throw ToolArgs.Bad(words: "bad_args: \(error.words)") }
    let fill = try colour("fill", part, nil)
    let width = try part.number("width") ?? 2
    // A width of nought is a part with no outline, as many write it.
    let ink = width > 0 ? try colour("stroke", part, .black) : nil
    guard ink != nil || fill != nil else {
      throw ToolArgs.Bad(words: "bad_args: a part with no stroke and no fill can't be seen")
    }
    return .shape(Shape(lines: path.lines, ink: ink, fill: fill, width: max(0, width)))
  }

  /// A colour, `missing` when it isn't given, nil for none.
  private static func colour(_ key: String, _ part: ToolArgs, _ missing: Ink?) throws(ToolArgs.Bad) -> Ink? {
    guard let word = try part.string(key)?.trimmingCharacters(in: .whitespaces).lowercased() else { return missing }
    return ["none", "transparent"].contains(word) ? nil : try part.colour(key).ink
  }

  /// Every word it writes, for the gate's check.
  var words: String {
    items.compactMap { if case .words(let words) = $0 { words.text } else { nil } }.joined(separator: "\n")
  }

  /// The items that go on together, in order: neighbours of one group, and every other item by itself.
  var things: [Range<Int>] {
    var things: [Range<Int>] = []
    for (index, group) in groups.enumerated() {
      if let group, let last = things.last, groups[last.lowerBound] == group {
        things[things.count - 1] = last.lowerBound..<index + 1
      } else {
        things.append(index..<index + 1)
      }
    }
    return things
  }

  // MARK: - Placing

  /// How far a placed line may be from its true curve, in points: too little to see a corner, on a Retina screen too.
  static let closeness: CGFloat = 0.06

  /// Where a picture goes when the model doesn't say: the middle of `area`, as big as its box, or smaller to fit.
  func middle(of area: CGRect) -> CGRect {
    let scale = min(1, 0.9 * area.width / box.width, 0.9 * area.height / box.height)
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    return CGRect(
      x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
  }

  /// The parts on screen: the box as big as fits in `rect`, in its middle, keeping its shape. Curves keep only the
  /// points they need.
  func placed(in rect: CGRect) -> [Item] {
    let scale = min(rect.width / box.width, rect.height / box.height)
    let origin = CGPoint(x: rect.midX - box.width * scale / 2, y: rect.midY - box.height * scale / 2)
    func put(_ point: CGPoint) -> CGPoint { CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale) }
    return items.map { item in
      switch item {
      case .shape(var shape):
        shape.lines = shape.lines.map {
          SVGPath.Line(
            points: StrokePath.thinned($0.points.map(put), tolerance: Self.closeness, reach: .infinity, closest: 0),
            isClosed: $0.isClosed)
        }
        // A hair's line can't be seen, and a marker's covers the picture.
        shape.width = min(Self.widest, max(0.5, shape.width * scale))
        return .shape(shape)
      case .words(var words):
        words.at = put(words.at)
        words.size *= scale
        return .words(words)
      }
    }
  }
}

nonisolated extension PictureRequest.Item {
  /// Round what it draws: every point of its lines, or its words.
  var frame: CGRect {
    switch self {
    case .shape(let shape):
      let points = shape.lines.flatMap(\.points)
      guard let first = points.first else { return .null }
      var (low, high) = (first, first)
      for point in points {
        (low.x, low.y) = (min(low.x, point.x), min(low.y, point.y))
        (high.x, high.y) = (max(high.x, point.x), max(high.y, point.y))
      }
      return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    case .words(let words):
      // As big as they come out in Excalidraw, which measures them itself and centres the whole paste.
      let size = CGSize(
        width: ExcalidrawLetters.width(of: words.text, size: words.size), height: words.size * 1.25)
      return CGRect(
        x: words.at.x - size.width / 2, y: words.at.y - size.height / 2, width: size.width, height: size.height)
    }
  }
}

nonisolated extension [PictureRequest.Item] {
  var frame: CGRect { reduce(.null) { $0.union($1.frame) } }
}
