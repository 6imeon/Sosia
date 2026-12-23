import AppKit
import QuartzCore
import SwiftUI

/// The island under the notch, in the Edge look (docs/research/edge-look.md §1.3): Spark's orb, the state and
/// timer, the words, Mute and Stop, and the ask row while a step waits for Return.
struct IslandView: View {
  let model: IslandModel
  let orb: OrbSurface
  let wave: SoundWave
  let pillLight: PillLight

  /// Room round the island inside its panel, for the orb's halo and the shadow.
  static let margin = NSEdgeInsets(top: 10, left: 36, bottom: 40, right: 36)

  var body: some View {
    let motion = !model.display.reduceMotion
    // The mockup's curves: opacity eases out over 300 ms, the scale and lift take the 520 ms drawer, from the
    // centre. With Reduce Motion the island only fades. The animation nearest a modifier wins, so opacity's comes
    // first.
    ZStack(alignment: .top) {
      VStack(spacing: Tokens.Island.cardGap) {
        island
          .frame(width: model.width)
          .animation(Curves.drawer(Tokens.Time.drawer), value: model.width)
        if let card = model.card, let size = model.cardSize {
          // Drops in from under the island as it fades in; with Reduce Motion it only fades.
          cardView(card, size: size)
            .transition(
              .opacity.combined(with: .offset(y: motion ? -6 : 0)).animation(Curves.easeOut(Tokens.Time.captionFade)))
        }
      }
      .animation(Curves.drawer(Tokens.Time.captionOpen), value: model.card)
      if !model.jobs.isEmpty { jobsLayer(motion: motion) }
    }
    .opacity(model.shown ? 1 : 0)
    .animation(Curves.easeOut(Tokens.Time.fade), value: model.shown)
    .scaleEffect(model.shown || !motion ? 1 : Tokens.Island.hiddenScale)
    .offset(y: model.shown || !motion ? 0 : -Tokens.Island.hiddenLift)
    .animation(Curves.drawer(Tokens.Time.drawer), value: model.shown)
    .animation(Curves.drawer(Tokens.Time.captionOpen), value: model.caption != nil)
    .animation(Curves.drawer(Tokens.Time.captionOpen), value: model.ask != nil)
    .padding(.top, Self.margin.top)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, model.theme.isNight ? .dark : .light)
  }

  private var wide: Bool { model.wide }

  /// The task icons either side of the island, and the open task's card under its icon (plan 29). Placed from the
  /// group's top middle, so the island stays where it is.
  private func jobsLayer(motion: Bool) -> some View {
    let layout = model.jobLayout
    let size = model.groupSize
    return ZStack(alignment: .top) {
      ForEach(model.jobs) { job in
        if let spot = layout.spots.first(where: { $0.id == job.id }) {
          JobIconView(
            job: job, size: layout.size, icon: job.bundleID.flatMap { model.jobIcons[$0] }, theme: theme,
            motion: motion, open: model.openJob == job.id
          ) { model.onJobIcon(job.id) }
          .offset(x: spot.centre.x, y: spot.centre.y - layout.outer / 2)
          .transition(.scale(scale: motion ? 0.01 : 1).combined(with: .opacity))
        }
      }
      if let open = model.openJob, let job = model.jobs.first(where: { $0.id == open }), let card = layout.card,
        let spot = layout.spots.first(where: { $0.id == open })
      {
        JobCardView(
          job: job, theme: theme, glass: AnyView(glass(radius: Tokens.Job.cardRadius)),
          caretX: spot.centre.x - card.minX, close: model.onJobClose
        ) { model.onJobAction(open, $0) }
        .frame(width: card.width, height: card.height, alignment: .top)
        .offset(x: card.midX, y: card.minY)
        .transition(.opacity.combined(with: .offset(y: motion ? -6 : 0)))
      }
    }
    .frame(width: size.width, height: size.height, alignment: .top)
    .animation(Curves.easeOut(Tokens.Job.leaveFade), value: model.jobs)
    .animation(Curves.easeOut(Tokens.Time.captionFade), value: model.openJob)
    .animation(Curves.drawer(Tokens.Time.drawer), value: model.width)
  }
  private var theme: Theme { model.theme }

  private var island: some View {
    let pill = model.showsPill
    let padding = Tokens.Island.padding
    return VStack(alignment: pill ? .center : .leading, spacing: 0) {
      row
      if let ask = model.ask { askRow(ask).transition(.opacity) }
    }
    .padding(
      EdgeInsets(
        top: padding.top, leading: pill ? 0 : padding.left, bottom: pill ? 0 : padding.bottom,
        trailing: pill ? 0 : padding.right)
    )
    .background {
      if !pill { glass }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Sosia")
  }

  /// The row, or with the pill (plan 24) a column: the same children in another layout, so the orb's Metal view
  /// keeps its place in the view tree as the island changes shape.
  private var row: some View {
    let layout =
      model.showsPill
      ? AnyLayout(VStackLayout(spacing: Tokens.Pill.gap)) : AnyLayout(HStackLayout(spacing: Tokens.Island.gap))
    return layout {
      // The orb's drawable is wider than its cell and spills over the glass: not clipped.
      Color.clear
        .frame(width: Tokens.Island.orbCell, height: Tokens.Island.orbCell)
        .overlay {
          OwnedView(view: orb).frame(width: Tokens.Island.orbDrawable, height: Tokens.Island.orbDrawable)
        }
        .frame(width: Tokens.Island.orbColumn, height: model.showsPill ? Tokens.Island.orbCell : nil)
        // Dozing, a click on the orb wakes Sosia (plan 37); the overlay checks it is the owner's own.
        .contentShape(Rectangle())
        .onTapGesture { model.onOrb() }
        .accessibilityHidden(true)
      // Quiet (plan 22), the row is only the orb and the buttons: the orb's motion says what Sosia is doing, and
      // VoiceOver still hears each change. No spacer: the stack's gap would count twice around it.
      if !model.compact {
        VStack(alignment: .leading, spacing: 1) {
          stateLine
          if let caption = model.caption {
            // The row opens over 420 ms; the words fade in over 260 ms.
            captionText(caption).transition(.opacity.animation(Curves.easeOut(Tokens.Time.captionFade)))
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if model.showsPill { pillView } else { buttons }
    }
    .frame(minHeight: model.showsPill ? nil : Tokens.Island.rowHeight)
  }

  /// The sound wave, the status, Mute and Stop in a small dark pill (plan 24, mockup F2; plan 56, "Lit edge").
  private var pillView: some View {
    let pill = Tokens.Pill.self
    return HStack(spacing: pill.spacing) {
      // Dozing, nothing listens, so there is no wave and nothing to mute (plan 37).
      if !model.dozing {
        OwnedView(view: wave)
          .frame(width: Tokens.Wave.width, height: Tokens.Wave.height)
          .padding(.trailing, Tokens.Wave.after - pill.spacing)
          .accessibilityHidden(true)
      }
      Text(model.status)
        // The font `IslandMetrics` measures with, so the pill fits the words.
        .font(Font(IslandMetrics.pillFont as CTFont))
        .foregroundStyle(pill.ink.color)
        .lineLimit(1)
        .fixedSize()
      if !model.dozing {
        muteButton(
          size: pill.buttonSize, icon: pill.muteIcon, ink: model.muted ? pill.muted : pill.icon, fill: nil)
      }
      stopButton(
        size: pill.buttonSize, icon: pill.stopIcon, ink: model.isBusy ? pill.ink : pill.icon,
        fill: model.isBusy ? pill.stopFill : nil)
    }
    .padding(.leading, pill.leading)
    .padding(.trailing, pill.trailing)
    .frame(height: pill.height)
    .background {
      ZStack {
        OwnedView(view: pillLight).padding(-PillLight.spread).accessibilityHidden(true)
        darkGlass(radius: pill.radius)
      }
    }
  }

  /// The pill's and the notice card's back: solid, as a note's is.
  private func darkGlass(radius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let contrast = model.display.increaseContrast
    return shape.fill(Tokens.Pill.fill.color)
      .overlay {
        shape.strokeBorder(
          contrast ? Tokens.Pill.ink.opacity(0.5).color : Tokens.Pill.line.color, lineWidth: contrast ? 1 : 0.5)
      }
      .shadow(color: RGBA(0x000000, alpha: 0.3).color, radius: 7, x: 0, y: 6)
  }

  private var stateLine: some View {
    let small = model.caption != nil
    return HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(IslandMetrics.fit(model.label, in: Tokens.Island.wideWidth))
        .font(.system(size: small ? 11.5 : 13, weight: .semibold))
        .foregroundStyle(small ? theme.ink2.color : theme.ink.color)
        .lineLimit(1)
        .truncationMode(.tail)
      Text(IslandMetrics.timer(model.elapsed))
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(theme.ink3.color)
        .accessibilityHidden(true)
    }
  }

  private func captionText(_ caption: Caption) -> some View {
    let runs = IslandMetrics.runs(caption)
    var text = AttributedString()
    if let prefix = runs.prefix {
      var you = AttributedString(prefix + "  ")
      you.font = .system(size: 13.5, weight: .semibold)
      you.foregroundColor = theme.ink.opacity(0.62).color
      text += you
    }
    var settled = AttributedString(runs.settled)
    settled.foregroundColor = theme.ink.color
    text += settled
    if !runs.provisional.isEmpty {
      var tail = AttributedString((runs.settled.isEmpty ? "" : " ") + runs.provisional)
      tail.foregroundColor = theme.ink.opacity(0.5).color
      text += tail
    }
    // The newest words matter most: a long caption keeps its last two lines.
    return Text(text)
      .font(.system(size: 13.5))
      .lineSpacing(13.5 * 0.35)
      .lineLimit(2)
      .truncationMode(.head)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var buttons: some View {
    HStack(spacing: Tokens.Island.buttonGap) {
      muteButton(
        size: Tokens.Island.buttonSize, icon: 14, ink: theme.ink, fill: theme.ink.opacity(model.muted ? 0.2 : 0.09))
      stopButton(size: Tokens.Island.buttonSize, icon: 12, ink: theme.window, fill: theme.ink)
    }
  }

  private func muteButton(size: CGFloat, icon: CGFloat, ink: RGBA, fill: RGBA?) -> some View {
    Button(action: model.onMute) {
      Image(systemName: model.muted ? "mic.slash" : "mic")
        .font(.system(size: icon, weight: .medium))
        .foregroundStyle(ink.color)
        .frame(width: size, height: size)
        .background(Circle().fill(fill?.color ?? .clear))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(model.muted ? "Unmute microphone" : "Mute microphone")
  }

  /// A stop icon, the size of Mute (plan 11: the words didn't fit their pill).
  private func stopButton(size: CGFloat, icon: CGFloat, ink: RGBA, fill: RGBA?) -> some View {
    Button(action: model.onStop) {
      Image(systemName: "stop.fill")
        .font(.system(size: icon, weight: .semibold))
        .foregroundStyle(ink.color)
        .frame(width: size, height: size)
        .background(Circle().fill(fill?.color ?? .clear))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help("Stop (Esc twice)")
    .accessibilityLabel("Stop")
    .accessibilityHint("Esc twice")
  }

  private func askRow(_ ask: ConfirmCard) -> some View {
    HStack(spacing: 8) {
      Text(ask.summary)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(theme.ink.color)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
      KeyCap(key: .returnKey, title: ask.button, theme: theme) { model.onAnswer(true) }
      KeyCap(key: .escape, title: "Cancel", theme: theme) { model.onAnswer(false) }
    }
    .padding(EdgeInsets(top: 8, leading: 9, bottom: 6, trailing: 6))
    .frame(height: Tokens.Island.askHeight)
  }

  /// The card under the quiet island: a notice, with a badge when it asks something (plan 22).
  private func cardView(_ card: Caption, size: CGSize) -> some View {
    HStack(alignment: .top, spacing: Tokens.Card.badgeGap) {
      if card.isQuestion {
        Text("?")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(theme.onBody.color)
          .frame(width: Tokens.Card.badge, height: Tokens.Card.badge)
          .background(Circle().fill(theme.body.color))
          .accessibilityHidden(true)
      }
      Text(card.text)
        .font(.system(size: Tokens.Card.fontSize, weight: .medium))
        .foregroundStyle(Tokens.Pill.ink.color)
        .lineSpacing(Tokens.Card.lineSpacing)
        .lineLimit(Tokens.Card.maxLines)
        .truncationMode(.tail)
        .frame(width: IslandMetrics.cardTextWidth(card.text, question: card.isQuestion), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, Tokens.Card.padding.width)
    .padding(.vertical, Tokens.Card.padding.height)
    .frame(width: size.width, alignment: .leading)
    .background(darkGlass(radius: Tokens.Card.radius))
    .accessibilityElement(children: .combine)
    .accessibilityLabel(card.isQuestion ? "Sosia asks: \(card.text)" : card.text)
  }

  private var glass: some View { glass(radius: IslandMetrics.corner(wide: wide)) }

  private func glass(radius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let solid = model.display.reduceTransparency || model.display.increaseContrast
    return ZStack {
      if !solid { GlassEffect().clipShape(shape) }
      shape.fill(solid ? theme.window.color : theme.glass.color)
      if model.display.increaseContrast {
        shape.strokeBorder(theme.ink.opacity(0.3).color, lineWidth: 1)
      } else {
        shape.strokeBorder(theme.glassLine.color, lineWidth: 0.5)
      }
    }
    .compositingGroup()
    .shadow(color: theme.shadow.color, radius: 20, x: 0, y: 10)
  }
}

/// A key the confirm offers: `↩ Send` (filled with the orb's body) or `esc Cancel`.
struct KeyCap: View {
  /// The key that answers, as the cap shows it and VoiceOver says it. Return is the action, Esc cancels.
  enum Key {
    case returnKey, escape

    var glyph: String { self == .returnKey ? "↩" : "esc" }
    var spoken: String { self == .returnKey ? "Return" : "Escape" }
  }

  let key: Key
  let title: String
  let theme: Theme
  private var glyph: String { key.glyph }
  private var primary: Bool { key == .returnKey }
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Text(glyph).font(.system(size: 12, weight: .medium)).opacity(0.6)
        Text(title).font(.system(size: 12, weight: .semibold))
      }
      .foregroundStyle(primary ? theme.onBody.color : theme.ink.color)
      .padding(.horizontal, 9)
      .frame(height: 24)
      .background(
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(primary ? theme.body.color : theme.ink.opacity(0.13).color)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(title) (\(key.spoken))")
  }
}

/// The frosted glass behind the island: a behind-window blur that stays active, since the panel is never key and
/// an inactive effect view draws flat grey.
struct GlassEffect: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.blendingMode = .behindWindow
    view.state = .active
    view.material = .popover
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The orb's Metal layer, owned by the overlay (which draws it each frame) and shown in the island.
final class OrbSurface: NSView {
  let metal = CAMetalLayer()

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = false
    metal.frame = bounds
    metal.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    layer?.addSublayer(metal)
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("not used") }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    without {
      metal.bounds = bounds
      metal.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }
    updateDrawableSize()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    updateDrawableSize()
  }

  private func updateDrawableSize() {
    let scale = window?.backingScaleFactor ?? 2
    metal.contentsScale = scale
    metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
  }
}

/// A view the overlay owns and moves each frame, shown in the island.
struct OwnedView<Owned: NSView>: NSViewRepresentable {
  let view: Owned

  func makeNSView(context: Context) -> Owned { view }
  func updateNSView(_ view: Owned, context: Context) {}
}

/// Lets the first click on the non-activating island act straight away.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
