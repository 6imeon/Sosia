import CoreGraphics
import QuartzCore
import Testing

@testable import Overlay

@Suite struct AnimatorTests {
  @Test func theOrbSwellsWithSosiasVoiceAndSettles() {
    var orb = OrbAnimator(time: 0, bandT: 0)
    for _ in 0..<120 {
      orb.step(dt: 1.0 / 60, now: 0, phase: .speaking, level: 0.7, dark: false, reduceMotion: false)
    }
    // Spark's targets at level 0.7: glow 0.95 + 0.6 × 0.7 = 1.37, scale 1 + 0.075 × 0.7 = 1.0525.
    #expect(abs(orb.glow - 1.37) < 0.01)
    #expect(abs(orb.scale - 1.0525) < 0.005)
    #expect(orb.time > 0)
  }

  @Test func reduceMotionStopsTheDriftAndTheSwell() {
    var orb = OrbAnimator(time: 0, bandT: 0)
    for _ in 0..<240 {
      orb.step(dt: 1.0 / 60, now: 0, phase: .speaking, level: 1, dark: false, reduceMotion: true)
    }
    #expect(abs(orb.scale - 1) < 0.001)
    #expect(abs(orb.warp - 1) < 0.01)
    #expect(abs(orb.speed - 0.04) < 0.01)
  }

  @Test func aLongGapMovesTheOrbOnByOneFrameOnly() {
    var a = OrbAnimator(time: 0, bandT: 0)
    var b = OrbAnimator(time: 0, bandT: 0)
    a.step(dt: 5, now: 0, phase: .working, level: 0, dark: false, reduceMotion: false)
    b.step(dt: 0.08, now: 0, phase: .working, level: 0, dark: false, reduceMotion: false)
    #expect(a.time == b.time)
    #expect(a.speed == b.speed)
  }

  @Test func nightEasesIn() {
    var orb = OrbAnimator(time: 0, bandT: 0)
    orb.step(dt: 0.05, now: 0, phase: .listening, level: 0, dark: true, reduceMotion: false)
    #expect(orb.night > 0 && orb.night < 0.2)
    for _ in 0..<300 { orb.step(dt: 1.0 / 60, now: 0, phase: .listening, level: 0, dark: true, reduceMotion: false) }
    #expect(orb.night > 0.99)
  }

  @Test func theEdgeTurnsAtEachStatesSpeed() {
    var edge = EdgeAnimator()
    for _ in 0..<60 { edge.step(dt: 1.0 / 60, now: 0, phase: .working, level: 0, reduceMotion: false) }
    #expect(abs(edge.angleDeg - 150) < 0.5)
    edge.angleDeg = 0
    for _ in 0..<60 { edge.step(dt: 1.0 / 60, now: 0, phase: .waiting, level: 0, reduceMotion: false) }
    #expect(abs(edge.angleDeg - 30) < 0.5)
    edge.angleDeg = 0
    for _ in 0..<60 { edge.step(dt: 1.0 / 60, now: 0, phase: .listening, level: 0, reduceMotion: false) }
    #expect(abs(edge.angleDeg - 40) < 0.5)
    edge.angleDeg = 0
    for _ in 0..<60 { edge.step(dt: 1.0 / 60, now: 0, phase: .working, level: 0, reduceMotion: true) }
    #expect(edge.angleDeg == 0)
  }

  @Test func theEdgeFadesInOver700msAndDimsWhileConfirming() {
    var edge = EdgeAnimator()
    #expect(edge.isDark)
    edge.fade(to: 1, now: 10)
    #expect(!edge.isDark)
    edge.step(dt: 0.016, now: 10.35, phase: .listening, level: 0, reduceMotion: false)
    #expect(edge.opacity > 0.5 && edge.opacity < 1)
    edge.step(dt: 0.016, now: 10.7, phase: .listening, level: 0, reduceMotion: false)
    #expect(edge.opacity == 1)
    edge.fade(to: Tokens.Edge.confirmOpacity, now: 11)
    edge.step(dt: 0.016, now: 12, phase: .waiting, level: 0, reduceMotion: false)
    #expect(abs(edge.opacity - 0.22) < 0.001)
    edge.fade(to: 0, now: 12)
    edge.step(dt: 0.016, now: 13, phase: .idle, level: 0, reduceMotion: false)
    #expect(edge.isDark)
  }

  @Test func theLightWidensWithTheLevel() {
    var edge = EdgeAnimator()
    edge.level = 1
    let loud = edge.uniforms(
      screen: CGSize(width: 100, height: 100), scale: 2, cornerRadius: 10,
      strip: CGRect(x: 0, y: 80, width: 100, height: 20),
      theme: .day, contrast: false)
    #expect(loud.line == 6)
    #expect(loud.band == 16)
    #expect(loud.bandAlpha == 1)
    #expect(loud.origin == SIMD2(0, 160))
    #expect(loud.res == SIMD2(200, 40))
    let contrast = edge.uniforms(
      screen: CGSize(width: 100, height: 100), scale: 2, cornerRadius: 10, strip: .zero, theme: .day, contrast: true)
    #expect(contrast.bandAlpha == 0)
    #expect(contrast.line == 7)
  }

  @Test func theFourStripsCoverTheBorderWithoutOverlapping() {
    let strips = EdgeAnimator.strips(for: CGSize(width: 1000, height: 600))
    #expect(strips.count == 4)
    let area = strips.reduce(0) { $0 + $1.width * $1.height }
    #expect(area == 62_400)  // two 1000 × 20 strips and two 20 × 560
    for (i, a) in strips.enumerated() {
      for b in strips[(i + 1)...] {
        #expect(a.intersection(b).isEmpty || a.intersection(b).width * a.intersection(b).height == 0)
      }
    }
  }

  @Test func whichVoiceMovesTheLight() {
    #expect(drivingLevel(.hearing, mic: 0.5, playback: 0.9) == 0.5)
    #expect(drivingLevel(.speaking, mic: 0.5, playback: 0.1) == 0.3)
    #expect(drivingLevel(.speaking, mic: 0, playback: 0.8) == 0.8)
    #expect(drivingLevel(.working, mic: 1, playback: 1) == 0)
  }

  @Test func theMockupsCurves() {
    #expect(abs(Curves.easeOut(0) - 0) < 1e-6)
    #expect(abs(Curves.easeOut(1) - 1) < 1e-6)
    // cubic-bezier(0.2, 0.8, 0.2, 1) is well past half way at a quarter of the time.
    #expect(Curves.easeOut(0.25) > 0.6)
    #expect(Curves.drawer(0.5) > 0.85)
    #expect(Curves.inOutCubic(0.5) == 0.5)
    #expect(Curves.inOutCubic(0.25) == 0.0625)
  }

  @Test func shortHopsAreQuicker() {
    #expect(Tokens.Pointer.duration(distance: 0) == 0.24)
    #expect(abs(Tokens.Pointer.duration(distance: 400) - 0.48) < 1e-9)
    #expect(Tokens.Pointer.duration(distance: 2000) == 0.72)
    #expect(Tokens.Pointer.lift(distance: 100) == 9)
    #expect(Tokens.Pointer.lift(distance: 1000) == 46)
  }
}

@Suite struct FrameRateTests {
  @Test func sixtyAwakeThirtyWhileWaitingOrInLowPower() {
    #expect(FrameClock.range(slow: false, lowPower: false).preferred == 60)
    #expect(FrameClock.range(slow: true, lowPower: false).preferred == 30)
    #expect(FrameClock.range(slow: false, lowPower: true).preferred == 30)
    #expect(FrameClock.range(slow: true, lowPower: true).maximum == 30)
  }
}
