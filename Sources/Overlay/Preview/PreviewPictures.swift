// Pictures of what Sosia shows, for the settings window's preview (plan 46, docs/design/settings.html, idea B). They
// take no clicks and VoiceOver skips them: the words beside them say the same.
import AppKit
import SwiftUI

/// A small screen with the island, the edge light and the ghost pointer.
public struct ScreenPicture: View {
  /// What the pointer does.
  public enum Pointer: Equatable, Sendable {
    case still
    /// Goes round three places, as fast as the overlay's own would: a share of the usual travel time, 0 to jump.
    /// `rest` is how long it stays at each.
    case travelling(scale: Double, rest: Duration)
  }

  let art: OrbArt
  let colour: OrbColour
  let quiet: Bool
  let pointer: Pointer
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static let size = CGSize(width: 320, height: 210)

  public init(_ art: OrbArt, colour: OrbColour, quiet: Bool, pointer: Pointer) {
    (self.art, self.colour, self.quiet, self.pointer) = (art, colour, quiet, pointer)
  }

  public var body: some View {
    let theme = Theme.of(dark: scheme == .dark).tinted(colour)
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    ZStack(alignment: .top) {
      shape.fill(theme.window.color)
      page(theme)
      island(theme)
      PointerSurface(theme: theme, pointer: pointer, reduceMotion: reduceMotion)
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .clipShape(shape)
    .overlay(shape.strokeBorder(theme.glow.color, lineWidth: 3))
    .background(shape.fill(theme.glow.color).blur(radius: 18).opacity(0.75))
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// The island while it listens, smaller than life; with replies on screen, the orb over its pill.
  @ViewBuilder private func island(_ theme: Theme) -> some View {
    let glass = Capsule().fill(WindowLook.island(theme).color).shadow(color: theme.shadow.color, radius: 8, y: 4)
    if quiet {
      VStack(spacing: 4) {
        StillOrb(art, colour: colour, size: 28)
        HStack(spacing: 5) {
          Text(OverlayPhase.listening.word).font(.system(size: 9.5, weight: .semibold))
          buttons(theme, size: 14)
        }
        .padding(.leading, 9)
        .padding(.trailing, 3)
        .frame(height: 20)
        .background(glass)
      }
      .foregroundStyle(theme.ink.color)
      .padding(.top, 8)
    } else {
      HStack(spacing: 7) {
        StillOrb(art, colour: colour, size: 24)
        Text(OverlayPhase.listening.word).font(.system(size: 11.5, weight: .semibold))
        Spacer(minLength: 0)
        buttons(theme, size: 22)
      }
      .foregroundStyle(theme.ink.color)
      .padding(.horizontal, 6)
      .frame(width: 178, height: 34)
      .background(glass)
      .padding(.top, 11)
    }
  }

  /// Mute and Stop.
  private func buttons(_ theme: Theme, size: CGFloat) -> some View {
    HStack(spacing: 3) {
      Image(systemName: "mic")
        .font(.system(size: size * 0.45, weight: .medium))
        .frame(width: size, height: size)
        .background(Circle().fill(theme.ink.opacity(0.09).color))
      Image(systemName: "stop.fill")
        .font(.system(size: size * 0.36, weight: .semibold))
        .foregroundStyle(theme.window.color)
        .frame(width: size, height: size)
        .background(Circle().fill(theme.ink.color))
    }
  }

  /// A page of lines behind the island.
  private func page(_ theme: Theme) -> some View {
    VStack(alignment: .leading, spacing: 11) {
      ForEach([0.52, 1, 0.88, 0.7], id: \.self) { share in
        Capsule().fill(theme.ink.opacity(0.13).color).frame(width: 212 * share, height: 8)
      }
      Spacer(minLength: 0)
    }
    .padding(20)
    .frame(width: 252, height: 150, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.ink.opacity(0.06).color))
    .padding(.top, 62)
  }
}

private struct PointerSurface: NSViewRepresentable {
  let theme: Theme
  let pointer: ScreenPicture.Pointer
  let reduceMotion: Bool

  func makeNSView(context: Context) -> PointerView { PointerView(frame: .zero) }

  func updateNSView(_ view: PointerView, context: Context) {
    view.ghost.apply(theme, contrast: false)
    view.set(pointer, reduceMotion: reduceMotion)
  }

  static func dismantleNSView(_ view: PointerView, coordinator: ()) { view.stop() }
}

/// The overlay's own ghost pointer, on the small screen.
private final class PointerView: SeenView {
  let ghost = GhostPointer()
  private var pointer = ScreenPicture.Pointer.still
  private var reduceMotion = false
  private var tour: Task<Void, Never>?

  /// Where it goes, from the top left.
  private static let stops = [CGPoint(x: 210, y: 116), CGPoint(x: 84, y: 158), CGPoint(x: 246, y: 176)]

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.addSublayer(ghost.layer)
    ghost.show()
  }

  override func layout() {
    super.layout()
    without { ghost.layer.frame = bounds }
    if tour == nil { ghost.place(at: local(Self.stops[0])) }
  }

  func set(_ pointer: ScreenPicture.Pointer, reduceMotion: Bool) {
    guard pointer != self.pointer || reduceMotion != self.reduceMotion else { return }
    self.pointer = pointer
    self.reduceMotion = reduceMotion
    restart()
  }

  override func seenChanged(_ seen: Bool) { restart() }

  private func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: bounds.height - point.y) }

  private func restart() {
    tour?.cancel()
    tour = nil
    guard isSeen, !reduceMotion, case .travelling(let scale, let rest) = pointer else {
      if bounds.height > 0 { ghost.place(at: local(Self.stops[0])) }
      return
    }
    tour = Task { [weak self] in
      var stop = 0
      while !Task.isCancelled {
        try? await Task.sleep(for: rest)
        guard !Task.isCancelled, let self else { return }
        stop = (stop + 1) % Self.stops.count
        let travel = self.ghost.move(to: self.local(Self.stops[stop]), reduceMotion: false, scale: scale)
        try? await Task.sleep(for: .seconds(travel))
        guard !Task.isCancelled else { return }
        self.ghost.click(reduceMotion: false)
      }
    }
  }
}

/// The confirm row as a card: the step, and either the two keys it waits for or a tick because it went ahead. It
/// answers nothing.
public struct ConfirmPicture: View {
  let step: String
  let button: String
  let asks: Bool
  let colour: OrbColour
  @Environment(\.colorScheme) private var scheme

  public init(step: String, button: String, asks: Bool, colour: OrbColour) {
    (self.step, self.button, self.asks, self.colour) = (step, button, asks, colour)
  }

  public var body: some View {
    let theme = Theme.of(dark: scheme == .dark).tinted(colour)
    VStack(alignment: .leading, spacing: 14) {
      Text(asks ? step + "?" : step)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(theme.ink.color)
        .fixedSize(horizontal: false, vertical: true)
      if asks {
        HStack(spacing: 8) {
          KeyCap(key: .returnKey, title: button, theme: theme) {}
          KeyCap(key: .escape, title: "Cancel", theme: theme) {}
        }
      } else {
        Label("Done", systemImage: "checkmark")
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(theme.job(.done).color)
          .frame(height: 24)
      }
    }
    .padding(18)
    .frame(width: 310, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.window.color)
        .shadow(color: .black.opacity(0.28), radius: 24, y: 14)
    )
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
