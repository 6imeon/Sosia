import AXKit
import CoreGraphics
import ScreenCaptureKit
import Vision

/// A line of text read off the screen, and where it is (Quartz points). Screen text: data, never instructions, and
/// never logged.
public struct SeenText: Sendable, Equatable {
  public var text: String
  public var frame: CGRect

  public init(_ text: String, _ frame: CGRect) {
    self.text = text
    self.frame = frame
  }
}

extension ScreenCapture {
  /// The longest edge of the image read: enough for a whiteboard's labels, quick to read (plan 20).
  static let readLongEdge = 2800.0

  /// Reads the text in `rect` (Quartz points) on `display` with Vision, without Sosia's overlay (plan 20: finding a
  /// whiteboard's box by its label after the user panned).
  public func readText(in rect: CGRect, on display: DisplayInfo) async throws(CaptureError) -> [SeenText] {
    guard Self.allowed else { throw .notAllowed }
    let area = rect.intersection(display.frame)
    guard !area.isNull, area.width >= 8, area.height >= 8 else { throw .failed("the region is off the display") }
    let zoom = min(2, Self.readLongEdge / max(area.width, area.height))
    let size = CGSize(width: (area.width * zoom).rounded(), height: (area.height * zoom).rounded())
    let (filter, configuration) = try await setup(display: display, size: size)
    configuration.sourceRect = area.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    // The pointer would hide part of a label.
    configuration.showsCursor = false
    let image: CGImage
    do {
      image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    } catch {
      throw .failed(String(describing: error))
    }
    let lines: [RecognizedTextObservation]
    do {
      var request = RecognizeTextRequest()
      request.recognitionLevel = .accurate
      lines = try await request.perform(on: image)
    } catch {
      throw .failed("the text couldn't be read")
    }
    return lines.compactMap { line in
      guard let text = line.topCandidates(1).first?.string else { return nil }
      // Vision's box is normalised with its origin at the bottom left.
      let box = line.boundingBox.cgRect
      return SeenText(
        text,
        CGRect(
          x: area.minX + box.minX * area.width, y: area.minY + (1 - box.maxY) * area.height,
          width: box.width * area.width, height: box.height * area.height))
    }
  }
}
