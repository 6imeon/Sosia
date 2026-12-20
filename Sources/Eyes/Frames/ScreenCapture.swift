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
  /// When the frame arrived from the stream, or was captured: never when it was encoded.
  public var takenAt: ContinuousClock.Instant
  /// How the screen behaved after the step this frame follows, if it follows one (plan 16).
  public var settle: SettleRule.Outcome?
  /// Set when the frame shows only this app's windows, where they are on the display (plan 34).
  public var onlyApp: String? = nil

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
    return base + " (\(space))" + (settle.map { ", " + Self.words($0) } ?? "") + (onlyApp.map(Self.onlyWords) ?? "")
  }

  /// The words for a frame of one app: what is left out, and that its places are the screen's.
  static func onlyWords(_ app: String) -> String {
    "; only \(app)'s windows, where they are on the display: other apps are left out, and \(app) may be behind "
      + "them on the real screen"
  }

  static func words(_ settle: SettleRule.Outcome) -> String {
    switch settle {
    case .settled: "taken after the step, once the screen settled"
    case .unchanged: "taken after the step; the screen didn't change"
    case .stillChanging: "taken after the step while the screen was still changing; look again if it matters"
    case .unwatched: "taken after the step"
    }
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
  /// The stream's most frames a second: enough to see a screen settle within a frame or two (plan 16).
  /// ScreenCaptureKit sends nothing while the screen is still, so a still screen costs no more.
  static let framesPerSecond: Int32 = 15

  public init(excluded: @escaping @Sendable () -> Set<String>) {
    self.excluded = excluded
  }

  public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

  // MARK: Stream

  /// Starts the stream on `display`, or keeps the one running there. Called on wake.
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
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: Self.framesPerSecond)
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

  /// Waits until `display` settles after a step that ended at `stepEnd` (plan 16). When the stream isn't watching
  /// that display, waits `rule.firstChange` and says so. A cancelled wait ends at once.
  public func settle(
    after stepEnd: ContinuousClock.Instant, on display: DisplayInfo, rule: SettleRule = SettleRule()
  ) async -> SettleRule.Outcome {
    let watching = sink.generation
    while true {
      let sinceStep = ContinuousClock.now - stepEnd
      // A restarted stream drops its frames, so its silence says nothing about this step.
      guard stream != nil, streamDisplay?.id == display.id, !sink.stoppedWithError, sink.generation == watching
      else {
        if sinceStep < rule.firstChange { try? await Task.sleep(until: stepEnd + rule.firstChange) }
        return .unwatched
      }
      switch rule.verdict(lastFrame: sink.lastArrival.map { $0 - stepEnd }, sinceStep: sinceStep) {
      case .done(let outcome): return outcome
      case .wait(let until):
        do { try await Task.sleep(until: stepEnd + until) } catch { return .unwatched }
      }
    }
  }

  /// The latest streamed frame of `display` if it is fresh (and, given `newerThan`, arrived after it), else a new
  /// capture.
  public func frame(of display: DisplayInfo, newerThan: ContinuousClock.Instant? = nil) async throws(CaptureError)
    -> ScreenFrame
  {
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
    if let latest = sink.latest(for: display, within: Self.fresh), newerThan.map({ latest.at > $0 }) ?? true,
      let frame = encode(latest.buffer, display: display, at: latest.at)
    {
      return frame
    }
    return try await capture(display: display, region: nil)
  }

  // MARK: One-off

  /// One capture of `display`, or of `region` (model space) zoomed up to twice its size. With `only`, just that
  /// app's windows, in place, as the screen would show them with nothing over them (plan 34).
  public func capture(display: DisplayInfo, region: CGRect?, only: AppInfo? = nil) async throws(CaptureError)
    -> ScreenFrame
  {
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
    let (filter, configuration) = try await setup(display: display, size: size, only: only)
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
      takenAt: .now, onlyApp: only?.name)
  }

  /// The display an app's largest window is on, for a picture of that app (plan 34); nil when it has none on screen.
  public func display(showing pid: pid_t) async -> CGDirectDisplayID? {
    guard Self.allowed,
      let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    else { return nil }
    let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }
    guard let window = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    else { return nil }
    let centre = CGPoint(x: window.frame.midX, y: window.frame.midY)
    return content.displays.first { $0.frame.contains(centre) }?.displayID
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

  func setup(display: DisplayInfo, size: CGSize, only: AppInfo? = nil) async throws(CaptureError) -> (
    SCContentFilter, SCStreamConfiguration
  ) {
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    } catch {
      throw CGPreflightScreenCaptureAccess() ? .failed(String(describing: error)) : .notAllowed
    }
    guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw .noDisplay }
    let filter: SCContentFilter
    if let only {
      guard let app = CaptureFilter.app(only.pid, in: content.applications, excluded: excluded()),
        content.windows.contains(where: {
          $0.owningApplication?.processID == only.pid && $0.isOnScreen && $0.frame.intersects(scDisplay.frame)
        })
      else {
        throw .failed(
          "\(only.name) has no window on screen on that display: it may be minimised, hidden or on another Space")
      }
      filter = SCContentFilter(display: scDisplay, including: [app], exceptingWindows: [])
    } else {
      filter = CaptureFilter.make(display: scDisplay, apps: content.applications, excluded: excluded())
    }
    let configuration = SCStreamConfiguration()
    configuration.width = Int(size.width)
    configuration.height = Int(size.height)
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.showsCursor = true
    configuration.capturesAudio = false
    configuration.colorSpaceName = CGColorSpace.sRGB
    return (filter, configuration)
  }

  private func encode(_ buffer: CVPixelBuffer, display: DisplayInfo, at: ContinuousClock.Instant) -> ScreenFrame? {
    guard let image = ImageEncoder.image(buffer), let jpeg = ImageEncoder.jpeg(image) else { return nil }
    return ScreenFrame(
      jpeg: jpeg, size: CGSize(width: image.width, height: image.height), display: display, region: nil, takenAt: at)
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

  /// The one app a frame of only that app shows: never Sosia, never an excluded app.
  public static func app(_ pid: pid_t, in apps: [SCRunningApplication], excluded: Set<String>)
    -> SCRunningApplication?
  {
    guard pid != ProcessInfo.processInfo.processIdentifier else { return nil }
    return apps.first { $0.processID == pid && !excluded.contains($0.bundleIdentifier) }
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
    /// Counts resets, so a wait can tell that the stream was restarted under it.
    var generation = 0
  }

  private let state = Mutex(State())

  func reset(display: DisplayInfo?) {
    state.withLock {
      $0 = State(latest: nil, display: display?.id, stoppedWithError: false, generation: $0.generation + 1)
    }
  }

  func latest(for display: DisplayInfo, within age: Duration) -> Latest? {
    state.withLock { state in
      guard let latest = state.latest, latest.display == display.id, .now - latest.at < age else { return nil }
      return latest
    }
  }

  var stoppedWithError: Bool { state.withLock { $0.stoppedWithError } }

  /// When the newest complete frame arrived from the display the stream watches.
  var lastArrival: ContinuousClock.Instant? { state.withLock { $0.latest?.at } }

  var generation: Int { state.withLock { $0.generation } }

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
