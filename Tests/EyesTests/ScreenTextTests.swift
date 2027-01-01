import AppKit
import Testing

@testable import Eyes

/// Reading a whiteboard's labels off a picture (plans 20 and 121). The picture is drawn here.
struct ScreenTextTests {
  @Test(arguments: [false, true]) func readsWhatIsThereWhereItIsInOtherLanguagesToo(isQuick: Bool) async throws {
    let size = CGSize(width: 800, height: 400)
    let context = try #require(
      CGContext(
        data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(.white)
    context.fill(CGRect(origin: .zero, size: size))
    let font = try #require(NSFont(name: "Noteworthy-Light", size: 40))
    // From the bottom left, as Quartz draws: the first is at the top left of the picture, the second at the bottom right.
    for (words, place) in [("Orders", CGPoint(x: 60, y: 320)), ("Größe", CGPoint(x: 560, y: 60))] {
      let line = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: NSColor.black])
      context.textPosition = place
      CTLineDraw(CTLineCreateWithAttributedString(line), context)
    }
    let image = try #require(context.makeImage())
    let lines = isQuick ? await ScreenCapture.readQuickly(image) : await ScreenCapture.read(image)
    let seen = try #require(lines)
    let first = try #require(seen.first { $0.text == "Orders" }?.frame)
    let second = try #require(seen.first { $0.text == "Größe" }?.frame)
    #expect(first.midX < 0.3 && first.midY < 0.3)
    #expect(second.midX > 0.7 && second.midY > 0.7)
  }

  @Test func anEmptyPictureHasNoWords() async throws {
    let context = try #require(
      CGContext(
        data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(context.makeImage())
    let (careful, quick) = (await ScreenCapture.read(image), await ScreenCapture.readQuickly(image))
    #expect(careful == [] && quick == [])
  }
}
