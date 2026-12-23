import AppKit
import QuartzCore

/// The overlay's one display link (docs/research/edge-look.md §2.2, §4.3). It runs only while the overlay is awake
/// or fading out; asleep there is no link at all, so nothing ticks.
final class FrameClock: NSObject {
  /// Called each frame with the time since the last frame and the link's timestamp, both in seconds.
  var onFrame: ((_ dt: Double, _ now: Double) -> Void)?
  private var link: CADisplayLink?
  private var last: CFTimeInterval?
  private var powerObserver: NSObjectProtocol?

  /// 30 fps while waiting (the light is dim and slow); 60 otherwise. Low Power Mode is always 30.
  var slow = false {
    didSet { if slow != oldValue { applyRate() } }
  }

  override init() {
    super.init()
    powerObserver = NotificationCenter.default.addObserver(
      forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
    ) { [weak self] _ in
      // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
      MainActor.assumeIsolated { self?.applyRate() }
    }
  }

  isolated deinit {
    if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
  }

  /// Starts ticking with the display of `view`'s screen; does nothing if already running.
  func start(on view: NSView) {
    guard link == nil else { return }
    let link = view.displayLink(target: self, selector: #selector(tick(_:)))
    self.link = link
    last = nil
    applyRate()
    link.add(to: .main, forMode: .common)
  }

  func stop() {
    link?.invalidate()
    link = nil
    last = nil
  }

  /// The frame-rate range for the current state.
  static func range(slow: Bool, lowPower: Bool) -> CAFrameRateRange {
    slow || lowPower
      ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
      : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
  }

  private func applyRate() {
    link?.preferredFrameRateRange = Self.range(slow: slow, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
  }

  @objc private func tick(_ link: CADisplayLink) {
    let now = link.timestamp
    let dt = last.map { now - $0 } ?? 1.0 / 60
    last = now
    onFrame?(dt, now)
  }
}
