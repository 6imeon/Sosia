import AppKit
import Observation
import SwiftUI

/// The orb for windows other than the overlay (plan 46): a live one, and a still of each colour. It shares the
/// overlay's renderer, so the shaders are compiled once.
@Observable
public final class OrbArt {
  @ObservationIgnored private let loading: Task<OverlayRenderer?, Never>?
  private(set) var renderer: OverlayRenderer?
  private var stills: [OrbColour: NSImage] = [:]

  /// The size a still is drawn at: enough for the largest one shown, on a Retina display.
  private static let stillPixels = 160

  init(loading: Task<OverlayRenderer?, Never>?) { self.loading = loading }

  /// Draws the stills once the shaders are ready. Without Metal, a plain disc in the colour shows instead.
  public func load() async {
    guard renderer == nil, let renderer = await loading?.value else { return }
    for colour in OrbColour.allCases where stills[colour] == nil {
      let palette = Theme.day.tinted(colour).orbPalette
      guard let image = OrbStill.render(renderer, pixels: Self.stillPixels, palette: palette) else { continue }
      stills[colour] = NSImage(cgImage: image, size: NSSize(width: Self.stillPixels / 2, height: Self.stillPixels / 2))
    }
    self.renderer = renderer
  }

  func still(_ colour: OrbColour) -> NSImage? { stills[colour] }
}

/// A still orb, `size` points across.
public struct StillOrb: View {
  let art: OrbArt
  let colour: OrbColour
  let size: CGFloat

  public init(_ art: OrbArt, colour: OrbColour, size: CGFloat) {
    (self.art, self.colour, self.size) = (art, colour, size)
  }

  public var body: some View {
    Group {
      if let image = art.still(colour) {
        Image(nsImage: image).resizable().interpolation(.high)
      } else {
        Circle().fill(colour.swatch)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// The orb, moving as it does on the island, its sphere `size` points across.
public struct LiveOrb: View {
  let art: OrbArt
  let colour: OrbColour
  let size: CGFloat
  let phase: OverlayPhase
  /// The voice's raw level, read each frame.
  let level: () -> Float
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(
    _ art: OrbArt, colour: OrbColour, size: CGFloat, phase: OverlayPhase = .listening,
    level: @escaping () -> Float = { 0 }
  ) {
    (self.art, self.colour, self.size) = (art, colour, size)
    (self.phase, self.level) = (phase, level)
  }

  public var body: some View {
    Color.clear
      .frame(width: size, height: size)
      .overlay {
        if let renderer = art.renderer {
          // The halo spills outside the sphere's own room, as on the island.
          LiveOrbSurface(
            renderer: renderer, theme: Theme.of(dark: scheme == .dark).tinted(colour), phase: phase, level: level,
            reduceMotion: reduceMotion
          )
          .frame(width: size * Tokens.Island.orbHalo, height: size * Tokens.Island.orbHalo)
        } else {
          StillOrb(art, colour: colour, size: size)
        }
      }
      .accessibilityHidden(true)
  }
}

private struct LiveOrbSurface: NSViewRepresentable {
  let renderer: OverlayRenderer
  let theme: Theme
  let phase: OverlayPhase
  let level: () -> Float
  let reduceMotion: Bool

  func makeNSView(context: Context) -> LiveOrbView { LiveOrbView(renderer) }

  func updateNSView(_ view: LiveOrbView, context: Context) {
    view.theme = theme
    view.phase = phase
    view.level = level
    view.reduceMotion = reduceMotion
  }

  static func dismantleNSView(_ view: LiveOrbView, coordinator: ()) { view.stop() }
}

/// Draws the orb on its own clock, only while its window can be seen.
private final class LiveOrbView: SeenView {
  var theme = Theme.day { didSet { if theme != oldValue { drawOnce() } } }
  var phase = OverlayPhase.listening { didSet { clock.slow = phase != .speaking && phase != .working } }
  var level: () -> Float = { 0 }
  var reduceMotion = false
  private let renderer: OverlayRenderer
  private let surface: OrbSurface
  private let clock = FrameClock()
  private var orb = OrbAnimator()

  init(_ renderer: OverlayRenderer) {
    self.renderer = renderer
    surface = OrbSurface(frame: .zero)
    super.init(frame: .zero)
    renderer.configure(surface.metal)
    addSubview(surface)
    clock.slow = true
    clock.onFrame = { [weak self] dt, now in self?.draw(dt: dt, now: now) }
  }

  override func layout() {
    super.layout()
    surface.frame = bounds
    surface.layoutSubtreeIfNeeded()
    drawOnce()
  }

  /// Covered, the clock is off, but the window can still be pictured (Mission Control, a Dock preview): it must hold
  /// an orb, not a hole.
  private func drawOnce() {
    if !isSeen { draw(dt: 0, now: CACurrentMediaTime()) }
  }

  override func seenChanged(_ seen: Bool) {
    if seen { clock.start(on: self) } else { clock.stop() }
  }

  override func stop() {
    super.stop()
    clock.stop()
  }

  private func draw(dt: Double, now: Double) {
    let metal = surface.metal
    orb.step(
      dt: dt, now: now * 1000, phase: phase, level: levelFromRMS(level()), dark: theme.isNight,
      reduceMotion: reduceMotion)
    without { metal.setAffineTransform(CGAffineTransform(scaleX: CGFloat(orb.scale), y: CGFloat(orb.scale))) }
    let pixels = SIMD2(Float(metal.drawableSize.width), Float(metal.drawableSize.height))
    renderer.draw([
      .init(layer: metal, shader: .orb(orb.uniforms(drawablePixels: pixels, palette: theme.orbPalette)))
    ])
  }
}

/// A picture that takes no clicks and knows when its window can be seen, so nothing moves in a closed or covered one.
class SeenView: NSView {
  private var observer: (any NSObjectProtocol)?
  private(set) var isSeen = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// For subclasses: called on each change.
  func seenChanged(_ seen: Bool) {}

  /// The view is going for good.
  func stop() {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    update(false)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    guard let window else { return update(false) }
    observer = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
    ) { [weak self] _ in
      // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
      MainActor.assumeIsolated { self?.lookAgain() }
    }
    lookAgain()
  }

  private func lookAgain() { update(window?.occlusionState.contains(.visible) == true) }

  private func update(_ seen: Bool) {
    guard seen != isSeen else { return }
    isSeen = seen
    seenChanged(seen)
  }
}
