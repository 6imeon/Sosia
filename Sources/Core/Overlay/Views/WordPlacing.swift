import AppKit

// Words that belong to a drawing: inside a diagram's box, beside an arrow or a line (plan 122). In AppKit points.

/// The shape words stay inside: a diagram's box.
nonisolated struct WordShape: Equatable {
  var outline: Writing.Outline
  var size: CGSize

  /// Clear of the outline's own line and its halo.
  static let clearance = CGSize(width: 8, height: 6)

  /// Whether words this big, in its middle, are inside it.
  func holds(_ words: CGSize) -> Bool {
    // One too small for the clearance keeps half of itself for its words.
    let a = max(size.width / 2 - Self.clearance.width, size.width / 4)
    let b = max(size.height / 2 - Self.clearance.height, size.height / 4)
    guard a > 0, b > 0 else { return false }
    let (x, y) = (words.width / 2 / a, words.height / 2 / b)
    return switch outline {
    case .box: x <= 1 && y <= 1
    case .ellipse: hypot(x, y) <= 1
    case .diamond: x + y <= 1
    }
  }

  func scaled(by scale: CGFloat) -> WordShape {
    WordShape(outline: outline, size: CGSize(width: size.width * scale, height: size.height * scale))
  }
}

nonisolated extension NoteLayout {
  /// Below this, a long word is broken rather than made smaller still.
  private static let readable: CGFloat = 9

  /// The largest size up to its own, and where its lines wrap, for words inside `shape`.
  static func fitted(_ note: Note, inside shape: WordShape) -> Note {
    var note = note
    func size(at points: CGFloat, wrap: CGFloat) -> CGSize {
      note.shrunk = points < note.asked ? points : nil
      note.wrap = wrap
      return self.size(of: note)
    }
    for breaksWords in [false, true] {
      var points = breaksWords ? min(note.asked, readable) : note.asked
      let smallest = breaksWords ? FontChoice.smallest : min(note.asked, readable)
      while true {
        note.shrunk = points < note.asked ? points : nil
        let longest = breaksWords ? 0 : longestWord(of: note)
        for share in stride(from: 1, through: 0.35, by: -0.05) {
          let wrap = shape.size.width * share
          guard wrap >= longest else { break }
          if shape.holds(size(at: points, wrap: wrap)) { return note }
        }
        guard points > smallest else { break }
        points = max(smallest, points - max(0.5, points * 0.05))
      }
    }
    // Too many words for it at any size: the smallest, as wide as the shape is.
    note.wrap = shape.size.width
    return note
  }

  private static func longestWord(of note: Note) -> CGFloat {
    let font = font(of: note)
    return note.text.split(whereSeparator: \.isWhitespace)
      .map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
  }

  // MARK: - Beside a line

  /// What words beside a line keep off.
  struct Surroundings {
    var boxes: [CGRect] = []
    var lines: [[CGPoint]] = []
  }

  /// Between words and the line they belong to.
  private static let lineGap: CGFloat = 6
  /// Shares of the line's length, from its middle outwards.
  private static let alongTheLine: [CGFloat] = [
    0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82, 0.12, 0.88, 0.07, 0.93,
  ]
  /// Where words that find no room on one line wrap.
  private static let narrower: [CGFloat] = [200, 140, 100]

  /// The words of `note` beside `strokes[0]`, near its middle: over it or under it, and to the right of a steep one. They
  /// go to its other side, onto more lines, or along it, to keep off `around`.
  static func beside(_ strokes: [[CGPoint]], _ note: Note, over: Bool, around: Surroundings, screen: CGRect)
    -> (note: Note, frame: CGRect)
  {
    var note = note
    note.isCentred = true
    let line = strokes.first ?? []
    let whole = size(of: note)
    let longest = longestWord(of: note)
    var sizes: [(wrap: CGFloat?, size: CGSize)] = [(nil, whole)]
    for wrap in narrower where wrap < whole.width && wrap >= longest {
      note.wrap = wrap
      sizes.append((wrap, size(of: note)))
    }
    let room = screen.insetBy(dx: gap, dy: gap)
    var best: (wrap: CGFloat?, frame: CGRect, cost: CGFloat)?
    search: for share in alongTheLine {
      guard let (middle, normal) = place(share, along: line, over: over) else { continue }
      for (wrap, size) in sizes {
        for side in [CGFloat(1), -1] {
          let frame = frame(size, by: middle, CGPoint(x: normal.x * side, y: normal.y * side), clearOf: strokes)
          let cost = cost(of: frame, around, own: strokes, in: room)
          if cost < best?.cost ?? .infinity { best = (wrap, frame, cost) }
          if cost == 0 { break search }
        }
      }
    }
    note.wrap = best?.wrap
    let frame = best?.frame ?? CGRect(origin: line.first ?? .zero, size: whole)
    return (note, keep(frame, on: screen))
  }

  /// The point `share` of the way along a line, and the way words go from it.
  private static func place(_ share: CGFloat, along line: [CGPoint], over: Bool) -> (CGPoint, normal: CGPoint)? {
    let length = SketchGeometry.length(line)
    // The way the line goes there is taken a little to each side: at a tip, one side alone slants.
    let reach = min(20, length / 10)
    guard length > 0, let point = point(length * share, along: line),
      let from = self.point(max(0, length * share - reach), along: line),
      let to = self.point(min(length, length * share + reach), along: line)
    else { return nil }
    let step = hypot(to.x - from.x, to.y - from.y)
    guard step > 0 else { return nil }
    var normal = CGPoint(x: (from.y - to.y) / step, y: (to.x - from.x) / step)
    let isSteep = abs(normal.x) > 0.8
    if isSteep ? normal.x < 0 : (normal.y > 0) != over { normal = CGPoint(x: -normal.x, y: -normal.y) }
    return (point, normal)
  }

  /// The point `distance` along a line.
  private static func point(_ distance: CGFloat, along line: [CGPoint]) -> CGPoint? {
    var left = distance
    for (from, to) in zip(line, line.dropFirst()) {
      let step = hypot(to.x - from.x, to.y - from.y)
      if step > 0, left <= step {
        return CGPoint(x: from.x + (to.x - from.x) * left / step, y: from.y + (to.y - from.y) * left / step)
      }
      left -= step
    }
    return line.last
  }

  /// Words of `size` off `point` along `normal`, as near as leaves every stroke clear of them.
  private static func frame(_ size: CGSize, by point: CGPoint, _ normal: CGPoint, clearOf strokes: [[CGPoint]])
    -> CGRect
  {
    let near = abs(normal.x) * size.width / 2 + abs(normal.y) * size.height / 2 + lineGap
    func frame(_ off: CGFloat) -> CGRect {
      CGRect(
        x: point.x + normal.x * off - size.width / 2, y: point.y + normal.y * off - size.height / 2,
        width: size.width, height: size.height)
    }
    for more in stride(from: CGFloat(0), through: 60, by: 2) {
      let frame = frame(near + more)
      if !strokes.contains(where: { crosses($0, frame.insetBy(dx: 2 - lineGap, dy: 2 - lineGap)) }) { return frame }
    }
    return frame(near)
  }

  /// How much is in the way of words at `frame`; 0 for nothing.
  private static func cost(of frame: CGRect, _ around: Surroundings, own: [[CGPoint]], in room: CGRect) -> CGFloat {
    let area = frame.width * frame.height
    let clear = frame.insetBy(dx: -3, dy: -3)
    var cost: CGFloat = room.contains(frame) ? 0 : 4 * area
    for box in around.boxes {
      let shared = clear.intersection(box)
      if !shared.isNull { cost += shared.width * shared.height }
    }
    for line in around.lines + own where crosses(line, clear) { cost += area / 2 }
    return cost
  }

  /// Whether any part of `line` is in `rect`.
  static func crosses(_ line: [CGPoint], _ rect: CGRect) -> Bool {
    zip(line, line.dropFirst()).contains { from, to in
      // The part of the segment inside each pair of sides, as shares of its length.
      var (enters, leaves) = (CGFloat(0), CGFloat(1))
      for (start, way, low, high) in [
        (from.x, to.x - from.x, rect.minX, rect.maxX), (from.y, to.y - from.y, rect.minY, rect.maxY),
      ] {
        if way == 0 {
          if start < low || start > high { return false }
          continue
        }
        let (a, b) = ((low - start) / way, (high - start) / way)
        (enters, leaves) = (max(enters, min(a, b)), min(leaves, max(a, b)))
      }
      return enters <= leaves
    }
  }
}
