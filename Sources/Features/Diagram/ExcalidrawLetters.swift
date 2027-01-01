import CoreGraphics
import Foundation

/// How wide words are in Excalidraw's own hand-drawn font, which isn't on the Mac, so that a paste centred on the pointer
/// lands where it was meant to, and an arrow is long enough for its words (plan 122).
///
/// The widths are measured from Excalifont Regular 1.000, by Excalidraw (`packages/excalidraw/fonts/Excalifont`, read on
/// 31 December 2026), under the SIL Open Font License 1.1. No part of the font itself is here.
nonisolated enum ExcalidrawLetters {
  /// Printable ASCII from the space to the tilde, in thousandths of the size.
  private static let widths: [CGFloat] = [
    400, 314, 371, 783, 721, 928, 718, 218, 441, 402, 525, 550, 257, 411, 274, 561,  // space to /
    664, 427, 700, 608, 585, 618, 640, 558, 636, 629, 264, 298, 550, 550, 550, 466,  // 0 to ?
    829, 676, 761, 629, 780, 707, 661, 780, 573, 545, 569, 613, 543, 766, 632, 767,  // @ to O
    698, 768, 736, 622, 857, 730, 592, 786, 628, 564, 832, 472, 589, 497, 510, 670,  // P to _
    600, 576, 555, 504, 605, 537, 497, 555, 567, 244, 328, 533, 225, 663, 526, 600,  // ` to o
    537, 539, 412, 543, 553, 548, 525, 693, 591, 530, 572, 504, 299, 544, 669,  // p to ~
  ]
  private static let marks: [Character: CGFloat] = [
    "“": 412, "”": 428, "‘": 304, "’": 304, "–": 702, "…": 709, "€": 713, "£": 710, "°": 412,
  ]
  /// The mean of its Cyrillic, Greek and other Latin letters.
  private static let other: CGFloat = 610
  /// Chinese, Japanese and Korean come from another font, a square each.
  private static let square: CGFloat = 1000

  static func width(of text: String, size: CGFloat) -> CGFloat {
    text.reduce(0) { $0 + width(of: $1) } * size / 1000
  }

  private static func width(of letter: Character) -> CGFloat {
    if let known = marks[letter] { return known }
    // é is as wide as e, near enough.
    guard let first = String(letter).decomposedStringWithCanonicalMapping.unicodeScalars.first else { return 0 }
    if (32...126).contains(first.value) { return widths[Int(first.value) - 32] }
    return first.properties.isIdeographic || (0x3040...0x30FF).contains(first.value) || first.value >= 0x1F000
      || (0x1100...0x11FF).contains(first.value)
      ? square : other
  }
}
