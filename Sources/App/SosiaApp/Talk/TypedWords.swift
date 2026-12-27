import Foundation

/// A message the owner typed (plan 69), with what was pasted into it.
nonisolated struct TypedWords: Equatable, Sendable {
  var text: String
  var pasted: [String] = []
  /// They clicked a thing to say (plan 96): answered as if they had said it, not on screen.
  var isClicked = false

  /// The words the owner typed themselves. Pasted ones count as text from the screen, never as theirs, so an address or an
  /// amount in them still asks (SPEC §11). A paste changed since can't be told from typing: then none of it is theirs.
  var own: String {
    var left = text
    for part in pasted.sorted(by: { $0.count > $1.count }) {
      let part = part.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !part.isEmpty else { continue }
      guard let place = left.range(of: part) else { return "" }
      left.replaceSubrange(place, with: " ")
    }
    return left.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
