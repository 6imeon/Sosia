import CoreGraphics
import Eyes
import Foundation

/// Finds a box's label among the lines of text read off the screen (plan 20). A label may wrap onto two or three
/// lines, and the reading may be a little off, so lines stacked under each other are joined, and a close match
/// counts. Of several matches, the closest reading wins, then the one nearest where the box was; nothing further
/// than `reach` from there counts.
nonisolated enum LabelSpotter {
  /// The most lines a label wraps onto.
  static let lineLimit = 3
  /// The share of a label's letters the reading may get wrong.
  static let tolerance = 0.25
  /// Labels this short must be read exactly: one wrong letter would match almost anything.
  static let shortLabel = 3
  /// How far from where a box was its label may be found: a pan or a scroll, not another part of the screen.
  static let reach: CGFloat = 600

  static func find(_ label: String, in seen: [SeenText], near expected: CGPoint, reach: CGFloat = reach) -> CGRect? {
    let wanted = normalised(label)
    guard !wanted.isEmpty else { return nil }
    let lines = seen.filter { !normalised($0.text).isEmpty }.sorted { $0.frame.minY < $1.frame.minY }
    var best: (frame: CGRect, misread: Int, distance: CGFloat)?
    for start in lines.indices {
      var group = [lines[start]]
      while group.count <= lineLimit {
        let joined = group.map { normalised($0.text) }.joined(separator: " ")
        let misread = distance(joined, wanted)
        if misread <= allowed(wanted) {
          let frame = group.dropFirst().reduce(group[0].frame) { $0.union($1.frame) }
          let distance = hypot(frame.midX - expected.x, frame.midY - expected.y)
          let better = best.map { (misread, distance) < ($0.misread, $0.distance) } ?? true
          if distance <= reach, better { best = (frame, misread, distance) }
          // Close enough may still lack its last line, and then its middle is too high: only an exact match ends the
          // search (plan 122).
          if misread == 0 { break }
        }
        // Only a line that is still part of the label is worth joining to.
        guard joined.count < wanted.count, let last = group.last,
          let next = lines.first(where: { Self.follows($0, last) && !group.contains($0) })
        else { break }
        group.append(next)
      }
    }
    return best?.frame
  }

  /// `line` sits just under `above`, centred with it, as a wrapped label's next line does.
  static func follows(_ line: SeenText, _ above: SeenText) -> Bool {
    let height = max(above.frame.height, 1)
    let gap = line.frame.minY - above.frame.maxY
    return gap > -height / 2 && gap < height && abs(line.frame.midX - above.frame.midX) < max(above.frame.width, 40)
  }

  /// How many letters of `wanted` may be misread.
  static func allowed(_ wanted: String) -> Int {
    wanted.count <= shortLabel ? 0 : max(1, Int((Double(wanted.count) * tolerance).rounded(.down)))
  }

  /// Lower case, accents dropped, only letters, digits and single spaces.
  static func normalised(_ text: String) -> String {
    let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    let kept = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
    return String(kept).split(separator: " ").joined(separator: " ")
  }

  /// Edit distance: letters added, removed or changed.
  static func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a)
    let b = Array(b)
    guard !a.isEmpty else { return b.count }
    guard !b.isEmpty else { return a.count }
    var previous = Array(0...b.count)
    for i in 1...a.count {
      var current = [i] + Array(repeating: 0, count: b.count)
      for j in 1...b.count {
        current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
      }
      previous = current
    }
    return previous[b.count]
  }
}
