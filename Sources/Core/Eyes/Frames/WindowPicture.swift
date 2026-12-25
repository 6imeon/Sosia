import CoreGraphics
import Foundation
import ScreenCaptureKit

/// A tiny grey picture of one app's main window (plan 30), only to tell whether it changed while a background task
/// waits on it. Taken of the window alone (`desktopIndependentWindow`), so a covered window still counts and
/// Sosia's overlay is never in it. Pictures are compared and dropped: never kept, logged, written or sent.
public enum WindowPicture {
  public static let width = 64
  public static let height = 40
  /// How far a cell's grey may move before it counts as a change; small enough for a line of new text.
  public static let tolerance = 6

  /// The app's largest normal window, as `width` × `height` greys; nil without Screen Recording or a window.
  public static func take(pid: pid_t) async -> [UInt8]? {
    guard CGPreflightScreenCaptureAccess() else { return nil }
    guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    else { return nil }
    let windows = content.windows.filter {
      $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width >= 100
        && $0.frame.height >= 100
    }
    guard let window = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    else { return nil }
    let configuration = SCStreamConfiguration()
    configuration.width = width
    configuration.height = height
    configuration.showsCursor = false
    configuration.capturesAudio = false
    let filter = SCContentFilter(desktopIndependentWindow: window)
    guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    else { return nil }
    return greys(image)
  }

  /// The image drawn into `width` × `height` greys.
  static func greys(_ image: CGImage) -> [UInt8]? {
    var pixels = [UInt8](repeating: 0, count: width * height)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.interpolationQuality = .low
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? pixels : nil
  }

  /// Whether two pictures differ: a cell moved more than `tolerance`, or the size changed.
  public static func differs(_ one: [UInt8], _ other: [UInt8], tolerance: Int = tolerance) -> Bool {
    guard one.count == other.count else { return true }
    return zip(one, other).contains { abs(Int($0) - Int($1)) > tolerance }
  }
}
