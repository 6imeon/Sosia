import AppKit
import ImageIO
import Metal
import Testing
import UniformTypeIdentifiers

@testable import Overlay

/// Renders the orb, with the island's own shader, for the app icon and the logo (plan 12). It runs only from
/// scripts/render-orb.sh, which sets SOSIA_ORB_OUT to the repo root; a normal test run skips it.
@Suite struct OrbArtTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_ORB_OUT"] != nil))
  func renderTheOrbArtwork() throws {
    let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SOSIA_ORB_OUT"]))
    let renderer = OverlayRenderer(try OverlayRenderer.compile())
    // The icon's orb leaves room for its glow on the icon's dark ground; the logo's fills its frame.
    try save(still(renderer, halo: 1.6), root.appending(path: "Resources/app/AppIcon.icon/Assets/orb.png"))
    try save(still(renderer, halo: 1.02), root.appending(path: "docs/design/logo/orb.png"))
  }

  /// The day orb, settled for two seconds at a fixed time so every render is the same.
  private func still(_ renderer: OverlayRenderer, halo: Float) throws -> CGImage {
    let size = 1024
    var orb = OrbAnimator(halo: halo, time: 11, bandT: 2.2)
    for _ in 0..<120 {
      orb.step(dt: 1.0 / 60, now: 0, phase: .listening, level: 0.25, dark: false, reduceMotion: false)
    }
    let uniforms = orb.uniforms(drawablePixels: SIMD2(Float(size), Float(size)), palette: Theme.day.orbPalette)
    let bytes = try #require(renderer.renderOffscreen(.orb(uniforms), width: size, height: size))
    let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let info = CGBitmapInfo(
      rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    return try #require(
      CGImage(
        width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
        bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
  }

  private func save(_ image: CGImage, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
  }
}
