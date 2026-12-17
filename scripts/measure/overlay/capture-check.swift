// Phase 0 spike 5 (docs/plan/01-foundation.md): is Sosia's overlay absent from screen capture?
// Usage: capture-check 0 <out-dir>       saves the reference capture, before Sosia wakes
//        capture-check <pid> <out-dir>   checks Sosia's overlay against that reference
// Prints JSON: Sosia's on-screen windows (CGWindowList), whether ScreenCaptureKit lists them, and the mean pixel
// difference inside the island's rect between the reference and captures taken now: one SCScreenshotManager
// shot and one SCStream frame (Eyes captures with a stream), each with Sosia included and excluded.
// Needs Screen Recording for the process that runs it.
import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ScreenCaptureKit

struct Report: Codable {
  var pid: Int32
  var windows: [[Double]] = []  // x, y, width, height (top-left origin), layer
  var sharingStates: [Int] = []
  var shareableContentListsSosia = false
  var islandRect: [Double]? = nil
  var screenshotIncluded: Double? = nil
  var screenshotExcluded: Double? = nil
  var streamIncluded: Double? = nil
  var streamExcluded: Double? = nil
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("capture-check: \(message)\n".utf8))
  exit(1)
}

func rgbPixels(_ image: CGImage, rect: CGRect, scale: CGFloat) -> [UInt8] {
  let scaled = CGRect(
    x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
  guard let crop = image.cropping(to: scaled.integral) else { return [] }
  let width = crop.width
  let height = crop.height
  var data = [UInt8](repeating: 0, count: width * height * 4)
  let context = CGContext(
    data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  context?.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
  return data
}

/// Mean absolute difference per colour channel, 0–255. Nil when the crops differ in size.
func meanDifference(_ a: [UInt8], _ b: [UInt8]) -> Double? {
  guard a.count == b.count, !a.isEmpty else { return nil }
  var total = 0
  for index in 0..<a.count where index % 4 != 3 { total += abs(Int(a[index]) - Int(b[index])) }
  return Double(total) / Double(a.count / 4 * 3)
}

func save(_ image: CGImage, _ url: URL) {
  guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
    return
  }
  CGImageDestinationAddImage(destination, image, nil)
  CGImageDestinationFinalize(destination)
}

func load(_ url: URL) -> CGImage? {
  guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
  return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// Takes the first complete frame from an `SCStream`, then stops it.
final class OneFrame: NSObject, SCStreamOutput, @unchecked Sendable {
  // @unchecked: `continuation` is set once before the stream starts and resumed once, guarded by `lock`.
  private let lock = NSLock()
  private var continuation: CheckedContinuation<CGImage, Error>?

  static func capture(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
    let output = OneFrame()
    let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
    try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "one-frame"))
    let image = try await withCheckedThrowingContinuation { continuation in
      output.lock.withLock { output.continuation = continuation }
      stream.startCapture { error in
        if let error { output.finish(.failure(error)) }
      }
    }
    try? await stream.stopCapture()
    return image
  }

  private func finish(_ result: Result<CGImage, Error>) {
    let waiting = lock.withLock {
      defer { continuation = nil }
      return continuation
    }
    waiting?.resume(with: result)
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, buffer.isValid,
      let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]],
      let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
      let pixels = buffer.imageBuffer
    else { return }
    let image = CIImage(cvPixelBuffer: pixels)
    guard let cgImage = CIContext().createCGImage(image, from: image.extent) else { return }
    finish(.success(cgImage))
  }
}

@main
struct CaptureCheck {
  static func main() async throws {
    let arguments = CommandLine.arguments
    guard arguments.count == 3, let pid = Int32(arguments[1]) else { fail("usage: capture-check <pid|0> <out-dir>") }
    let out = URL(filePath: arguments[2], directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    var report = Report(pid: pid)

    // Sosia's windows; the island is the smallest (the stages are full-screen).
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for window in info where (window[kCGWindowOwnerPID as String] as? Int32) == pid {
      let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
      let layer = Double(window[kCGWindowLayer as String] as? Int ?? 0)
      report.windows.append([bounds["X"] ?? 0, bounds["Y"] ?? 0, bounds["Width"] ?? 0, bounds["Height"] ?? 0, layer])
      report.sharingStates.append(window[kCGWindowSharingState as String] as? Int ?? -1)
    }
    if let island = report.windows.min(by: { $0[2] * $0[3] < $1[2] * $1[3] }), report.windows.count > 1 {
      report.islandRect = Array(island[0..<4])
    }

    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    report.shareableContentListsSosia = content.windows.contains { $0.owningApplication?.processID == pid }
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
      fail("no main display")
    }
    let configuration = SCStreamConfiguration()
    let scale = NSScreen.main?.backingScaleFactor ?? 2
    configuration.width = Int(CGFloat(display.width) * scale)
    configuration.height = Int(CGFloat(display.height) * scale)
    configuration.showsCursor = false

    let includeAll = SCContentFilter(display: display, excludingWindows: [])
    let screenshot = try await SCScreenshotManager.captureImage(contentFilter: includeAll, configuration: configuration)
    if pid == 0 {
      save(screenshot, out.appending(path: "before.png"))
      print("reference saved")
      return
    }
    let excludeSosia = SCContentFilter(
      display: display, excludingApplications: content.applications.filter { $0.processID == pid },
      exceptingWindows: [])
    let screenshotExcluded = try await SCScreenshotManager.captureImage(
      contentFilter: excludeSosia, configuration: configuration)
    let streamIncluded = try await OneFrame.capture(filter: includeAll, configuration: configuration)
    let streamExcluded = try await OneFrame.capture(filter: excludeSosia, configuration: configuration)
    save(screenshot, out.appending(path: "screenshot-included.png"))
    save(streamIncluded, out.appending(path: "stream-included.png"))

    guard let rect = report.islandRect.map({ CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }) else {
      fail("Sosia has no island window on screen (pid \(pid))")
    }
    guard let before = load(out.appending(path: "before.png")) else { fail("no reference capture in \(out.path)") }
    let reference = rgbPixels(before, rect: rect, scale: scale)
    report.screenshotIncluded = meanDifference(reference, rgbPixels(screenshot, rect: rect, scale: scale))
    report.screenshotExcluded = meanDifference(reference, rgbPixels(screenshotExcluded, rect: rect, scale: scale))
    report.streamIncluded = meanDifference(reference, rgbPixels(streamIncluded, rect: rect, scale: scale))
    report.streamExcluded = meanDifference(reference, rgbPixels(streamExcluded, rect: rect, scale: scale))

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(report), as: UTF8.self))
  }
}
