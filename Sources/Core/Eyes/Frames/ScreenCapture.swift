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
    case .settled: "taken after the step, once its app settled"
    case .unchanged: "taken after the step; nothing changed where its app shows"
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
  /// The apps the stream's filter leaves out. macOS lists only apps that have a window, so an excluded app without
  /// one, or launched since, isn't among them.
  private var filteredApps: Set<pid_t> = []
  /// The bundle ids to leave out as that filter was made. The owner can change them at any time (plan 65).
  private var filteredFor: Set<String> = []
  /// The last filter made, for the next one-off capture: listing every window for a new one takes longer than the
  /// picture itself (plan 121).
  private var kept: Kept?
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
  /// While a step is waited for, so that its change is seen sooner (plan 121). Never for longer: with a video playing it
  /// costs four times the frames.
  static let framesWhileSettling: Int32 = 60
  /// How many waits there are now.
  private var settling = 0
  /// The most frames a second the running stream was last asked for.
  private var rate = framesPerSecond
  private var isChangingRate = false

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
    let filter = try await setup(display: display)
    (filteredApps, filteredFor) = (filter.left, filter.leaving)
    let configuration = Self.streaming(display, Self.framesPerSecond)
    let stream = SCStream(filter: filter.filter, configuration: configuration, delegate: sink)
    do {
      try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: queue)
      try await stream.startCapture()
    } catch {
      throw .failed(String(describing: error))
    }
    sink.reset(display: display)
    self.stream = stream
    streamDisplay = display
    rate = Self.framesPerSecond
    changeRate()
  }

  private static func streaming(_ display: DisplayInfo, _ rate: Int32) -> SCStreamConfiguration {
    let configuration = configuration(size: display.modelSize)
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: rate)
    configuration.queueDepth = 3
    return configuration
  }

  /// Asks the stream for what is wanted now, one request at a time. Not waited for: a wait goes on at the old rate until
  /// macOS has changed it, about 30 ms.
  private func changeRate() {
    guard !isChangingRate else { return }
    isChangingRate = true
    Task {
      while let stream, let display = streamDisplay {
        let wanted = settling > 0 ? Self.framesWhileSettling : Self.framesPerSecond
        guard rate != wanted else { break }
        do { try await stream.updateConfiguration(Self.streaming(display, wanted)) } catch { break }
        // Another stream may have begun meanwhile, at its own rate.
        if self.stream === stream { rate = wanted }
      }
      isChangingRate = false
    }
  }

  /// Stops the stream; the menu bar's recording light goes out.
  public func stop() async {
    guard let stream else { return }
    self.stream = nil
    streamDisplay = nil
    kept = nil
    sink.reset(display: nil)
    try? await stream.stopCapture()
  }

  /// What is on the screen now, for a step about to act.
  public func before() -> ScreenBefore { sink.before(ListedWindow.onScreen()) }

  /// Waits until `display` settles after a step that ended at `stepEnd` (plan 16). With `app`, only where that app is
  /// on top, and what came up since `before`, have to be still (plan 65): another window's video doesn't hold the step
  /// up, nor does a spinner that was turning already.
  /// When the stream isn't watching that display, waits `rule.firstChange` and says so. A cancelled wait ends at once.
  public func settle(
    after stepEnd: ContinuousClock.Instant, on display: DisplayInfo, app: pid_t? = nil,
    since before: ScreenBefore? = nil, rule: SettleRule = SettleRule()
  ) async -> SettleRule.Outcome {
    settling += 1
    changeRate()
    defer {
      settling -= 1
      changeRate()
    }
    let watching = sink.generation
    let before = before ?? self.before()
    let area = app.map { SettleArea(pid: $0, before: before) }
    while true {
      let sinceStep = ContinuousClock.now - stepEnd
      // A restarted stream drops its frames, so its silence says nothing about this step.
      guard stream != nil, streamDisplay?.id == display.id, !sink.stoppedWithError, sink.generation == watching
      else {
        if sinceStep < rule.firstChange { try? await Task.sleep(until: stepEnd + rule.firstChange) }
        return .unwatched
      }
      let last = sink.lastChange(in: area, on: display, since: before)
      switch rule.verdict(lastFrame: last.map { $0 - stepEnd }, sinceStep: sinceStep) {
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
    if stream != nil, filteredFor != excluded() || hasUnfiltered(filteredApps) {
      // The owner changed the list, or an excluded app the filter doesn't leave out has a window up: refilter, and
      // don't trust frames until then.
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
    let image = try await shot(display, size: size, only: only, source: source)
    guard let jpeg = ImageEncoder.jpeg(image) else { throw .failed("JPEG encoding failed") }
    return ScreenFrame(
      jpeg: jpeg, size: CGSize(width: image.width, height: image.height), display: display, region: region,
      takenAt: .now, onlyApp: only?.name)
  }

  /// The display an app's largest window is on, for a picture of that app (plan 34); nil when it has none on screen.
  public func display(showing pid: pid_t) -> CGDirectDisplayID? {
    guard Self.allowed else { return nil }
    return CaptureFilter.display(showing: pid, in: ListedWindow.onScreen(), of: Displays.current())
  }

  // MARK: -

  /// The apps running that must stay out of frames and that a filter which left out `left` doesn't know of: launched
  /// since, or without a window as it was made.
  private func missed(by left: Set<pid_t>) -> Set<pid_t> {
    let (excluded, own) = (excluded(), ProcessInfo.processInfo.processIdentifier)
    let running = NSWorkspace.shared.runningApplications.filter {
      $0.processIdentifier == own || excluded.contains($0.bundleIdentifier ?? "")
    }
    return Set(running.map(\.processIdentifier)).subtracting(left)
  }

  /// One of those has a window on screen. The windows are listed only when there is such an app.
  private func hasUnfiltered(_ left: Set<pid_t>) -> Bool {
    let missed = missed(by: left)
    return !missed.isEmpty && CaptureFilter.shows(missed, in: ListedWindow.onScreen(withOwn: true))
  }

  /// One picture of `display`. An app that must stay out may open its first window between the filter and the picture:
  /// the picture is then thrown away, and taken again once. The last filter is used while it still says what a new one
  /// would, and a picture it gets wrong, or can't take, is taken again with a new one.
  func shot(
    _ display: DisplayInfo, size: CGSize, only: AppInfo? = nil, source: CGRect? = nil, cursor: Bool = true
  ) async throws(CaptureError) -> CGImage {
    for attempt in 0..<3 {
      let old = attempt == 0 ? keptFilter(display: display, only: only) : nil
      let filter: Kept
      if let old { filter = old } else { filter = try await setup(display: display, only: only) }
      let configuration = Self.configuration(size: size)
      if let source { configuration.sourceRect = source }
      configuration.showsCursor = cursor
      let image: CGImage
      do {
        image = try await SCScreenshotManager.captureImage(
          contentFilter: filter.filter, configuration: configuration)
      } catch {
        kept = nil
        if old != nil { continue }
        throw .failed(String(describing: error))
      }
      // A picture of one app has no other in it.
      if only != nil || !hasUnfiltered(filter.left) { return image }
      kept = nil
    }
    throw .failed("an app Sosia doesn't look at was opening")
  }

  /// The last filter, while a new one would be the same: the same display, the same apps to leave out and none it
  /// misses, and for one app's picture, the same app with a window there. A filter goes by app, so windows that open,
  /// close or move since are already seen to.
  private func keptFilter(display: DisplayInfo, only: AppInfo?) -> Kept? {
    guard let kept, kept.display == display, kept.only == only, kept.leaving == excluded() else { return nil }
    if let only {
      return CaptureFilter.shows([only.pid], in: ListedWindow.onScreen(), on: display.frame) ? kept : nil
    }
    return hasUnfiltered(kept.left) ? nil : kept
  }

  /// Rebuilds the running stream's filter for the apps running now.
  private func refilter() async {
    guard let stream, let display = streamDisplay else { return }
    sink.reset(display: display)
    do {
      let filter = try await setup(display: display)
      try await stream.updateContentFilter(filter.filter)
      (filteredApps, filteredFor) = (filter.left, filter.leaving)
      // Frames made with the old filter may have come while the new one was set, or be on their way.
      sink.reset(display: display, notBefore: CMClockGetTime(CMClockGetHostTimeClock()))
    } catch {
      Self.log.error("the frame filter wasn't updated; stopping the stream")
      await stop()
    }
  }

  /// A new filter, for the apps running now.
  private func setup(display: DisplayInfo, only: AppInfo? = nil) async throws(CaptureError) -> Kept {
    let content: SCShareableContent
    do {
      // Windows off screen too: an app hidden now may show its window later, and the stream's filter is made only
      // once (plan 65).
      content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    } catch {
      throw CGPreflightScreenCaptureAccess() ? .failed(String(describing: error)) : .notAllowed
    }
    guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw .noDisplay }
    let filter: SCContentFilter
    let leaving = excluded()
    let left = CaptureFilter.leftOut(content.applications, excluded: leaving)
    if let only {
      guard let app = CaptureFilter.app(only.pid, in: content.applications, excluded: leaving),
        content.windows.contains(where: {
          $0.owningApplication?.processID == only.pid && $0.isOnScreen && $0.frame.intersects(scDisplay.frame)
        })
      else {
        throw .failed(
          "\(only.name) has no window on screen on that display: it may be minimised, hidden or on another Space")
      }
      filter = SCContentFilter(display: scDisplay, including: [app], exceptingWindows: [])
    } else {
      filter = SCContentFilter(display: scDisplay, excludingApplications: left, exceptingWindows: [])
    }
    let new = Kept(
      filter: filter, display: display, only: only, left: Set(left.map(\.processID)), leaving: leaving)
    kept = new
    return new
  }

  private struct Kept {
    let filter: SCContentFilter
    let display: DisplayInfo
    let only: AppInfo?
    /// The apps it leaves out, and the bundle ids it was made for.
    let left: Set<pid_t>
    let leaving: Set<String>
  }

  static func configuration(size: CGSize) -> SCStreamConfiguration {
    let configuration = SCStreamConfiguration()
    configuration.width = Int(size.width)
    configuration.height = Int(size.height)
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.showsCursor = true
    configuration.capturesAudio = false
    configuration.colorSpaceName = CGColorSpace.sRGB
    // Without it macOS makes a picture smaller but never larger: on a display with one pixel a point, what is there came out
    // in the corner of a picture that is mostly empty, and everything read off it was in the wrong place (plan 100).
    configuration.scalesToFit = true
    return configuration
  }

  private func encode(_ buffer: CVPixelBuffer, display: DisplayInfo, at: ContinuousClock.Instant) -> ScreenFrame? {
    guard let image = ImageEncoder.image(buffer), let jpeg = ImageEncoder.jpeg(image) else { return nil }
    return ScreenFrame(
      jpeg: jpeg, size: CGSize(width: image.width, height: image.height), display: display, region: nil, takenAt: at)
  }
}

/// What the capture leaves out.
public enum CaptureFilter {
  /// What a display's frames leave out: Sosia's own app (matched by process id) and the excluded apps (by bundle id).
  static func leftOut(_ apps: [SCRunningApplication], excluded: Set<String>) -> [SCRunningApplication] {
    let own = Int32(ProcessInfo.processInfo.processIdentifier)
    return apps.filter { $0.processID == own || excluded.contains($0.bundleIdentifier) }
  }

  /// One of `apps` has a window on screen, or on the display at `frame`.
  static func shows(_ apps: Set<pid_t>, in windows: [ListedWindow], on frame: CGRect? = nil) -> Bool {
    windows.contains { window in apps.contains(window.pid) && frame.map(window.frame.intersects) ?? true }
  }

  /// The display that holds the middle of an app's largest ordinary window.
  static func display(showing pid: pid_t, in windows: [ListedWindow], of displays: [DisplayInfo])
    -> CGDirectDisplayID?
  {
    let own = windows.filter { $0.pid == pid && $0.layer == 0 }
    guard let window = own.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    else { return nil }
    return displays.first { $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) }?.id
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
    var tiles: ScreenTiles?
    /// Frames made before this, on the host's clock, are from an old filter.
    var notBefore = CMTime.zero
  }

  private let state = Mutex(State())

  func reset(display: DisplayInfo?, notBefore: CMTime = .zero) {
    state.withLock {
      $0 = State(
        latest: nil, display: display?.id, stoppedWithError: false, generation: $0.generation + 1,
        notBefore: notBefore)
    }
  }

  func latest(for display: DisplayInfo, within age: Duration) -> Latest? {
    state.withLock { state in
      guard let latest = state.latest, latest.display == display.id, .now - latest.at < age else { return nil }
      return latest
    }
  }

  var stoppedWithError: Bool { state.withLock { $0.stoppedWithError } }

  /// When the watched display last changed inside `area`, or anywhere without one or when its app shows nowhere.
  /// What was moving by itself before the step doesn't count, unless there is nothing else.
  func lastChange(
    in area: SettleArea?, on display: DisplayInfo, since before: ScreenBefore
  ) -> ContinuousClock.Instant? {
    let (grid, generation) = state.withLock { ($0.tiles, $0.generation) }
    guard let tiles = grid else { return nil }
    var watched = Set(tiles.changed.indices)
    if let area {
      let shown = area.tiles(
        ListedWindow.onScreen(), columns: tiles.columns, rows: tiles.rows, display: display.frame, scale: display.scale)
      if !shown.isEmpty { watched = shown }
    }
    let calm = generation == before.generation ? watched.subtracting(before.restless) : watched
    return tiles.lastChange(in: calm.isEmpty ? watched : calm)
  }

  func before(_ windows: [ListedWindow]) -> ScreenBefore {
    state.withLock {
      ScreenBefore(windows: windows, restless: $0.tiles?.restless(at: .now) ?? [], generation: $0.generation)
    }
  }

  var generation: Int { state.withLock { $0.generation } }

  func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, Self.isComplete(sampleBuffer), let buffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    else { return }
    let now = ContinuousClock.now
    let generation = generation
    let grid = ScreenTiles.prints(of: buffer)
    state.withLock { state in
      // The stream may have been given another filter while the tiles were read.
      guard let display = state.display, state.generation == generation,
        CMSampleBufferGetPresentationTimeStamp(sampleBuffer) >= state.notBefore
      else { return }
      state.latest = Latest(buffer: buffer, at: now, display: display)
      guard let grid else { return }
      if state.tiles == nil {
        state.tiles = ScreenTiles(columns: grid.columns, rows: grid.rows, prints: grid.prints, at: now)
      } else {
        state.tiles?.take(columns: grid.columns, rows: grid.rows, prints: grid.prints, at: now)
      }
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
