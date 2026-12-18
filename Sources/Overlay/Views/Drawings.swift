import AppKit
import QuartzCore

/// A point marker or a highlight box on the stage (docs/research/eyes-hands-safety.md §9), in the Edge look
/// (docs/research/edge-look.md §6.3).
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

/// Converting the tools' Quartz rects to AppKit's, and placing marks on a screen. Pure, so it can be tested without
/// a display.
enum MarkGeometry {
  static func cocoa(_ quartz: CGRect, primaryHeight: CGFloat) -> CGRect {
    ScreenSpace.appKit(fromAX: quartz, primaryHeight: primaryHeight)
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

  /// A point marker's square around the point.
  static func dot(at point: CGPoint, primaryHeight: CGFloat) -> CGRect {
    let flipped = ScreenSpace.appKit(fromAX: point, primaryHeight: primaryHeight)
    return CGRect(x: flipped.x - dotSize / 2, y: flipped.y - dotSize / 2, width: dotSize, height: dotSize)
  }

  /// The marker's dot: 10 pt.
  static let dotSize: CGFloat = 10
  /// Boxes and the target ring sit 3 pt outside what they mark.
  static let outset: CGFloat = 3

  /// A highlight box's corner radius: min(14, height / 2).
  static func boxRadius(for rect: CGRect) -> CGFloat { min(14, rect.height / 2) }
}

/// Draws one screen's marks. Layers only: it never takes a click.
final class MarksView: NSView {
  private var theme = Theme.day
  private var shown: [Mark] = []
  private var layers: [Int: CALayer] = [:]

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func apply(_ theme: Theme) {
    guard theme != self.theme else { return }
    self.theme = theme
    let marks = shown
    shown = []
    layers.values.forEach { $0.removeFromSuperlayer() }
    layers = [:]
    show(marks)
  }

  /// Replaces what is drawn with `marks`, in this view's coordinates. New marks fade in over 200 ms.
  func show(_ marks: [Mark]) {
    guard let layer else { return }
    let keep = Set(marks.map(\.serial))
    for (serial, old) in layers where !keep.contains(serial) {
      old.removeFromSuperlayer()
      layers[serial] = nil
    }
    for mark in marks where layers[mark.serial] == nil {
      let drawn = draw(mark)
      layers[mark.serial] = drawn
      layer.addSublayer(drawn)
      let fadeIn = CABasicAnimation(keyPath: "opacity")
      fadeIn.fromValue = 0
      fadeIn.toValue = 1
      fadeIn.duration = Tokens.Time.markFade
      fadeIn.timingFunction = Curves.easeOutTiming
      drawn.add(fadeIn, forKey: "fade")
    }
    shown = marks
  }

  private func draw(_ mark: Mark) -> CALayer {
    let group = CALayer()
    group.frame = bounds
    switch mark.kind {
    case .pointer:
      // A 10 pt dot in the orb's body with a 2 pt white ring and the ripple's glow.
      let dot = CALayer()
      dot.frame = mark.rect
      dot.cornerRadius = mark.rect.width / 2
      dot.backgroundColor = theme.body.cgColor
      dot.borderColor = CGColor(gray: 1, alpha: 1)
      dot.borderWidth = 2
      dot.shadowColor = theme.glow.cgColor
      dot.shadowOpacity = 0.9
      dot.shadowRadius = 8
      dot.shadowOffset = .zero
      group.addSublayer(dot)
    case .box:
      let box = CALayer()
      box.frame = mark.rect.insetBy(dx: -MarkGeometry.outset, dy: -MarkGeometry.outset)
      box.cornerRadius = MarkGeometry.boxRadius(for: box.frame)
      box.borderColor = theme.body.opacity(0.85).cgColor
      box.borderWidth = 2
      box.backgroundColor = theme.glow.opacity(0.12).cgColor
      group.addSublayer(box)
    }
    if let label = mark.label, !label.isEmpty { group.addSublayer(tag(label, under: mark.rect)) }
    return group
  }

