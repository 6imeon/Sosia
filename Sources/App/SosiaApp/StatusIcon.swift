import AppKit

/// The menu bar fallback: the orb as one colour, a disc with its highlight cut out (plan 12, option b). A template
/// image, so macOS tints it for light and dark menu bars and for the pressed state. The menu bar shows the colour
/// orb from `Overlay.menuBarOrb(points:)` once it is drawn (plan 13); this disc shows until then, or if Metal is missing.
enum StatusIcon {
  static let size = NSSize(width: 18, height: 18)

  /// The disc, and the highlight up and to the left of its centre, in the image's y-up points.
  static let disc = NSRect(x: 2, y: 2, width: 14, height: 14)
  static let highlight = NSRect(x: 4.4, y: 9, width: 4.4, height: 4.4)

  static func image() -> NSImage {
    let image = NSImage(size: size, flipped: false) { _ in
      let path = NSBezierPath(ovalIn: disc)
      path.append(NSBezierPath(ovalIn: highlight))
      path.windingRule = .evenOdd
      NSColor.black.setFill()
      path.fill()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Sosia"
    return image
  }
}
