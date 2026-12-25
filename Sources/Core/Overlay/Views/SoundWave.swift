import AppKit
import QuartzCore

/// The sound wave in the pill (plan 56; docs/design/reply-notes.html): five bars that follow the owner's voice while
/// Sosia listens, and Sosia's while it speaks. The overlay owns it and moves it each frame, as it does the orb.
final class SoundWave: NSView {
  private typealias Look = Tokens.Wave

  nonisolated enum Mode: Equatable {
    /// Follows the voice, and ripples a little in a quiet room.
    case live
    /// Follows the voice, without the ripple or the sway: Reduce Motion.
    case still
    /// Nothing is heard or said: low grey bars.
    case flat
  }

  private let bars: [CALayer]
  /// How much of the level each bar takes: the middle one most.
  private static let shape: [Double] = [0.62, 0.9, 1, 0.84, 0.56]
  /// The level, smoothed so the bars don't jitter.
  private var level = 0.0
  private var mode: Mode?
  private(set) var heights = [CGFloat](repeating: Look.rest, count: Look.bars)

  override init(frame: NSRect) {
    bars = (0..<Look.bars).map { _ in CALayer() }
    super.init(frame: frame)
    wantsLayer = true
    for bar in bars {
      bar.cornerRadius = Look.barWidth / 2
      layer?.addSublayer(bar)
    }
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    without { place() }
  }

  /// Moves the bars on by a frame: `level` is the voice's, 0 to 1.
  func step(dt: Double, now: Double, level new: Float, mode: Mode) {
    level += (Double(new) - level) * min(1, dt * 22)
    let next = Self.heights(level: level, now: now, mode: mode)
    guard next != heights || mode != self.mode else { return }
    let recoloured = (mode == .flat) != (self.mode == .flat) || self.mode == nil
    self.mode = mode
    heights = next
    without {
      if recoloured { bars.forEach { $0.backgroundColor = (mode == .flat ? Look.still : Look.live).cgColor } }
      place()
    }
  }

  static func heights(level: Double, now: Double, mode: Mode) -> [CGFloat] {
    shape.enumerated().map { index, share in
      guard mode != .flat else { return Look.rest }
      let i = Double(index)
      let ripple = mode == .live && level < 0.05 ? 1.7 * max(0, sin(now * 2.6 - i * 0.8)) : 0
      let sway = mode == .live ? 0.7 + 0.3 * sin(now * (10 + i * 2.3) + i * 1.9) : 1
      let voice = Double(Look.height - Look.rest) * min(max(level, 0), 1) * share * sway
      return Look.rest + CGFloat(ripple + voice)
    }
  }

  private func place() {
    for (index, bar) in bars.enumerated() {
      bar.bounds.size = CGSize(width: Look.barWidth, height: heights[index])
      bar.position = CGPoint(
        x: Look.barWidth / 2 + CGFloat(index) * (Look.barWidth + Look.gap), y: bounds.midY)
    }
  }
}