  /// A small glass tag under the mark: padding 7 × 11, radius 13, 12.5 pt semibold.
  private func tag(_ text: String, under rect: CGRect) -> CALayer {
    let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    let words = String(text.prefix(60))
    let size = (words as NSString).size(withAttributes: [.font: font])
    let tag = CALayer()
    tag.frame = CGRect(
      x: (rect.midX - size.width / 2 - 11).rounded(), y: (rect.minY - 8 - size.height - 14).rounded(),
      width: (size.width + 22).rounded(.up), height: (size.height + 14).rounded(.up))
    tag.cornerRadius = 13
    tag.backgroundColor = theme.window.opacity(0.92).cgColor
    tag.borderColor = theme.glassLine.cgColor
    tag.borderWidth = 0.5
    tag.shadowColor = theme.shadow.cgColor
    tag.shadowOpacity = 1
    tag.shadowRadius = 10
    tag.shadowOffset = CGSize(width: 0, height: -4)
    let label = CATextLayer()
    label.string = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: theme.ink.nsColor])
    label.alignmentMode = .center
    label.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    label.frame = CGRect(x: 11, y: 7, width: tag.frame.width - 22, height: size.height)
    tag.addSublayer(label)
    return tag
  }
}

/// The light round the thing waiting for Return (edge-look.md §1.5, §6.4): a 2 pt ring 3 pt outside the target,
/// radius 14, in the edge light's conic colours, turning with it, and a soft glow outside.
final class TargetRing {
  let layer = CALayer()
  private let gradient = CAGradientLayer()
  private let ringMask = CAShapeLayer()
  private let glow = CAShapeLayer()
  private let glowMask = CAShapeLayer()

  init() {
    layer.opacity = 0
    gradient.type = .conic
    gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
    // Stops: 0° clear, 60° glow, 120° body, 180° clear, 260° glow, 330° clear.
    gradient.locations = [0, 60, 120, 180, 260, 330, 360].map { NSNumber(value: $0 / 360.0) }
    ringMask.fillColor = nil
    ringMask.strokeColor = CGColor(gray: 0, alpha: 1)
    ringMask.lineWidth = 2
    gradient.mask = ringMask
    glow.fillColor = nil
    glow.lineWidth = 2
    glow.shadowOffset = .zero
    glow.shadowRadius = 17
    glow.shadowOpacity = 1
    // The glow is outside the ring only, as CSS's box-shadow is: the inside is masked off.
    glowMask.fillRule = .evenOdd
    glowMask.fillColor = CGColor(gray: 0, alpha: 1)
    glow.mask = glowMask
    layer.addSublayer(glow)
    layer.addSublayer(gradient)
  }

  func apply(_ theme: Theme) {
    without {
      let clear = theme.glow.opacity(0).cgColor
      gradient.colors = [clear, theme.glow.cgColor, theme.body.cgColor, clear, theme.glow.cgColor, clear, clear]
      glow.strokeColor = theme.glow.opacity(0.55).cgColor
      glow.shadowColor = theme.glow.opacity(0.55).cgColor
    }
  }

  /// Rings `target` (local points), or hides when nil.
  func show(around target: CGRect?) {
    guard let target else {
      without { layer.opacity = 0 }
      return
    }
    // The mockup's ring: from 1 to 3 pt outside the target, 14 pt round its outer edge. Its glow is the target's
    // own box-shadow (0 0 34px 2px): from the target's edge outwards.
    let outer = target.insetBy(dx: -MarkGeometry.outset, dy: -MarkGeometry.outset)
    let room: CGFloat = 60
    without {
      layer.frame = outer.insetBy(dx: -room, dy: -room)
      let ring = CGRect(origin: CGPoint(x: room, y: room), size: outer.size)
      let inner = ring.insetBy(dx: MarkGeometry.outset, dy: MarkGeometry.outset)
      gradient.frame = layer.bounds
      ringMask.frame = layer.bounds
      ringMask.path = CGPath(
        roundedRect: ring.insetBy(dx: 1, dy: 1), cornerWidth: 13, cornerHeight: 13, transform: nil)
      glow.frame = layer.bounds
      glow.path = CGPath(roundedRect: inner.insetBy(dx: -1, dy: -1), cornerWidth: 12, cornerHeight: 12, transform: nil)
      glowMask.frame = layer.bounds
      let mask = CGMutablePath()
      mask.addRect(layer.bounds)
      mask.addRoundedRect(in: inner, cornerWidth: 11, cornerHeight: 11)
      glowMask.path = mask
      layer.opacity = 1
    }
  }

  /// Turns the colours to start at `degrees`, clockwise from 12 o'clock, as the edge light does.
  func turn(to degrees: Double) {
    let radians = degrees * .pi / 180
    // Unit coordinates are y up here: 12 o'clock is +y.
    without {
      gradient.endPoint = CGPoint(x: 0.5 + 0.5 * sin(radians), y: 0.5 + 0.5 * cos(radians))
    }
  }
}
