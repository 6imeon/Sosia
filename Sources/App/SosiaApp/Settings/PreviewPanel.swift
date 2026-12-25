import Overlay
import Safety
import SwiftUI

/// The left side: a picture of what the settings on show do, and a line that says it (plan 46).
struct PreviewPanel: View {
  let model: SettingsModel
  let art: OrbArt
  let look: WindowLook

  var body: some View {
    let words = PreviewWords(model)
    VStack(spacing: 0) {
      picture
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(words.title).font(.system(size: 16.5, weight: .semibold))
        if !words.detail.isEmpty {
          Text(words.detail).font(.system(size: 13)).opacity(WindowLook.panelDetailOpacity)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      // Room for two lines and two, so the picture stays put as the words change.
      .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
      .padding(.horizontal, 28)
      .padding(.bottom, 26)
      .accessibilityElement(children: .combine)
    }
    .padding(.top, 40)
    .foregroundStyle(.white)
    .background {
      LinearGradient(
        colors: [look.panelTop, look.panelBottom], startPoint: UnitPoint(x: 0.35, y: 0),
        endPoint: UnitPoint(x: 0.65, y: 1)
      )
      .animation(.easeOut(duration: 0.35), value: look)
    }
    // The panel is the window's handle, as it has no title bar.
    .contentShape(Rectangle())
    .gesture(WindowDragGesture())
  }

  @ViewBuilder private var picture: some View {
    switch model.place {
    case .voice: voice
    case .look: screen(.still)
    case .widgets: WidgetPreview(kind: model.shownWidget)
    case .approvals:
      let example = ApprovalExample(model.shownKind)
      ConfirmPicture(
        step: example.step, button: example.button, asks: model.approvals[model.shownKind] == .alwaysAsk,
        colour: model.orbColour)
    case .working: screen(.travelling(scale: model.pace.pointerScale, rest: rest))
    case .model: brain
    case .guides: guides
    case .mac: keys
    }
  }

  private func screen(_ pointer: ScreenPicture.Pointer) -> some View {
    ScreenPicture(art, colour: model.orbColour, pointer: pointer)
  }

  /// How long the pointer stays at each place. Only the look of the preview: the real wait is for the screen to
  /// settle, which is shorter at a faster pace too.
  private var rest: Duration {
    switch model.pace {
    case .steady: .milliseconds(1_100)
    case .quick: .milliseconds(700)
    case .fastest: .milliseconds(450)
    }
  }

  private var voice: some View {
    let sample = model.sample
    return VStack(spacing: 30) {
      LiveOrb(
        art, colour: model.orbColour, size: 200,
        phase: sample.speaking ? .speaking : sample.playing != nil ? .working : .listening
      ) { sample.level }
      VoiceBars(moving: sample.speaking) { sample.level }
    }
  }

  /// The orb joined to its model, or dim and alone when the connection isn't ready.
  private var brain: some View {
    let ready = model.rows.first { $0.id == model.connection }?.isReady != false
    return VStack(spacing: 0) {
      LiveOrb(art, colour: model.orbColour, size: 150).opacity(ready ? 1 : 0.45)
      Rectangle().fill(.white.opacity(0.5)).frame(width: 2, height: 36)
      Text(ready ? model.models.first { $0.id == model.model }?.label ?? model.model : "Not ready")
        .font(.system(size: 16, weight: .semibold))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.17)))
        .padding(.horizontal, 28)
    }
  }

  /// The newest few guides, as cards.
  private var guides: some View {
    VStack(spacing: 9) {
      ForEach(model.guideList.prefix(4), id: \.key) { guide in
        VStack(alignment: .leading, spacing: 1) {
          Text(guide.app).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).lineLimit(1)
          Text(GuideWords.date(guide.saved)).font(.system(size: 12.5)).foregroundStyle(look.ink2)
        }
        .frame(width: 236, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous).fill(look.card)
            .shadow(color: .black.opacity(0.2), radius: 12, y: 7))
      }
      if model.guideList.isEmpty {
        Image(systemName: "book").font(.system(size: 76, weight: .light)).opacity(0.85)
      }
    }
  }

  /// The wake shortcut as keys, or the orb it is woken from in the menu bar.
  @ViewBuilder private var keys: some View {
    if let caps = model.wakeCaps {
      HStack(spacing: 12) {
        ForEach(caps, id: \.self) { cap in
          Text(cap)
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(look.ink)
            .padding(.horizontal, 22)
            .frame(minWidth: 80, minHeight: 80)
            .background(
              RoundedRectangle(cornerRadius: 17, style: .continuous).fill(look.card)
                .shadow(color: .black.opacity(0.35), radius: 0, y: 6)
                .shadow(color: .black.opacity(0.22), radius: 18, y: 14))
        }
      }
    } else {
      StillOrb(art, colour: model.orbColour, size: 80)
    }
  }
}

/// Bars that move with the voice; dots while it is quiet.
private struct VoiceBars: View {
  let moving: Bool
  let level: () -> Float
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let count = 15
  private static let tallest: CGFloat = 42

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving || reduceMotion)) { context in
      HStack(spacing: 5) {
        ForEach(0..<Self.count, id: \.self) { index in
          Capsule().fill(.white).frame(width: 5, height: height(index, at: context.date))
        }
      }
      .frame(height: Self.tallest)
    }
  }

  private func height(_ index: Int, at date: Date) -> CGFloat {
    guard moving, !reduceMotion else { return 6 }
    // Speech is about 0.05 to 0.2 RMS. Each bar has its own beat, and the middle ones reach highest.
    let loud = min(1, Double(level()) * 6)
    let middle = Double(Self.count - 1) / 2
    let share = 1 - 0.55 * abs(Double(index) - middle) / middle
    let beat = 0.55 + 0.45 * sin(date.timeIntervalSinceReferenceDate * 11 + Double(index * 5 % 7))
    return 6 + (Self.tallest - 6) * loud * share * beat
  }
}
