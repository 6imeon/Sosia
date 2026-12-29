import AXKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit

/// One window as it was at a moment (plan 106).
public struct WindowShot: Sendable {
  public let image: CGImage
  /// What the picture shows, on the screen, in Quartz points: the window, or the part of it that was asked for.
  public let frame: CGRect
  public let id: CGWindowID

  public init(image: CGImage, frame: CGRect, id: CGWindowID) { (self.image, self.frame, self.id) = (image, frame, id) }
}

/// Clear pictures of one window (plan 106). Of the window alone, so nothing in front of it is in them, and neither is
/// anything of Sosia's.
public actor WindowCamera {
  /// Enough to read a page's small print, and no more than a model takes in.
  public static let width = 1_600

  /// Finding a window takes longer than taking its picture, so the last one found is kept.
  private var kept: (id: CGWindowID, filter: SCContentFilter)?

  public init() {}

  /// The window of `pid` to look at: the one named and no other, unless the app covers a whole screen in front of it, as a
  /// deck that is being presented does. With none named, the app's frontmost.
  static func pick(
    _ windows: [ListedWindow], of pid: pid_t, named id: CGWindowID?, screens: [CGRect]
  ) -> ListedWindow? {
    let own = windows.filter { $0.pid == pid && $0.frame.width >= 300 && $0.frame.height >= 200 }
    guard let front = own.first else { return nil }
    let covers = screens.contains { front.frame.insetBy(dx: -1, dy: -1).contains($0) }
    guard let id else { return covers ? front : own.first { $0.layer == 0 } ?? front }
    let named = own.first { $0.id == id }
    return covers && (front.layer != 0 || named == nil) ? front : named
  }

  /// The window and where it is, without a picture.
  public static func window(of pid: pid_t, named id: CGWindowID? = nil) -> (id: CGWindowID, frame: CGRect)? {
    pick(ListedWindow.onScreen(), of: pid, named: id, screens: Displays.current().map(\.frame)).map {
      ($0.id, $0.frame)
    }
  }

  /// Nil without Screen Recording, or when the app has no window on the screen. `part` is counted from the window's top left:
  /// nothing outside it is captured at all.
  public func shoot(_ pid: pid_t, named id: CGWindowID?, part: CGRect? = nil) async -> WindowShot? {
    guard CGPreflightScreenCaptureAccess(), let window = Self.window(of: pid, named: id) else { return nil }
    if kept?.id != window.id {
      let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
      guard let found = content?.windows.first(where: { $0.windowID == window.id }) else { return nil }
      kept = (window.id, SCContentFilter(desktopIndependentWindow: found))
    }
    guard let filter = kept?.filter else { return nil }
    let part = part ?? CGRect(origin: .zero, size: window.frame.size)
    let size = Self.size(of: part.size, scale: CGFloat(filter.pointPixelScale))
    let settings = SCStreamConfiguration()
    settings.sourceRect = part
    (settings.width, settings.height) = (Int(size.width), Int(size.height))
    settings.showsCursor = false
    settings.capturesAudio = false
    settings.ignoreShadowsSingleWindow = true
    do {
      let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
      return WindowShot(
        image: image, frame: part.offsetBy(dx: window.frame.minX, dy: window.frame.minY), id: window.id)
    } catch {
      kept = nil
      return nil
    }
  }

  /// In pixels: as sharp as the screen, up to `width`.
  static func size(of window: CGSize, scale: CGFloat) -> CGSize {
    let full = CGSize(width: window.width * scale, height: window.height * scale)
    let share = min(1, CGFloat(width) / max(full.width, 1))
    return CGSize(width: (full.width * share).rounded(), height: (full.height * share).rounded())
  }
}

extension WindowShot {
  /// A part of the screen, in the picture, from 0 to 1 each way. Nil when it is outside.
  public func share(of rect: CGRect) -> CGRect? {
    let inside = rect.intersection(frame)
    guard frame.width > 0, frame.height > 0, !inside.isNull, inside.width > 0, inside.height > 0 else { return nil }
    return CGRect(
      x: (inside.minX - frame.minX) / frame.width, y: (inside.minY - frame.minY) / frame.height,
      width: inside.width / frame.width, height: inside.height / frame.height)
  }

