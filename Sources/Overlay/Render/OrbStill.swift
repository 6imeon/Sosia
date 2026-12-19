import AppKit

/// The orb as a still picture, drawn by the island's own shader (plan 13): the app icon's art, the logo and the
/// menu bar icon.
enum OrbStill {
  /// The day orb, `pixels` square, settled for two seconds at a fixed time so every render is the same. `halo`
  /// 1.02 fills the frame; more leaves room round it for the glow.
  static func render(
    _ renderer: OverlayRenderer, pixels: Int, halo: Float = 1.02, palette: OrbPalette = Theme.day.orbPalette
  ) -> CGImage? {
    var orb = OrbAnimator(halo: halo, time: 11, bandT: 2.2)
    for _ in 0..<120 {
      orb.step(dt: 1.0 / 60, now: 0, phase: .listening, level: 0.25, dark: false, reduceMotion: false)
    }
    let uniforms = orb.uniforms(drawablePixels: SIMD2(Float(pixels), Float(pixels)), palette: palette)
    guard let bytes = renderer.renderOffscreen(.orb(uniforms), width: pixels, height: pixels),
      let provider = CGDataProvider(data: Data(bytes) as CFData),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    let info = CGBitmapInfo(
      rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    return CGImage(
      width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4, space: space,
      bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
