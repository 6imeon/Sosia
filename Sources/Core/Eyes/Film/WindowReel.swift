import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit
import Synchronization
import VideoToolbox

/// A moment of film, still packed (plan 108).
public struct FilmClip: Sendable {
  public struct Still: Sendable {
    public let image: CGImage
    /// Seconds on the Mac's own clock.
    public let at: Double
    public init(image: CGImage, at: Double) { (self.image, self.at) = (image, at) }
  }

  public let start: Double
  public let end: Double
  /// What was on the screen at each of these times, the same picture only once.
  public let stills: @Sendable ([Double]) async -> [Still]

  public init(start: Double, end: Double, stills: @escaping @Sendable ([Double]) async -> [Still]) {
    (self.start, self.end, self.stills) = (start, end, stills)
  }
}

/// Films one window and keeps the last half minute, in memory only (plan 108).
public protocol Filming: Actor {
  /// Films this part of a window, counted from its top left, or goes on if it does already. Nothing outside it is captured.
  /// False when it can't.
  func film(_ window: CGWindowID, _ part: CGRect, perSecond: Int) async -> Bool
  /// Everything it holds goes.
  func stop() async
  /// The window was looked at for passwords just then; see `FilmRoll`.
  func looked(at time: Double, isClear: Bool)
  func clip(from: Double, to: Double) -> FilmClip?
}

public enum FilmClock {
  /// The clock that frames carry their times in.
  public static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
}

/// Of the window alone, so nothing in front of it is in it, and neither is anything of Sosia's. The Mac's video chip packs it:
/// 1.3% of one core and 15 MB (docs/research/review-together.md).
public actor WindowReel: Filming {
  public static let seconds = 30.0
  static let width = 1_280
  private static let bitsPerSecond = 4_000_000

  private struct Now {
    var window: CGWindowID
    var part: CGRect
    var pixels: CGSize
    var perSecond: Int
    var stream: SCStream
    var packer: FilmPacker
  }
  private var now: Now?
  /// Counts each stop, so one that comes while a film is beginning isn't missed.
  private var stops = 0

  public init() {}

  public func film(_ window: CGWindowID, _ part: CGRect, perSecond: Int) async -> Bool {
    if let now, now.window == window, now.part == part, !now.packer.hasEnded {
      if now.perSecond == perSecond { return true }
      // Only slower or faster: what there is stays.
      if (try? await now.stream.updateConfiguration(Self.settings(now.pixels, part, perSecond))) != nil {
        guard self.now?.stream === now.stream else { return false }
        self.now?.perSecond = perSecond
        return true
      }
    }
    await stop()
    let asked = stops
    guard CGPreflightScreenCaptureAccess(),
      let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
      let found = content.windows.first(where: { $0.windowID == window })
    else { return false }
    let filter = SCContentFilter(desktopIndependentWindow: found)
    let size = Self.size(of: part.size, scale: CGFloat(filter.pointPixelScale))
    guard let packer = FilmPacker(size: size, perSecond: perSecond, bits: Self.bitsPerSecond, keeps: Self.seconds)
    else {
      return false
    }
    let stream = SCStream(filter: filter, configuration: Self.settings(size, part, perSecond), delegate: packer)
    do {
      try stream.addStreamOutput(packer, type: .screen, sampleHandlerQueue: packer.queue)
      try await stream.startCapture()
    } catch {
      packer.end()
      return false
    }
    // Stopped, or another begun, while it started.
    guard now == nil, stops == asked, !Task.isCancelled else {
      try? await stream.stopCapture()
      packer.end()
      return false
    }
    now = Now(window: window, part: part, pixels: size, perSecond: perSecond, stream: stream, packer: packer)
    return true
  }

  private static func settings(_ size: CGSize, _ part: CGRect, _ perSecond: Int) -> SCStreamConfiguration {
    let settings = SCStreamConfiguration()
    settings.sourceRect = part
    (settings.width, settings.height) = (Int(size.width), Int(size.height))
    settings.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(perSecond))
    settings.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    settings.queueDepth = 4
    settings.showsCursor = false
    settings.capturesAudio = false
    settings.ignoreShadowsSingleWindow = true
    return settings
  }

  public func stop() async {
    stops += 1
    guard let old = now else { return }
    now = nil
    old.packer.end()
    try? await old.stream.stopCapture()
  }

  public func looked(at time: Double, isClear: Bool) {
    now?.packer.roll.withLock { $0.looked(at: time, isClear: isClear) }
  }

  public func clip(from start: Double, to end: Double) -> FilmClip? {
    now?.packer.clip(from: start, to: end)
  }

  /// How much it holds: seconds and bytes. For the tests.
  var held: (seconds: Double, bytes: Int) {
    now?.packer.roll.withLock { roll in
      (roll.length, roll.runs.joined().reduce(0) { $0 + CMSampleBufferGetTotalSampleSize($1.frame.sample) })
    } ?? (0, 0)
  }

  /// In pixels, even both ways, as video has to be.
  static func size(of window: CGSize, scale: CGFloat) -> CGSize {
    let full = CGSize(width: window.width * scale, height: window.height * scale)
    let share = min(1, CGFloat(width) / max(full.width, 1))
    let even = { (length: CGFloat) in max(2, (length * share / 2).rounded(.down) * 2) }
    return CGSize(width: even(full.width), height: even(full.height))
  }
}

