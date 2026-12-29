import CoreGraphics
import CoreText
import Foundation

/// A movement in one still picture: a few frames beside each other, with their times on them (plan 108). A model takes
/// pictures, not film.
public enum FilmStrip {
  public static let frames = 8
  static let columns = 4
  /// Four across make 2,560, which an agent can still read.
  static let frameWidth: CGFloat = 640
  private static let gap: CGFloat = 4

  /// Evenly from one time to another, both in it.
  public static func times(from start: Double, to end: Double, count: Int = frames) -> [Double] {
    guard count > 1, end > start else { return [start] }
    return (0..<count).map { start + (end - start) * Double($0) / Double(count - 1) }
  }

  /// "5 · −1.4 s", counted from `zero`. The number says which comes after which where a row ends.
  static func label(_ time: Double, from zero: Double, number place: Int? = nil) -> String {
    let tenths = ((time - zero) * 10).rounded() / 10
    let number = abs(tenths).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_GB")))
    return (place.map { "\($0) · " } ?? "") + (tenths < 0 ? "−" : tenths > 0 ? "+" : "") + number + " s"
  }

  /// Half the picture each way round a point given from 0 to 1, whole inside it.
  static func closer(_ image: CGImage, round point: CGPoint) -> CGImage? {
    let size = CGSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2)
    let x = min(max(point.x * CGFloat(image.width) - size.width / 2, 0), size.width)
    let y = min(max(point.y * CGFloat(image.height) - size.height / 2, 0), size.height)
    return image.cropping(to: CGRect(origin: CGPoint(x: x, y: y), size: size))
  }

  /// Left to right, then down. Nil for fewer than two: nothing moved. `round`: only the part round there, twice as big.
  public static func draw(_ stills: [FilmClip.Still], zero: Double, round: CGPoint? = nil) -> CGImage? {
    let stills =
      round.map { round in
        stills.compactMap { still in closer(still.image, round: round).map { FilmClip.Still(image: $0, at: still.at) } }
      } ?? stills
    guard stills.count > 1, let first = stills.first?.image, first.width > 0 else { return nil }
    let across = min(columns, stills.count)
    let down = (stills.count + across - 1) / across
    let height = (frameWidth * CGFloat(first.height) / CGFloat(first.width)).rounded()
    let size = CGSize(
      width: CGFloat(across) * frameWidth + CGFloat(across - 1) * gap,
      height: CGFloat(down) * height + CGFloat(down - 1) * gap)
    guard
      let context = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 0.08, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.interpolationQuality = .high
    for (index, still) in stills.enumerated() {
      let left = CGFloat(index % across) * (frameWidth + gap)
      let top = CGFloat(index / across) * (height + gap)
      let place = CGRect(x: left, y: size.height - top - height, width: frameWidth, height: height)
      context.draw(still.image, in: place)
      write(
        label(still.at, from: zero, number: index + 1), at: CGPoint(x: place.minX + 12, y: place.maxY - 42), in: context
      )
    }
    return context.makeImage()
  }

  private static func write(_ words: String, at point: CGPoint, in context: CGContext) {
    let font =
      CTFontCreateUIFontForLanguage(.emphasizedSystem, 28, nil)
      ?? CTFontCreateWithName("Helvetica" as CFString, 28, nil)
    let text = NSAttributedString(
      string: words,
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
      ])
    let line = CTLineCreateWithAttributedString(text)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    context.setFillColor(CGColor(gray: 0, alpha: 0.7))
    let plate = CGRect(x: point.x - 8, y: point.y - 7, width: width + 16, height: 38)
    context.addPath(CGPath(roundedRect: plate, cornerWidth: 6, cornerHeight: 6, transform: nil))
    context.fillPath()
    context.textPosition = point
    CTLineDraw(line, context)
  }
}
