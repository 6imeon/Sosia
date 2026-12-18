import Metal
import Testing

@testable import Overlay

/// The overlay's shaders compile from source and draw (docs/plan/07-edge-look.md). Compiling them here means a typo
/// fails `swift test`, not the first wake.
@Suite struct ShaderCompileTests {
  @Test func theUniformStructsMatchTheShaders() {
    // Metal's rules: float3 is 16 bytes and 16-aligned, so the colours start on a 16-byte boundary.
    #expect(MemoryLayout<OrbUniforms>.size == 112)
    #expect(MemoryLayout<OrbUniforms>.offset(of: \OrbUniforms.deep) == 48)
    #expect(MemoryLayout<EdgeUniforms>.size == 96)
    #expect(MemoryLayout<EdgeUniforms>.offset(of: \EdgeUniforms.glow) == 64)
  }

  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
  func bothPipelinesBuild() throws {
    _ = try OverlayRenderer.compile()
  }

  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
  func theOrbDrawsARoundLitSphereWithAHalo() throws {
    let renderer = OverlayRenderer(try OverlayRenderer.compile())
    var orb = OrbAnimator(time: 7, bandT: 1)
    for _ in 0..<30 {
      orb.step(dt: 1.0 / 60, now: 0, phase: .speaking, level: 0.6, dark: false, reduceMotion: false)
    }
    let size = 102
    let uniforms = orb.uniforms(drawablePixels: SIMD2(Float(size), Float(size)), palette: Theme.day.orbPalette)
    let pixels = try #require(renderer.renderOffscreen(.orb(uniforms), width: size, height: size))
    let image = Pixels(bytes: pixels, width: size)
    // The middle is the sphere: opaque.
    #expect(image.alpha(size / 2, size / 2) == 255)
    // The corners are outside the halo: clear.
    #expect(image.alpha(0, 0) == 0)
    #expect(image.alpha(size - 1, size - 1) == 0)
    // Its outline is round: the sphere's edge is as far left as right, and as far up as down (to a pixel or two).
    let row = (0..<size).filter { image.alpha($0, size / 2) == 255 }
    let column = (0..<size).filter { image.alpha(size / 2, $0) == 255 }
    let (left, right) = (try #require(row.first), try #require(row.last))
    let (top, bottom) = (try #require(column.first), try #require(column.last))
    #expect(abs(left - (size - 1 - right)) <= 2)
    #expect(abs(top - (size - 1 - bottom)) <= 2)
    // The light is from the top left: the top-left of the sphere is brighter than its bottom right.
    let offset = (right - left) / 4
    #expect(
      image.brightness(size / 2 - offset, size / 2 - offset) > image.brightness(size / 2 + offset, size / 2 + offset))
  }

  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
  func theEdgeLightIsACrispLineAtTheEdgeAndNothingInside() throws {
    let renderer = OverlayRenderer(try OverlayRenderer.compile())
    var edge = EdgeAnimator()
    edge.fade(to: 1, now: 0)
    edge.step(dt: 0.016, now: 1, phase: .listening, level: 0, reduceMotion: false)
    // The top strip of a 400 × 300 pt screen at 1×, with the light's start pointing straight down, so the lit arcs
    // (50°–170° and 260°–330° clockwise from it) cross the top edge.
    let strip = CGRect(x: 0, y: 0, width: 400, height: 20)
    edge.angleDeg = 180
    let uniforms = edge.uniforms(
      screen: CGSize(width: 400, height: 300), scale: 1, cornerRadius: 0, strip: strip, theme: .day, contrast: false)
    let pixels = try #require(renderer.renderOffscreen(.edge(uniforms), width: 400, height: 20))
    let image = Pixels(bytes: pixels, width: 400)
    let lit = (0..<400).map { image.alpha($0, 0) }
    #expect(lit.contains { $0 > 100 })
    // 19 pt in is beyond the widest band at level 0 (6 pt): nothing, away from the corners, where the side edges are
    // as near.
    #expect((30..<370).allSatisfy { image.alpha($0, 19) == 0 })
  }

  @Test func levelsMapFromRMS() {
    #expect(levelFromRMS(0) == 0)
    #expect(levelFromRMS(0.001) == 0)  // −60 dB
    #expect(abs(levelFromRMS(0.0316) - 0.5) < 0.01)  // −30 dB
    #expect(levelFromRMS(1) == 1)
  }
}

/// BGRA bytes, rows top first.
struct Pixels {
  let bytes: [UInt8]
  let width: Int

  func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 3] }

  func brightness(_ x: Int, _ y: Int) -> Int {
    let i = (y * width + x) * 4
    return Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2])
  }
}
