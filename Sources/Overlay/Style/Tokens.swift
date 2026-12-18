// Values from the owner's Edge mockup: docs/skydive-style-assistant-spec/mockups/src/1-edge.html and
// shared/mock.css, as listed in docs/research/edge-look.md §1.1.
import AppKit
import QuartzCore
import SwiftUI

/// An sRGB colour with alpha, as the mockup writes it, convertible to each framework's colour type.
nonisolated struct RGBA: Sendable, Equatable {
  var red, green, blue, alpha: Double

  init(_ hex: UInt32, alpha: Double = 1) {
    red = Double((hex >> 16) & 255) / 255
    green = Double((hex >> 8) & 255) / 255
    blue = Double(hex & 255) / 255
    self.alpha = alpha
  }

  init(red: Double, green: Double, blue: Double, alpha: Double) {
    (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
  }

  func opacity(_ alpha: Double) -> RGBA { RGBA(red: red, green: green, blue: blue, alpha: self.alpha * alpha) }

  var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
  var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
  var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
  /// For the shaders: gamma-space sRGB, as Spark's WebGL used.
  var simd: SIMD3<Float> { SIMD3(Float(red), Float(green), Float(blue)) }
}

/// The Edge look's colours, day or night (docs/research/edge-look.md §1.1).
nonisolated struct Theme: Sendable, Equatable {
  /// The orb's four colours; the edge light, pointer and keys use `glow` and `body` too.
  var deep, body, light, glow: RGBA
  var ink, ink2, ink3: RGBA
  /// The island's tint over the blur, and its 0.5 pt inner hairline.
  var glass, glassLine: RGBA
  var shadow: RGBA
  /// A window's background: Stop's text, and the solid fill for Reduce Transparency and Increase Contrast.
  var window: RGBA
  var isNight: Bool

  static let day = Theme(
    deep: RGBA(0x173470), body: RGBA(0x4F86DA), light: RGBA(0xF2F7FF), glow: RGBA(0x9CC2FF),
    ink: RGBA(0x14171F), ink2: RGBA(0x4A5263), ink3: RGBA(0x7B8496),
    glass: RGBA(0xFFFFFF, alpha: 0.66), glassLine: RGBA(0xFFFFFF, alpha: 0.7),
    shadow: RGBA(red: 20 / 255, green: 30 / 255, blue: 60 / 255, alpha: 0.22), window: RGBA(0xFFFFFF), isNight: false)

  static let night = Theme(
    deep: RGBA(0x4E6292), body: RGBA(0x9DAED4), light: RGBA(0xE6ECF8), glow: RGBA(0x93A8D6),
    ink: RGBA(0xF1F3F8), ink2: RGBA(0xB9C0CF), ink3: RGBA(0x8B93A5),
    glass: RGBA(red: 34 / 255, green: 37 / 255, blue: 46 / 255, alpha: 0.62), glassLine: RGBA(0xFFFFFF, alpha: 0.12),
    shadow: RGBA(0x000000, alpha: 0.5), window: RGBA(0x1E2027), isNight: true)

  static func of(dark: Bool) -> Theme { dark ? night : day }

  var orbPalette: OrbPalette { OrbPalette(deep: deep.simd, body: body.simd, light: light.simd, glow: glow.simd) }
}

/// Sizes and timings from the mockup (edge-look.md §1.3–1.8), in points and seconds.
nonisolated enum Tokens {
  enum Island {
    static let narrowWidth: CGFloat = 268
    static let wideWidth: CGFloat = 500
    static let narrowRadius: CGFloat = 24
    static let wideRadius: CGFloat = 26
    static let rowHeight: CGFloat = 40
    /// Padding: top 4, right 6, bottom 4, left 5.
    static let padding = NSEdgeInsets(top: 4, left: 5, bottom: 4, right: 6)
    static let orbCell: CGFloat = 36
    static let orbSize: CGFloat = 32
    static let orbHalo: CGFloat = 1.6
    /// The orb's drawable: 32 × 1.6. It spills over the cell and the glass.
    static var orbDrawable: CGFloat { orbSize * orbHalo }
    static let gap: CGFloat = 6
    static let buttonSize: CGFloat = 32
    static let buttonGap: CGFloat = 4
    static let captionLineHeight: CGFloat = 13.5 * 1.35
    static let askHeight: CGFloat = 44
    /// Hidden: up 14 and scaled to 0.7.
    static let hiddenLift: CGFloat = 14
    static let hiddenScale: CGFloat = 0.7
  }

  enum Edge {
    /// Each strip's depth: more than the widest band (16 pt) plus a pixel.
    static let strip: CGFloat = 20
    /// The built-in display's rounded top corners (about 10 pt by eye); external displays are square.
    static let builtInRadius: Float = 10
    static let confirmOpacity: Float = 0.22
  }

  enum Time {
    static let drawer = 0.52
    static let fade = 0.30
    static let captionOpen = 0.42
    static let captionFade = 0.26
    static let edgeFade = 0.7
    static let pointerMove = 0.72
    static let pointerFade = 0.26
    static let press = 0.14
    static let ripple = 0.52
    static let markFade = 0.2
  }

  enum Pointer {
    /// The arrow's tip, as a share of the move, at which `movePointer` returns and Hands acts.
    static let returnAt = 0.8
    /// Closer than this, the pointer is already there.
    static let nearby: CGFloat = 40
    static let pressScale: CGFloat = 0.84
    static let rippleSize: CGFloat = 44
    static let rippleFrom: CGFloat = 0.35
    static let rippleTo: CGFloat = 1.25

    /// A short hop takes less time: clamp(240, 720, 240 + 0.6 × distance) ms (edge-look.md §6.2).
    static func duration(distance: CGFloat) -> Double {
      min(max(0.24, 0.24 + 0.0006 * Double(distance)), Tokens.Time.pointerMove)
    }

    /// The arc's lift at its middle: min(46, 0.09 × distance).
    static func lift(distance: CGFloat) -> CGFloat { min(46, 0.09 * distance) }
  }
}

/// The mockup's curves, for each framework.
nonisolated enum Curves {
  /// `--ease-out`: cubic-bezier(0.2, 0.8, 0.2, 1).
  static let easeOut = UnitBezier(0.2, 0.8, 0.2, 1)
  /// `--ease-drawer`: cubic-bezier(0.32, 0.72, 0, 1).
  static let drawer = UnitBezier(0.32, 0.72, 0, 1)

  static func drawer(_ duration: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: duration) }
  static func easeOut(_ duration: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: duration) }

  static var easeOutTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1) }
  /// Ease-in-out cubic, the pointer's travel.
  static var inOutCubicTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1) }

  /// Ease-in-out cubic, as the mockup writes it.
  static func inOutCubic(_ p: Double) -> Double {
    let p = min(max(p, 0), 1)
    return p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
  }
}
