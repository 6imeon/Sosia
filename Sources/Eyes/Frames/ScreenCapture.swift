import AXKit
import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import Synchronization
import os

/// One frame for the model: JPEG at model size, so image pixels are model px (docs/research/eyes-hands-safety.md
/// §3, §6.3). Never written to disk.
public struct ScreenFrame: Sendable, Equatable {
  public var jpeg: Data
  /// Pixels.
  public var size: CGSize
  public var display: DisplayInfo
  /// The zoomed region in model space, if this is a zoom; its pixels are then not model px.
  public var region: CGRect?
  public var takenAt: ContinuousClock.Instant

  /// The text that goes with the image: its size and space.
  public var caption: String {
    let base = "screenshot \(Int(size.width))x\(Int(size.height)) display \(display.number)"
    if let region {
      return base
        + " zoom of [\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))]: "
        + "image px are not model px; to act, use model coordinates inside that region"
    }
    let space =
      display.scale == 1 ? "model px = screen points" : String(format: "model px = %.2f × screen points", display.scale)
    return base + " (\(space))"
  }
}

public enum CaptureError: Error, Sendable, Equatable {
  case notAllowed
  case noDisplay
  case failed(String)

  public var words: String {
    switch self {
    case .notAllowed: "not_allowed: Sosia doesn't have Screen Recording permission yet"
    case .noDisplay: "no_display: that display isn't connected"
    case .failed(let what): "capture_failed: \(what)"
    }
  }
}

/// Screen frames (SPEC §8.1.2). A low-rate stream runs while Sosia is awake and keeps only the latest frame;
/// a one-off capture covers the moment before the stream's first frame, and zooms. Sosia's own windows (the
/// overlay, the ghost pointer, the confirm row) and the excluded apps are left out by the capture filter:
/// `sharingType = .none` alone no longer hides a window from ScreenCaptureKit (research §6.1).
public actor ScreenCapture {
  private let excluded: @Sendable () -> Set<String>
  private var stream: SCStream?
  private var streamDisplay: DisplayInfo?
  /// The excluded apps running when the stream's filter was made. An excluded app launched since isn't in it.
  private var filteredApps: Set<pid_t> = []
  /// The stream is restarted once per wake after it stops with an error; after that, frames are one-off captures.
  private var restartsLeft = 0
  private let sink = FrameSink()
  private let queue = DispatchQueue(label: "app.sosia.frames", qos: .userInitiated)
  private static let log = Logger(subsystem: "app.sosia", category: "eyes")
  /// A streamed frame older than this is not trusted; a fresh one is captured instead.
  static let fresh: Duration = .milliseconds(1500)

  public init(excluded: @escaping @Sendable () -> Set<String>) {
    self.excluded = excluded
  }

  public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

  // MARK: Stream

  /// Starts the stream on `display` at 3 frames a second, or keeps the one running there. Called on wake.
  public func start(on display: DisplayInfo) async throws(CaptureError) {
    restartsLeft = 1
    try await begin(on: display)
  }

  private func begin(on display: DisplayInfo) async throws(CaptureError) {
    guard Self.allowed else { throw .notAllowed }
    if stream != nil, streamDisplay?.id == display.id { return }
    await stop()
    filteredApps = excludedRunning()
    let (filter, configuration) = try await setup(display: display, size: display.modelSize)
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 3)
    configuration.queueDepth = 3
    let stream = SCStream(filter: filter, configuration: configuration, delegate: sink)
    do {
      try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: queue)
      try await stream.startCapture()
    } catch {
      throw .failed(String(describing: error))
    }
    sink.reset(display: display)
    self.stream = stream
    streamDisplay = display
  }

  /// Stops the stream; the menu bar's recording light goes out.
  public func stop() async {
    guard let stream else { return }
    self.stream = nil
    streamDisplay = nil
    sink.reset(display: nil)
    try? await stream.stopCapture()
  }

  /// The latest streamed frame of `display` if it is fresh, else a new capture.
  public func frame(of display: DisplayInfo) async throws(CaptureError) -> ScreenFrame {
    if sink.stoppedWithError, let running = streamDisplay {
      await stop()
      if restartsLeft > 0 {
        restartsLeft -= 1
        try? await begin(on: running)
      }
    }
    if stream != nil, excludedRunning() != filteredApps {
      // An excluded app opened or quit since the filter was made: refilter, and don't trust frames until then.
      await refilter()
      return try await capture(display: display, region: nil)
    }
    if let latest = sink.latest(for: display, within: Self.fresh), let frame = encode(latest.buffer, display: display) {
      return frame
    }
    return try await capture(display: display, region: nil)
  }

  // MARK: One-off

  /// One capture of `display`, or of `region` (model space) zoomed up to twice its size.
  public func capture(display: DisplayInfo, region: CGRect?) async throws(CaptureError) -> ScreenFrame {
    guard Self.allowed else { throw .notAllowed }
    var size = display.modelSize
    var source: CGRect?
    if let region {
      let points = CGRect(
        x: region.minX / display.scale, y: region.minY / display.scale, width: region.width / display.scale,
        height: region.height / display.scale
      ).intersection(CGRect(origin: .zero, size: display.frame.size))
      guard !points.isNull, points.width >= 1, points.height >= 1 else {
        throw .failed("the region is off the display")
      }
      source = points
      let zoom = min(2, Geometry.modelLongEdge / max(points.width, points.height))
      size = CGSize(width: (points.width * zoom).rounded(), height: (points.height * zoom).rounded())
    }
    let (filter, configuration) = try await setup(display: display, size: size)
    if let source { configuration.sourceRect = source }
    let image: CGImage
    do {
      image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    } catch {
      throw .failed(String(describing: error))
    }
    guard let jpeg = ImageEncoder.jpeg(image) else { throw .failed("JPEG encoding failed") }
    return ScreenFrame(
      jpeg: jpeg, size: CGSize(width: image.width, height: image.height), display: display, region: region,
      takenAt: .now)
  }

  // MARK: -

  /// The process ids of the excluded apps running now.
  private func excludedRunning() -> Set<pid_t> {
    let excluded = excluded()
    return Set(
      NSWorkspace.shared.runningApplications.filter { excluded.contains($0.bundleIdentifier ?? "") }
        .map(\.processIdentifier))
  }

  /// Rebuilds the running stream's filter for the apps running now.
  private func refilter() async {
    guard let stream, let display = streamDisplay else { return }
    filteredApps = excludedRunning()
    sink.reset(display: display)
    do {
      let (filter, _) = try await setup(display: display, size: display.modelSize)
      try await stream.updateContentFilter(filter)
    } catch {
      Self.log.error("the frame filter wasn't updated; stopping the stream")
      await stop()
    }
  }

  private func setup(display: DisplayInfo, size: CGSize) async throws(CaptureError) -> (
    SCContentFilter, SCStreamConfiguration
  ) {
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    } catch {
      throw CGPreflightScreenCaptureAccess() ? .failed(String(describing: error)) : .notAllowed
    }
    guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw .noDisplay }
    let filter = CaptureFilter.make(display: scDisplay, apps: content.applications, excluded: excluded())
    let configuration = SCStreamConfiguration()
    configuration.width = Int(size.width)
    configuration.height = Int(size.height)
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.showsCursor = true
    configuration.capturesAudio = false
    configuration.colorSpaceName = CGColorSpace.sRGB
    return (filter, configuration)
  }

  private func encode(_ buffer: CVPixelBuffer, display: DisplayInfo) -> ScreenFrame? {
    guard let image = ImageEncoder.image(buffer), let jpeg = ImageEncoder.jpeg(image) else { return nil }
    return ScreenFrame(
      jpeg: jpeg, size: CGSize(width: image.width, height: image.height), display: display, region: nil, takenAt: .now)
  }
}

