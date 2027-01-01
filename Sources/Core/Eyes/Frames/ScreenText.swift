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
  ///
  /// With `isEnough`, the picture is read the quick way first, in half the time. That way misses a label here and there,
  /// so unless its lines are enough, the same picture is read the careful way as well (plan 121).
  public func readText(
    in rect: CGRect, on display: DisplayInfo, isEnough: (@Sendable ([SeenText]) -> Bool)? = nil
  ) async throws(CaptureError) -> [SeenText] {
    guard Self.allowed else { throw .notAllowed }
    let area = rect.intersection(display.frame)
    guard !area.isNull, area.width >= 8, area.height >= 8 else { throw .failed("the region is off the display") }
    let zoom = min(2, Self.readLongEdge / max(area.width, area.height))
    let size = CGSize(width: (area.width * zoom).rounded(), height: (area.height * zoom).rounded())
    // The pointer would hide part of a label.
    let image = try await shot(
      display, size: size, source: area.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY), cursor: false)
    let place = { (line: SeenText) in
      SeenText(
        line.text,
        CGRect(
          x: area.minX + line.frame.minX * area.width, y: area.minY + line.frame.minY * area.height,
          width: line.frame.width * area.width, height: line.frame.height * area.height))
    }
    if let isEnough, let lines = await Self.readQuickly(image)?.map(place), isEnough(lines) { return lines }
    guard let lines = await Self.read(image) else { throw .failed("the text couldn't be read") }
    return lines.map(place)
  }

  /// The lines of text in a picture, with frames from 0 to 1 from its top left. Nil when it couldn't be read.
  static func read(_ image: CGImage) async -> [SeenText]? {
    var request = RecognizeTextRequest()
    request.recognitionLevel = .accurate
    return try? await request.perform(on: image).compactMap { line in
      line.topCandidates(1).first.map { SeenText($0.string, fromTop(line.boundingBox.cgRect)) }
    }
  }

  /// The same by the older of Vision's two readers, without correcting words by a dictionary. It holds its thread while it
  /// reads, so it has one of its own.
  static func readQuickly(_ image: CGImage) async -> [SeenText]? {
    await withCheckedContinuation { done in
      DispatchQueue.global(qos: .userInitiated).async {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else {
          return done.resume(returning: nil)
        }
        done.resume(
          returning: request.results?.compactMap { line in
            line.topCandidates(1).first.map { SeenText($0.string, fromTop(line.boundingBox)) }
          })
      }
    }
  }

  /// Vision's boxes have their origin at the bottom left.
  private static func fromTop(_ box: CGRect) -> CGRect {
    CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
  }
}
