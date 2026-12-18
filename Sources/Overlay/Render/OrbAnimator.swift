// Ported from Spark: frontend/src/pages/voice/orb.ts (targets(), approach() and the per-frame smoothing), unchanged
// but for Swift. See docs/research/edge-look.md §3.3 and §3.5.

import Foundation

/// Exponential approach, frame-rate independent (Spark's `approach()`). `rate` is per second, `dt` in seconds.
nonisolated func approach(_ current: Float, _ target: Float, _ rate: Float, _ dt: Float) -> Float {
  current + (target - current) * (1 - exp(-rate * dt))
}

/// Matches the shader's `OrbUniforms` field for field (`ShaderCompileTests`: 112 bytes, `deep` at 48).
nonisolated struct OrbUniforms {
  var res: SIMD2<Float>
  var time: Float
  var r: Float
  var level: Float
  var warp: Float
  var bright: Float
  var band: Float
  var bandT: Float
  var dim: Float
  var glowA: Float
  var night: Float
  var deep: SIMD3<Float>
  var body: SIMD3<Float>
  var light: SIMD3<Float>
  var glow: SIMD3<Float>
}

/// The orb's four colours, gamma-space sRGB.
nonisolated struct OrbPalette: Sendable, Equatable {
  var deep, body, light, glow: SIMD3<Float>
}

/// Spark's per-state targets (`orb.ts` `targets()`). `now` is in milliseconds, as in Spark.
nonisolated struct OrbTargets: Equatable {
  var speed: Float = 0.35
  var warp: Float = 1
  var bright: Float = 1
  var band: Float = 0
  var bandV: Float = 1.6
  var dim: Float = 0
  var glow: Float = 0.85
  var scale: Float = 1

  static func of(_ phase: OverlayPhase, level lv: Float, now: Double) -> OrbTargets {
    var t = OrbTargets()
    switch phase {
    case .idle:
      t.speed = 0.18
      t.glow = 0.55
      t.dim = 0.1
    case .listening:
      t.scale = 1 + 0.018 * Float(sin(now / 1100))
    case .hearing:
      t.speed = 0.45 + 0.7 * lv
      t.warp = 1 + 1.5 * lv
      t.glow = 0.9 + 0.5 * lv
      t.scale = 1 + 0.035 * lv
    case .speaking:
      t.speed = 0.55 + 0.4 * lv
      t.warp = 1.1 + 0.8 * lv
      t.bright = 1 + 0.16 * lv
      t.glow = 0.95 + 0.6 * lv
      t.scale = 1 + 0.075 * lv
    case .working:
      t.speed = 1.25
      t.warp = 1.35
      t.band = 0.18
      t.bandV = 1.2
      t.glow = 0.85
    case .waiting:
      t.speed = 0.16
      t.dim = 0.22
      t.glow = 0.6
      t.scale = 0.97 + 0.012 * Float(sin(now / 900))
    }
    return t
  }
}

/// State → targets → smoothed values → uniforms, once a frame. One per orb.
nonisolated struct OrbAnimator {
  var speed: Float = 0.3
  var warp: Float = 1
  var bright: Float = 1
  var band: Float = 0
  var dim: Float = 0
  var glow: Float = 0.7
  var scale: Float = 1
  var level: Float = 0
  var night: Float = 0
  /// The drift clock and the band's angle start at random, so the orb never opens on the same frame.
  var time: Float
  var bandT: Float
  /// The drawable is `halo` times the sphere's diameter.
  let halo: Float

  init(halo: Float = Float(Tokens.Island.orbHalo), time: Float = .random(in: 0..<40), bandT: Float = .random(in: 0..<6))
  {
    self.halo = halo
    self.time = time
    self.bandT = bandT
  }

  mutating func step(
    dt rawDt: Double, now: Double, phase: OverlayPhase, level rawLevel: Float, dark: Bool,
    reduceMotion: Bool
  ) {
    // A long gap moves it on by one frame, not by the gap.
    let dt = Float(min(max(rawDt, 0), 0.08))
    let lv = min(max(rawLevel, 0), 1)
    var t = OrbTargets.of(phase, level: lv, now: now)
    if reduceMotion {
      // Spark's rule: no drift or swell; brightness and the band only.
      t.scale = 1
      t.warp = 1
      t.speed = 0.04
    }
    speed = approach(speed, t.speed, 3, dt)
    warp = approach(warp, t.warp, 6, dt)
    bright = approach(bright, t.bright, 8, dt)
    band = approach(band, t.band, 4, dt)
    dim = approach(dim, t.dim, 3, dt)
    glow = approach(glow, t.glow, 6, dt)
    scale = approach(scale, t.scale, reduceMotion ? 30 : 10, dt)
    level = approach(level, lv, 12, dt)
    night = approach(night, dark ? 1 : 0, 2, dt)
    time += dt * speed
    bandT = (bandT + dt * t.bandV * (reduceMotion ? 0.3 : 1)).truncatingRemainder(dividingBy: 2 * .pi)
  }

  /// The swell (`scale`) is a layer transform, not a uniform, as in Spark.
  func uniforms(drawablePixels: SIMD2<Float>, palette: OrbPalette) -> OrbUniforms {
    OrbUniforms(
      res: drawablePixels, time: time, r: 1 / halo, level: level, warp: warp, bright: bright, band: band,
      bandT: bandT, dim: dim, glowA: glow, night: night,
      deep: palette.deep, body: palette.body, light: palette.light, glow: palette.glow)
  }
}