/// One packed frame. `CMSampleBuffer` isn't marked Sendable, but nothing changes this one once it is packed: it is only read.
struct PackedFrame: @unchecked Sendable {
  let sample: CMSampleBuffer
}

/// Takes the frames, has the video chip pack them, and keeps the newest.
///
/// Safe to share: `session` is made in `init` and never replaced, VideoToolbox's calls may come from any thread, `lastWhole`
/// is only touched on `queue`, and the rest is behind a lock.
final class FilmPacker: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  let queue = DispatchQueue(label: "app.sosia.film", qos: .utility)
  let roll: Mutex<FilmRoll<PackedFrame>>
  private let session: VTCompressionSession
  private let ended = Mutex(false)
  private var lastWhole = -Double.infinity

  var hasEnded: Bool { ended.withLock { $0 } }

  init?(size: CGSize, perSecond: Int, bits: Int, keeps seconds: Double) {
    var made: VTCompressionSession?
    VTCompressionSessionCreate(
      allocator: nil, width: Int32(size.width), height: Int32(size.height), codecType: kCMVideoCodecType_HEVC,
      encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil,
      refcon: nil, compressionSessionOut: &made)
    guard let made else { return nil }
    let settings: [(CFString, CFTypeRef)] = [
      (kVTCompressionPropertyKey_RealTime, kCFBooleanTrue),
      (kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse),
      (kVTCompressionPropertyKey_ExpectedFrameRate, perSecond as CFNumber),
      (kVTCompressionPropertyKey_AverageBitRate, bits as CFNumber),
    ]
    for (key, value) in settings { VTSessionSetProperty(made, key: key, value: value) }
    session = made
    roll = Mutex(FilmRoll(seconds: seconds))
    super.init()
  }

  func end() {
    ended.withLock { $0 = true }
    VTCompressionSessionInvalidate(session)
    roll.withLock { $0.clear() }
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, !hasEnded, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
    add(image, at: CMSampleBufferGetPresentationTimeStamp(buffer))
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) { end() }

  /// Only on `queue`.
  func add(_ image: CVPixelBuffer, at time: CMTime) {
    let isDue = time.seconds - lastWhole >= 1
    if isDue { lastWhole = time.seconds }
    let whole = isDue ? [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue as Any] as CFDictionary : nil
    VTCompressionSessionEncodeFrame(
      session, imageBuffer: image, presentationTimeStamp: time, duration: .invalid, frameProperties: whole,
      infoFlagsOut: nil
    ) { [weak self] status, _, sample in
      guard status == noErr, let self, let sample, !hasEnded else { return }
      let frame = PackedFrame(sample: sample)
      roll.withLock { $0.add(frame, at: time.seconds, isWhole: Self.isWhole(sample)) }
    }
  }

  /// For the tests: every frame given is packed.
  func settle() { VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) }

  static func isWhole(_ sample: CMSampleBuffer) -> Bool {
    let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
    return notes?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
  }

  func clip(from start: Double, to end: Double) -> FilmClip? {
    let runs = roll.withLock { $0.clip(from: start, to: end) }
    guard let first = runs.first?.first, let last = runs.last?.last else { return nil }
    return FilmClip(start: max(start, first.at), end: max(start, min(end, last.at))) { times in
      await Task.detached(priority: .userInitiated) { FilmReader.stills(of: runs, at: times) }.value
    }
  }
}

/// Unpacks single frames again.
enum FilmReader {
  static func stills(of runs: [[FilmRoll<PackedFrame>.Shown]], at times: [Double]) -> [FilmClip.Still] {
    let all = runs.enumerated().flatMap { run, shown in shown.indices.map { (run: run, place: $0, at: shown[$0].at) } }
    guard let first = all.first,
      let format = runs.first?.first.flatMap({ CMSampleBufferGetFormatDescription($0.frame.sample) })
    else { return [] }
    var wanted: [(run: Int, place: Int, at: Double)] = []
    for time in times.sorted() {
      let one = all.last { $0.at <= time } ?? first
      if wanted.last?.at != one.at { wanted.append(one) }
    }
    var session: VTDecompressionSession?
    let kind = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA] as CFDictionary
    _ = VTDecompressionSessionCreate(
      allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: kind,
      decompressionSessionOut: &session)
    guard let session else { return [] }
    defer { VTDecompressionSessionInvalidate(session) }
    var out: [FilmClip.Still] = []
    for (number, run) in runs.enumerated() {
      let places = wanted.filter { $0.run == number }.map(\.place)
      guard let last = places.max() else { continue }
      for place in 0...last {
        let isWanted = places.contains(place)
        // Without a flag for doing it later, the handler is called before this returns.
        let found = Mutex<CGImage?>(nil)
        VTDecompressionSessionDecodeFrame(
          session, sampleBuffer: run[place].frame.sample, flags: isWanted ? [] : ._DoNotOutputFrame, infoFlagsOut: nil
        ) { status, _, buffer, _, _ in
          guard isWanted, status == noErr, let buffer else { return }
          let image = ImageEncoder.image(buffer)
          found.withLock { $0 = image }
        }
        if let image = found.withLock({ $0 }) { out.append(.init(image: image, at: run[place].at)) }
      }
    }
    return out
  }
}