  /// The same with these parts of the screen painted over. Nil when that couldn't be done.
  public func covering(_ rects: [CGRect]) -> WindowShot? {
    let parts = rects.compactMap(share)
    guard !parts.isEmpty else { return self }
    let image = Self.drawn(image) { context, size in
      context.setFillColor(CGColor(gray: 0.5, alpha: 1))
      for part in parts { context.fill(Self.place(part, in: size).insetBy(dx: -2, dy: -2)) }
    }
    return image.map { WindowShot(image: $0, frame: frame, id: id) }
  }

  /// With a box round a part, given from 0 to 1, at most `width` across.
  public func boxed(_ box: CGRect?, width: Int) -> CGImage? {
    let share = min(1, CGFloat(width) / CGFloat(max(image.width, 1)))
    let size = CGSize(width: CGFloat(image.width) * share, height: CGFloat(image.height) * share)
    guard let small = ImageEncoder.scaled(image, to: size) else { return nil }
    guard let box else { return small }
    return Self.drawn(small) { context, size in Self.mark(box, in: context, size) }
  }

  /// Closer round a part, with a box on it. Nil when the part is most of the window already.
  public func closer(_ box: CGRect) -> CGImage? {
    let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let part = Self.fromTop(box, in: whole.size)
    // Room round it, so that what it is too close to is there too.
    let room = part.insetBy(dx: -max(part.width * 0.5, 160), dy: -max(part.height * 0.75, 130)).intersection(whole)
      .integral
    guard room.width * room.height < whole.width * whole.height * 0.6, let cut = image.cropping(to: room) else {
      return nil
    }
    let inside = CGRect(
      x: (part.minX - room.minX) / room.width, y: (part.minY - room.minY) / room.height,
      width: part.width / room.width, height: part.height / room.height)
    return Self.drawn(cut) { context, size in Self.mark(inside, in: context, size) }
  }

  private static func mark(_ box: CGRect, in context: CGContext, _ size: CGSize) {
    context.setStrokeColor(CGColor(srgbRed: 1, green: 0.722, blue: 0.42, alpha: 1))
    context.setLineWidth(max(3, size.width / 400))
    context.stroke(place(box, in: size).insetBy(dx: -5, dy: -5))
  }

  private static func fromTop(_ box: CGRect, in size: CGSize) -> CGRect {
    CGRect(
      x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width,
      height: box.height * size.height)
  }

  /// In a drawing's own numbers, which go up.
  private static func place(_ box: CGRect, in size: CGSize) -> CGRect {
    var place = fromTop(box, in: size)
    place.origin.y = size.height - place.maxY
    return place
  }

  private static func drawn(_ image: CGImage, _ draw: (CGContext, CGSize) -> Void) -> CGImage? {
    let size = CGSize(width: image.width, height: image.height)
    guard
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(origin: .zero, size: size))
    draw(context, size)
    return context.makeImage()
  }

  /// Whether a picture from before shows the same round a part, or all over. Nil when one can't be read.
  public func isSame(as jpeg: Data, round box: CGRect?) -> Bool? {
    // Both as JPEG, so what that alone does to a picture is no difference.
    guard let old = Self.read(jpeg), let image = ImageEncoder.jpeg(image).flatMap(Self.read) else { return nil }
    let part = { (image: CGImage) -> CGImage? in
      guard let box else { return image }
      let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      let part = Self.fromTop(box, in: whole.size)
      return image.cropping(
        to: part.insetBy(dx: -max(part.width * 0.5, 60), dy: -max(part.height * 0.5, 60)).intersection(whole).integral)
    }
    guard let one = part(old).flatMap(Self.cells), let two = part(image).flatMap(Self.cells) else { return nil }
    return !zip(one, two).contains { abs(Int($0) - Int($1)) > 12 }
  }

  private static func read(_ jpeg: Data) -> CGImage? {
    CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
  }

  /// In small squares, in colour: a new colour as light as the old one is a difference too.
  private static func cells(_ image: CGImage) -> [UInt8]? {
    let (width, height) = (160, 100)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let isDrawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return isDrawn ? pixels : nil
  }

  /// Whether another picture of the window shows something else.
  public func differs(from other: WindowShot) -> Bool {
    guard let one = WindowPicture.greys(image), let two = WindowPicture.greys(other.image) else { return false }
    return WindowPicture.differs(one, two, tolerance: 10)
  }
}
