// The edge light's motion, from docs/skydive-style-assistant-spec/mockups/src/1-edge.html (its per-frame `ea` and
// level), as written up in docs/research/edge-look.md §1.4 and §3.5.

import CoreGraphics
import Foundation

/// Matches the shader's `EdgeUniforms` (`ShaderCompileTests`: 96 bytes, `glow` at 64).
nonisolated struct EdgeUniforms {
  var res: SIMD2<Float>
  var origin: SIMD2<Float>
  var screen: SIMD2<Float>
  var scale: Float
  var radius: Float
  var angle: Float
  var opacity: Float
  var line: Float
  var band: Float
  var blur: Float
  var bandAlpha: Float
  var glow: SIMD3<Float>
  var body: SIMD3<Float>
}

/// The edge light: turns with the voices, fades in over 700 ms, and dims to 0.22 while something waits for the user.
nonisolated struct EdgeAnimator {
  /// The conic gradient's start, degrees clockwise from 12 o'clock.
  var angleDeg: Double = 0
  var level: Float = 0
  var opacity: Float = 0
  private var fadeFrom: Float = 0
  private var fadeTo: Float = 0
  private var fadeStart: Double = 0

  /// Starts a fade to `target` from wherever the light is now. `now` in seconds.
  mutating func fade(to target: Float, now: Double) {
    guard target != fadeTo else { return }
    fadeFrom = opacity
    fadeTo = target
    fadeStart = now
  }

  /// Whether the light is fully out and not fading: nothing to draw.
  var isDark: Bool { opacity == 0 && fadeTo == 0 }

  /// - Parameter lv: the driving level (`drivingLevel`), raw; smoothed here at 14/s.
  mutating func step(dt rawDt: Double, now: Double, phase: OverlayPhase, level lv: Float, reduceMotion: Bool) {
    let dt = min(max(rawDt, 0), 0.08)
    level = approach(level, min(max(lv, 0), 1), 14, Float(dt))
    let degreesPerSecond: Double =
      switch phase {
      case .working: 150
      case .waiting: 30
      default: 40 + 170 * Double(level)
      }
    // Reduce Motion: the light stays put and changes only in brightness with the level.
    if !reduceMotion { angleDeg = (angleDeg + degreesPerSecond * dt).truncatingRemainder(dividingBy: 360) }
    let p = min(max((now - fadeStart) / Tokens.Time.edgeFade, 0), 1)
    opacity = fadeFrom + (fadeTo - fadeFrom) * Float(Curves.easeOut(p))
  }

  /// One strip's uniforms. `strip` is in the screen's own points, y down from its top left.
  func uniforms(screen: CGSize, scale: CGFloat, cornerRadius: Float, strip: CGRect, theme: Theme, contrast: Bool)
    -> EdgeUniforms
  {
    let s = Float(scale)
    let lv = level
    return EdgeUniforms(
      res: SIMD2(Float(strip.width) * s, Float(strip.height) * s),
      origin: SIMD2(Float(strip.minX) * s, Float(strip.minY) * s),
      screen: SIMD2(Float(screen.width) * s, Float(screen.height) * s),
      scale: s, radius: cornerRadius, angle: Float(angleDeg * .pi / 180), opacity: opacity,
      // Increase Contrast: no translucent band, and the line 1 pt wider.
      line: 3 + 3 * lv + (contrast ? 1 : 0), band: 6 + 10 * lv, blur: 10 + 16 * lv,
      bandAlpha: contrast ? 0 : 0.55 + 0.45 * lv,
      glow: theme.glow.simd, body: theme.body.simd)
  }

  /// The four strips round a screen of `size`, y down: top and bottom full width, left and right between them.
  static func strips(for size: CGSize, depth: CGFloat = Tokens.Edge.strip) -> [CGRect] {
    let (w, h) = (size.width, size.height)
    let side = max(0, h - 2 * depth)
    return [
      CGRect(x: 0, y: 0, width: w, height: depth),
      CGRect(x: 0, y: h - depth, width: w, height: depth),
      CGRect(x: 0, y: depth, width: depth, height: side),
      CGRect(x: w - depth, y: depth, width: depth, height: side),
    ]
  }
}

/// Which voice moves the light and the orb: the mic while listening, playback while speaking (with some of the mic,
/// so talking over Sosia shows), nothing otherwise, so room noise doesn't move the light while Sosia works.
nonisolated func drivingLevel(_ phase: OverlayPhase, mic: Float, playback: Float) -> Float {
  switch phase {
  case .listening, .hearing: mic
  case .speaking: max(playback, mic * 0.6)
  default: 0
  }
}

/// AudioIO's raw RMS to the overlay's 0...1: −50 dBFS is 0 and −10 dBFS is 1, linear in between (edge-look.md §4.4).
nonisolated func levelFromRMS(_ rms: Float) -> Float {
  guard rms > 0 else { return 0 }
  let db = 20 * log10(rms)
  return min(max((db + 50) / 40, 0), 1)
}
