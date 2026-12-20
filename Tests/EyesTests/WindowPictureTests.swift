import CoreGraphics
import Testing

@testable import Eyes

/// A waiting task's window pictures (plan 30): only whether they changed matters.
@Suite struct WindowPictureTests {
  static func image(grey: CGFloat) -> CGImage? {
    let context = CGContext(
      data: nil, width: 128, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.none.rawValue)
    context?.setFillColor(gray: grey, alpha: 1)
    context?.fill(CGRect(x: 0, y: 0, width: 128, height: 80))
    return context?.makeImage()
  }

  @Test func aPictureIsSmallGreys() throws {
    let image = try #require(Self.image(grey: 0.5))
    let greys = try #require(WindowPicture.greys(image))
    #expect(greys.count == WindowPicture.width * WindowPicture.height)
    #expect(greys.allSatisfy { abs(Int($0) - 128) <= 2 })
  }

  @Test func onlyAChangeBeyondTheToleranceCounts() {
    let base = [UInt8](repeating: 100, count: 10)
    var noise = base
    noise[3] = 104
    var line = base
    line[3] = 140
    #expect(!WindowPicture.differs(base, base))
    #expect(!WindowPicture.differs(base, noise))
    #expect(WindowPicture.differs(base, line))
    #expect(WindowPicture.differs(base, [UInt8](repeating: 100, count: 9)))
  }
}
