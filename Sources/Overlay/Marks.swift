import AppKit

/// A pointer dot or a highlight box on the stage (docs/research/eyes-hands-safety.md §9). Plain shapes until plan
/// 07's look.
struct Mark: Equatable {
  enum Kind: Equatable {
    case pointer
    case box
  }

  let serial: Int
  let kind: Kind
  /// AppKit global coordinates (origin bottom left of the primary screen).
  let rect: CGRect
  let label: String?
  let sticky: Bool
}

/// Converting the tools' Quartz rects (origin top left of the primary screen) to AppKit's, and placing marks on a
/// screen. Pure, so it can be tested without a display.
enum MarkGeometry {
  static func cocoa(_ quartz: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: quartz.minX, y: primaryHeight - quartz.maxY, width: quartz.width, height: quartz.height)
  }

  /// The marks that touch `screen`, in that screen's own coordinates.
  static func local(_ marks: [Mark], on screen: CGRect) -> [Mark] {
    marks.compactMap { mark in
      guard mark.rect.insetBy(dx: -1, dy: -1).intersects(screen) else { return nil }
      return Mark(
        serial: mark.serial, kind: mark.kind, rect: mark.rect.offsetBy(dx: -screen.minX, dy: -screen.minY),
        label: mark.label, sticky: mark.sticky)
    }
  }

  /// A pointer dot's square around the point.
  static func dot(at point: CGPoint, primaryHeight: CGFloat) -> CGRect {
    let flipped = CGPoint(x: point.x, y: primaryHeight - point.y)
    return CGRect(x: flipped.x - dotSize / 2, y: flipped.y - dotSize / 2, width: dotSize, height: dotSize)
  }

  static let dotSize: CGFloat = 18
}

/// Draws the marks on one screen's stage. Layers only: it never takes a click.
final class MarksView: NSView {
  private static let tint = NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.2, alpha: 1)

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// Replaces what is drawn with `marks`, in this view's coordinates.
  func show(_ marks: [Mark]) {
    guard let layer else { return }
    layer.sublayers?.forEach { $0.removeFromSuperlayer() }
    for mark in marks {
      let shape = CALayer()
      shape.frame = mark.rect
      switch mark.kind {
      case .pointer:
        shape.cornerRadius = mark.rect.width / 2
        shape.backgroundColor = Self.tint.withAlphaComponent(0.85).cgColor
        shape.borderColor = NSColor.white.cgColor
        shape.borderWidth = 2
      case .box:
        shape.frame = mark.rect.insetBy(dx: -4, dy: -4)
        shape.cornerRadius = 6
        shape.borderColor = Self.tint.cgColor
        shape.borderWidth = 3
        shape.backgroundColor = Self.tint.withAlphaComponent(0.08).cgColor
      }
      layer.addSublayer(shape)
      if let label = mark.label, !label.isEmpty { layer.addSublayer(Self.label(label, under: shape.frame)) }
    }
  }

  private static func label(_ text: String, under rect: CGRect) -> CALayer {
    let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    let words = String(text.prefix(60))
    let width = (words as NSString).size(withAttributes: [.font: font]).width + 16
    let tag = CATextLayer()
    tag.string = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: NSColor.white])
    tag.alignmentMode = .center
    tag.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    tag.backgroundColor = tint.cgColor
    tag.cornerRadius = 9
    tag.frame = CGRect(x: rect.midX - width / 2, y: rect.minY - 24, width: width, height: 18)
    return tag
  }
}
