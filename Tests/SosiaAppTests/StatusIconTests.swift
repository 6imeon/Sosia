import AppKit
import Testing

@testable import SosiaApp

@MainActor
struct StatusIconTests {
  @Test func theMenuBarOrbIsATemplateWithItsHighlightCutOut() throws {
    let image = StatusIcon.image()
    #expect(image.isTemplate)
    #expect(image.size == StatusIcon.size)
    #expect(StatusIcon.disc.contains(StatusIcon.highlight))

    let rep = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = StatusIcon.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(origin: .zero, size: StatusIcon.size))
    NSGraphicsContext.restoreGraphicsState()
    // Bitmap rows run top down, at two pixels a point.
    func alpha(_ point: NSPoint) -> CGFloat {
      rep.colorAt(x: Int(point.x * 2), y: Int((StatusIcon.size.height - point.y) * 2))?.alphaComponent ?? -1
    }
    let hole = NSPoint(x: StatusIcon.highlight.midX, y: StatusIcon.highlight.midY)
    #expect(alpha(hole) == 0)
    #expect(alpha(NSPoint(x: 12, y: 6)) == 1)
    #expect(alpha(NSPoint(x: 0.5, y: 0.5)) == 0)
  }
}
