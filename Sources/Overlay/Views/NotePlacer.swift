import CoreGraphics

/// Where a note goes (plan 24; docs/research/screen-notes.md §3.2–3.3): beside what it is about, or in the screen's
/// emptiest spot near the island, never over its anchor or Sosia's own things. Pure, in Quartz points (y down).
nonisolated enum NotePlacer {
  struct Spot: Equatable {
    var frame: CGRect
    var besideAnchor: Bool
    /// From the screen's brightness under the spot; nil when Sosia can't see the screen.
    var tone: NoteTone?
  }

  /// Between a note and its anchor.
  static let gap: CGFloat = 12
  /// Between a callout and its anchor, so a small control and its neighbours stay clear (plan 25).
  static let lineGap: CGFloat = 40
  /// The furthest a callout goes from its anchor's edge.
  static let lineReach: CGFloat = 160
  /// What a scan spot pays beside a callout's sides: less than for a note, so quiet space a little away wins.
  static let lineScanPenalty = 2.0
  /// Clear space round whatever a note must not cover.
  static let room: CGFloat = 8
  /// The scan's step across the screen.
  static let step: CGFloat = 24
  /// Over this brightness (0–1), the note is dark.
  static let bright = 0.55
  /// What a spot from the scan pays, next to one of the anchor's sides: as if 50 pt further away.
  static let scanPenalty = 5.0

  /// The best spot for a note of `size`. `visible` is the screen less the menu bar and Dock; `home` is where a note
  /// with no anchor would rather be (under the island); `keepOut` are Sosia's own things and other notes. `stay` is
  /// where a rewritten note is now: it stays there if that is still free.
  static func place(
    size: CGSize, anchor: CGRect?, line: Bool = false, home: CGPoint, visible: CGRect, keepOut: [CGRect],
    busy: BusyMap?, stay: CGRect? = nil
  ) -> Spot {
    let blocked = (keepOut + [anchor].compactMap { $0 }).map { $0.insetBy(dx: -room, dy: -room) }
    var best: (frame: CGRect, cost: Double, beside: Bool)?
    // Busy cells cost most; then the distance: from the anchor's edge, or from home; then a small penalty that
    // prefers right, left, below, above, then the scan.
    func consider(_ frame: CGRect, beside: Bool, penalty: Double) {
      let away = anchor.map { distance(between: frame, and: $0) } ?? hypot(frame.midX - home.x, frame.midY - home.y)
      let least = Double(away) / 10 + penalty
      // First, as it is quick and rules most spots out: too far away to win, however quiet.
      if let best, least >= best.cost { return }
      guard visible.contains(frame), !blocked.contains(where: { $0.intersects(frame) }) else { return }
      let cost = (busy?.busyShare(of: frame) ?? 0) * 1000 + least
      if best.map({ cost < $0.cost }) ?? true { best = (frame, cost, beside) }
    }
    if let stay {
      // Kept from the top-left, where reading starts; it wins whenever it is free.
      consider(
        CGRect(origin: stay.origin, size: size), beside: anchor.map { !$0.intersects(stay) } ?? false,
        penalty: -.infinity)
      if let best { return spot(best.frame, beside: best.beside, busy: busy) }
    }
    if let anchor {
      for (index, frame) in sides(of: anchor, size: size, gap: line ? lineGap : gap).enumerated() {
        consider(keep(frame, in: visible), beside: true, penalty: Double(index) * 0.5)
      }
    }
    var y = visible.minY
    while y + size.height <= visible.maxY {
      var x = visible.minX
      while x + size.width <= visible.maxX {
        let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        if line, let anchor {
          // A callout stands off far enough for its line to show, and near enough for it to read; the line, not
          // nearness, says what it is about.
          if (lineGap...lineReach).contains(distance(between: frame, and: anchor)) {
            consider(frame, beside: true, penalty: lineScanPenalty)
          }
        } else {
          consider(frame, beside: false, penalty: anchor == nil ? 0 : scanPenalty)
        }
        x += step
      }
      y += step
    }
    // Nothing free that leaves the anchor clear (a big anchor, such as a whole page): anywhere else that is free.
    if best == nil, anchor != nil {
      let free = place(size: size, anchor: nil, home: home, visible: visible, keepOut: keepOut, busy: busy)
      return Spot(frame: free.frame, besideAnchor: false, tone: free.tone)
    }
    // Nowhere free: under the island, over whatever is there.
    let frame =
      best?.frame
      ?? keep(CGRect(x: home.x - size.width / 2, y: home.y, width: size.width, height: size.height), in: visible)
    return spot(frame, beside: best?.beside ?? false, busy: busy)
  }

  private static func spot(_ frame: CGRect, beside: Bool, busy: BusyMap?) -> Spot {
    Spot(
      frame: frame, besideAnchor: beside,
      tone: busy?.brightness(of: frame).map { $0 > bright ? NoteTone.dark : .light })
  }

  /// Whether a card of `size` fits the room found for it.
  static func holds(_ room: CGRect, _ size: CGSize) -> Bool { size.width <= room.width && size.height <= room.height }

  /// Where a card of `size` goes in the `room` found for it: at its top left, unless the anchor is to the right of the
  /// room or below it; then against that side, so a short callout isn't left far from its control (plan 54).
  static func settled(_ size: CGSize, in room: CGRect, by anchor: CGRect) -> CGRect {
    CGRect(
      x: anchor.minX >= room.maxX ? max(room.minX, room.maxX - size.width) : room.minX,
      y: anchor.minY >= room.maxY ? max(room.minY, room.maxY - size.height) : room.minY,
      width: size.width, height: size.height)
  }

  /// Right of the anchor, left, below, then above, each `gap` away and lined up with its top or left edge.
  static func sides(of anchor: CGRect, size: CGSize, gap: CGFloat = gap) -> [CGRect] {
    [
      CGRect(x: anchor.maxX + gap, y: anchor.minY, width: size.width, height: size.height),
      CGRect(x: anchor.minX - gap - size.width, y: anchor.minY, width: size.width, height: size.height),
      CGRect(x: anchor.minX, y: anchor.maxY + gap, width: size.width, height: size.height),
      CGRect(x: anchor.minX, y: anchor.minY - gap - size.height, width: size.width, height: size.height),
    ]
  }

  /// The shortest distance between two rects; 0 when they touch or overlap.
  static func distance(between a: CGRect, and b: CGRect) -> CGFloat {
    hypot(max(0, b.minX - a.maxX, a.minX - b.maxX), max(0, b.minY - a.maxY, a.minY - b.maxY))
  }

  /// Slid, not cut, to lie inside `visible` where it fits.
  static func keep(_ frame: CGRect, in visible: CGRect) -> CGRect {
    var frame = frame
    frame.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width))
    frame.origin.y = min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
    return frame
  }
}