/// What the capture leaves out.
public enum CaptureFilter {
  /// The display without Sosia's own app (matched by process id) and the excluded apps (by bundle id).
  public static func make(display: SCDisplay, apps: [SCRunningApplication], excluded: Set<String>) -> SCContentFilter {
    let own = Int32(ProcessInfo.processInfo.processIdentifier)
    let left = apps.filter { $0.processID == own || excluded.contains($0.bundleIdentifier) }
    return SCContentFilter(display: display, excludingApplications: left, exceptingWindows: [])
  }
}

/// Receives the stream's frames on the capture queue and keeps the latest complete one.
private final class FrameSink: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
  struct Latest: @unchecked Sendable {
    // Safe: a captured pixel buffer is never written again; it is only read, to encode it.
    let buffer: CVPixelBuffer
    let at: ContinuousClock.Instant
    let display: CGDirectDisplayID
  }

  private struct State {
    var latest: Latest?
    var display: CGDirectDisplayID?
    var stoppedWithError = false
  }

  private let state = Mutex(State())

  func reset(display: DisplayInfo?) {
    state.withLock { $0 = State(latest: nil, display: display?.id, stoppedWithError: false) }
  }

  func latest(for display: DisplayInfo, within age: Duration) -> Latest? {
    state.withLock { state in
      guard let latest = state.latest, latest.display == display.id, .now - latest.at < age else { return nil }
      return latest
    }
  }

  var stoppedWithError: Bool { state.withLock { $0.stoppedWithError } }

  func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, Self.isComplete(sampleBuffer), let buffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    else { return }
    state.withLock { state in
      guard let display = state.display else { return }
      state.latest = Latest(buffer: buffer, at: .now, display: display)
    }
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) {
    // The next frame request stops it fully and captures afresh (research §6.1: restart, then report).
    state.withLock { $0.stoppedWithError = true }
  }

  /// Idle frames carry no new image.
  static func isComplete(_ buffer: CMSampleBuffer) -> Bool {
    guard
      let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]],
      let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
    else { return false }
    return status == .complete
  }
}
