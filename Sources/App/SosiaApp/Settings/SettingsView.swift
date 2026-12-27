import AppKit
import Overlay
import SwiftUI

/// The settings window (plan 46, docs/design/settings.html, idea B): what the choices do on the left, the choices on
/// the right.
struct SettingsView: View {
  @Bindable var model: SettingsModel
  let art: OrbArt
  @Environment(\.colorScheme) private var scheme

  /// Small enough for any Mac's screen; the settings scroll.
  static let least = CGSize(width: 860, height: 480)
  static let ideal = CGSize(width: 980, height: 660)
  private static let previewWidth: CGFloat = 392

  var body: some View {
    let look = WindowLook(model.orbColour, dark: scheme == .dark)
    HStack(spacing: 0) {
      PreviewPanel(model: model, art: art, look: look).frame(width: Self.previewWidth)
      VStack(spacing: 0) {
        SettingsTabs(model: model, look: look)
        Hairline(look: look)
        ScrollViewReader { scroll in
          ScrollView {
            SettingsPane(model: model, art: art, look: look)
              .padding(20)
              .frame(maxWidth: 680)
              .frame(maxWidth: .infinity)
          }
          // A new tab starts at its top.
          .id(model.place)
          .environment(\.ringedSpot, model.ringed)
          .task(id: model.ringed) {
            guard model.ringed != nil else { return }
            // Once the tab is laid out: before that there is nowhere to go.
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeInOut(duration: 0.35)) { scroll.scrollTo(SpotRing.anchor, anchor: .center) }
          }
        }
        if let message = model.message { note(message, look) }
      }
      .background(look.window)
    }
    .foregroundStyle(look.ink)
    .tint(look.fill)
    .ignoresSafeArea()
    .frame(
      minWidth: Self.least.width, maxWidth: .infinity, minHeight: Self.least.height, maxHeight: .infinity
    )
    .background {
      // Esc stops a sample. Asleep, Sosia's own stop keys are off.
      if model.sample.playing != nil {
        Button("Stop") { model.sample.stop() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
      }
    }
    .task { await art.load() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      model.refresh()
    }
  }

  /// What the last button did, or why it couldn't.
  private func note(_ message: String, _ look: WindowLook) -> some View {
    Text(message)
      .font(.system(size: 12.5))
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 22)
      .padding(.vertical, 12)
      .background(look.card)
      .overlay(alignment: .top) { Hairline(look: look) }
  }
}

/// The tabs across the top: a picture and a word each.
private struct SettingsTabs: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    HStack(spacing: 2) {
      ForEach(SettingsPlace.allCases) { place in
        SettingsTab(place: place, chosen: model.place == place, needsOwner: needsOwner(place), look: look) {
          model.place = place
        }
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Settings tabs")
  }

  private func needsOwner(_ place: SettingsPlace) -> Bool {
    // Not during the welcome, when nothing has been asked for yet.
    place == .mac && !model.welcome
      && (!model.missingPermissions.isEmpty || model.loginState == .needsApproval || model.needsSetup)
  }
}

private struct SettingsTab: View {
  let place: SettingsPlace
  let chosen: Bool
  let needsOwner: Bool
  let look: WindowLook
  let choose: () -> Void
  // `@State` spelt out: in the macOS 27 SDK it is a macro whose plugin ships only with Xcode, and Sosia must
  // build with the Command Line Tools alone.
  private var _hovering = State(initialValue: false)
  private var hovering: Bool {
    get { _hovering.wrappedValue }
    nonmutating set { _hovering.wrappedValue = newValue }
  }

  var body: some View {
    Button(action: choose) {
      VStack(spacing: 5) {
        Image(systemName: place.symbol)
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(chosen ? look.accent : look.ink2)
          .frame(height: 21)
          .overlay(alignment: .topTrailing) {
            if needsOwner { Circle().fill(look.warning).frame(width: 7, height: 7).offset(x: 6, y: -1) }
          }
        Text(place.title)
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(chosen ? look.ink : look.ink2)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 7)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(chosen ? look.chosen : hovering ? look.hover : .clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel(needsOwner ? "\(place.title), needs you" : place.title)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}
