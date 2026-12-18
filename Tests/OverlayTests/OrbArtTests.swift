import AppKit
import ImageIO
import Metal
import Testing
import UniformTypeIdentifiers

@testable import Overlay

/// Renders the orb artwork with the island's own shader (plans 12 and 13). It runs only from
/// scripts/render-orb.sh, which sets SOSIA_ORB_OUT to the repo root; a normal test run skips it.
@MainActor @Suite struct OrbArtTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_ORB_OUT"] != nil))
  func renderTheOrbArtwork() throws {
    let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SOSIA_ORB_OUT"]))
    let renderer = OverlayRenderer(try OverlayRenderer.compile())
    let orb = try #require(OrbStill.render(renderer, pixels: 1024))
    // The app icon scales the orb up in its .icon file until its clouds fill the tile.
    try save(orb, root.appending(path: "Resources/app/AppIcon.icon/Assets/orb.png"))
    try save(orb, root.appending(path: "docs/design/logo/orb.png"))
    // The logo: the orb and the name, in dark ink for light pages and light ink for dark ones.
    try save(try lockup(orb, ink: Theme.day.ink), root.appending(path: "docs/design/logo/sosia-light.png"))
    try save(try lockup(orb, ink: Theme.night.ink), root.appending(path: "docs/design/logo/sosia-dark.png"))
  }

  /// The orb with "Sosia" beside it, on a clear ground, 320 px tall.
  private func lockup(_ orb: CGImage, ink: RGBA) throws -> CGImage {
    let height = 320
    let orbSize: CGFloat = 216
    let gap: CGFloat = 34
    let pad: CGFloat = 24
    let font = NSFont.systemFont(ofSize: 168, weight: .semibold)
    let name = NSAttributedString(
      string: "Sosia", attributes: [.font: font, .foregroundColor: ink.nsColor, .kern: -3.4])
    let nameSize = name.size()
    let width = Int((pad + orbSize + gap + nameSize.width + pad).rounded(.up))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let middle = CGFloat(height) / 2
    context.draw(orb, in: CGRect(x: pad, y: middle - orbSize / 2, width: orbSize, height: orbSize))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    // Centred on the orb by its cap height, so the letters sit level with it.
    let baseline = middle - font.capHeight / 2
    name.draw(at: NSPoint(x: pad + orbSize + gap, y: baseline + font.descender))
    NSGraphicsContext.restoreGraphicsState()
    return try #require(context.makeImage())
  }

  private func save(_ image: CGImage, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
  }
}
