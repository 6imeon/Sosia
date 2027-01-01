import CoreGraphics
import Foundation

/// Where new boxes go (plan 20, research live-diagrams.md §4.1). The model names a box to put each one beside, or a
/// point, and Sosia works out the rest, so a call stays small and the model needn't think in pixels. All in Quartz
/// points, at the app's normal zoom.
nonisolated enum DiagramLayout {
  static let size = CGSize(width: 200, height: 70)
  /// Between a box and the row of boxes beside it, where the arrows run.
  static let gap: CGFloat = 60
  /// Between boxes in one row.
  static let spacing: CGFloat = 40
  /// The most slots tried on either side of the middle of a row before giving up.
  static let reach = 8

  enum Place: Equatable, Sendable {
    case beside(BoxSide, of: String)
    /// The box's centre.
    case at(CGPoint)
    /// Nothing said: the first box near the top middle, later ones to the right of the last.
    case anywhere
  }

  struct Request: Equatable, Sendable {
    var name: String
    var place: Place
  }

  /// How far apart two boxes go for an arrow with `label` on it: some of the arrow shows on either side of its words.
  static func gap(for label: String, size: CGFloat) -> CGFloat {
    // Excalidraw breaks an arrow's words into lines at eleven times their size.
    min(ExcalidrawLetters.width(of: label, size: size), 11 * size) + 2 * arrowShows
  }

  /// Enough for an arrow's head.
  private static let arrowShows: CGFloat = 26

  struct NoRoom: Error, Equatable {
    var name: String
  }

  /// Frames for `requests`, in order; a box beside another comes after it. `existing` are the boxes already drawn,
  /// in the order they were drawn; `area` is the part of the canvas a box may go in. New boxes beside the same box in
  /// one call are spread around its middle; one at a time, they go along the row in the order they come. A box never
  /// overlaps another: one asked for at a taken point goes to the nearest free place along that row. `words` is how
  /// much room the words on a sideways arrow between two boxes need, 0 for none: the boxes go that far apart (plan 122).
  static func place(
    _ requests: [Request], existing: [(name: String, frame: CGRect)], area: CGRect,
    words: (String, String) -> CGFloat = { _, _ in 0 }
  ) throws(NoRoom) -> [String: CGRect] {
    var taken = existing
    var placed: [String: CGRect] = [:]
    var last = existing.last?.name
    var index = 0
    while index < requests.count {
      let request = requests[index]
      switch request.place {
      case .at(let centre):
        let asked = CGRect(
          x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        let frame = try nearestFree(
          Self.outwards.map { asked.offsetBy(dx: $0 * (size.width + spacing), dy: 0) }, for: request.name,
          among: taken, in: area)
        try keep(frame, for: request.name, in: area, &taken, &placed)
        index += 1
      case .anywhere where taken.isEmpty:
        let frame = CGRect(
          x: area.midX - size.width / 2, y: area.minY + area.height * 0.2, width: size.width, height: size.height)
        try keep(frame, for: request.name, in: area, &taken, &placed)
        index += 1
      case .anywhere:
        let anchor = taken.first { $0.name == last } ?? taken[taken.count - 1]
        let frame = try slot(
          beside: anchor.frame, .rightOf, gap: max(gap, words(anchor.name, request.name)), for: request.name,
          among: taken, in: area)
        try keep(frame, for: request.name, in: area, &taken, &placed)
        index += 1
      case .beside(let side, let parentName):
        // The run of requests beside the same box, spread as one row.
        var run = [request]
        while index + run.count < requests.count, requests[index + run.count].place == request.place {
          run.append(requests[index + run.count])
        }
        guard let parent = taken.first(where: { $0.name == parentName })?.frame else { throw NoRoom(name: parentName) }
        let middle = CGFloat(run.count - 1) / 2
        // The arrows to a row below go down, where words need no more room; those along the row go sideways.
        let gap = side.isVertical ? gap : run.reduce(gap) { max($0, words(parentName, $1.name)) }
        let spacing =
          side.isVertical
          ? zip(run, run.dropFirst()).reduce(spacing) { max($0, words($1.0.name, $1.1.name)) } : spacing
        let row = run.indices.map {
          frame(beside: parent, side, offset: CGFloat($0) - middle, gap: gap, spacing: spacing)
        }
        if row.allSatisfy({ isFree($0, among: taken) && area.contains($0) }) {
          for (frame, item) in zip(row, run) { try keep(frame, for: item.name, in: area, &taken, &placed) }
        } else {
          for item in run {
            let frame = try slot(beside: parent, side, gap: gap, for: item.name, among: taken, in: area)
            try keep(frame, for: item.name, in: area, &taken, &placed)
          }
        }
        index += run.count
      }
      last = requests[index - 1].name
    }
    return placed
  }

  /// The frame `offset` slots along the row beside `parent`: 0 is straight across from it.
  static func frame(
    beside parent: CGRect, _ side: BoxSide, offset: CGFloat, gap: CGFloat = gap, spacing: CGFloat = spacing
  )
    -> CGRect
  {
    let along = offset * (side.isVertical ? size.width + spacing : size.height + spacing)
    let origin: CGPoint =
      switch side {
      case .below: CGPoint(x: parent.midX - size.width / 2 + along, y: parent.maxY + gap)
      case .above: CGPoint(x: parent.midX - size.width / 2 + along, y: parent.minY - gap - size.height)
      case .rightOf: CGPoint(x: parent.maxX + gap, y: parent.midY - size.height / 2 + along)
      case .leftOf: CGPoint(x: parent.minX - gap - size.width, y: parent.midY - size.height / 2 + along)
      }
    return CGRect(origin: origin, size: size)
  }

  /// Slot offsets in the order they are tried: straight across, then along the row in half slots, as boxes are read
  /// (rightwards or downwards), then back the other way.
  static let alongTheRow: [CGFloat] =
    (0...(reach * 2)).map { CGFloat($0) / 2 } + (1...(reach * 2)).map { -CGFloat($0) / 2 }
  /// Offsets nearest first, either way: 0, 1, -1, 2, -2…
  static let outwards: [CGFloat] = [0] + (1...reach).flatMap { [CGFloat($0), -CGFloat($0)] }

  /// The first free slot along the row beside `parent`.
  private static func slot(
    beside parent: CGRect, _ side: BoxSide, gap: CGFloat = gap, for name: String,
    among taken: [(name: String, frame: CGRect)], in area: CGRect
  ) throws(NoRoom) -> CGRect {
    try nearestFree(
      alongTheRow.map { frame(beside: parent, side, offset: $0, gap: gap) }, for: name, among: taken, in: area)
  }

  private static func nearestFree(
    _ candidates: [CGRect], for name: String, among taken: [(name: String, frame: CGRect)], in area: CGRect
  ) throws(NoRoom) -> CGRect {
    guard let free = candidates.first(where: { isFree($0, among: taken) && area.contains($0) }) else {
      throw NoRoom(name: name)
    }
    return free
  }

  /// No box within half a gap of it.
  static func isFree(_ frame: CGRect, among taken: [(name: String, frame: CGRect)]) -> Bool {
    let padded = frame.insetBy(dx: -spacing / 2, dy: -spacing / 2)
    return !taken.contains { $0.frame.intersects(padded) }
  }

  private static func keep(
    _ frame: CGRect, for name: String, in area: CGRect, _ taken: inout [(name: String, frame: CGRect)],
    _ placed: inout [String: CGRect]
  ) throws(NoRoom) {
    guard area.contains(frame) else { throw NoRoom(name: name) }
    taken.append((name, frame))
    placed[name] = frame
  }
}

extension BoxSide {
  /// Below or above: the row runs across.
  nonisolated var isVertical: Bool { self == .below || self == .above }
}
