import Overlay
import SwiftUI
import WidgetFacts

/// A switch for each kind of widget (plan 57, docs/design/widgets-all.html). One that sends data says what before it
/// turns on.
struct WidgetsPane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  /// What the owner asked for by voice can be any size, so it gets a place of its own.
  private var sizes: [(value: CardSize, name: String)] {
    let usual: [(value: CardSize, name: String)] = [
      (.usual, "Usual"), (.times(1.35), "Large"), (.times(1.75), "Larger"), (.times(2.25), "Largest"),
    ]
    guard !usual.contains(where: { $0.value == model.cardSize }) else { return usual }
    let words = model.cardSize.words
    return usual + [(model.cardSize, words.prefix(1).uppercased() + words.dropFirst())]
  }

  var body: some View {
    SettingsGroup(look) {
      SettingsRow(
        "Size of cards", look,
        detail: "For one card, say “make it bigger”, or “make it 60% of my screen”."
      ) {
        SettingsPicker("Size of cards", selection: $model.cardSize, choices: sizes)
      }
    }
    group(
      "Use the internet", WidgetKind.allCases.filter { $0.disclosure != nil },
      note:
        "None of these gets your screen or your voice for a widget. Only these can tell it is you: FlightAware by "
        + "your key, your model by your account when it looks up fares, and the FT if you add your myFT link.")
    group(
      "Stay on this Mac", WidgetKind.allCases.filter { $0.disclosure == nil },
      note:
        "No other service gets anything. Your question goes to your model, as always, and so does the short answer, such as "
        + "how much battery is left or how many events there are.")
  }

  private func group(_ title: String, _ kinds: [WidgetKind], note: String) -> some View {
    SettingsGroup(look, title: title, note: note) {
      ForEach(kinds) { kind in
        VStack(spacing: 0) {
          if kind == .news {
            NewsRow(model: model, look: look)
          } else {
            WidgetKindRow(model: model, kind: kind, look: look)
          }
          if model.askingWidget == kind, let disclosure = kind.disclosure {
            WidgetWarning(model: model, kind: kind, disclosure: disclosure, look: look)
          } else if kind.needsKey, model.shownWidget == kind, model.widgets.isOn(kind) {
            WidgetKeyRow(model: model, kind: kind).padding(.leading, 52).padding(.bottom, 12)
          }
        }
        .background(model.shownWidget == kind ? look.hover : .clear)
        .contentShape(Rectangle())
        .onTapGesture { model.shownWidget = kind }
      }
    }
  }
}

/// Each paper has a switch of its own, in the Connectors window (plan 114).
private struct NewsRow: View {
  let model: SettingsModel
  let look: WindowLook

  var body: some View {
    let names = model.news.inUse.map(\.name)
    HStack(spacing: 0) {
      Image(systemName: WidgetKind.news.symbol).font(.system(size: 16)).foregroundStyle(look.ink2).frame(width: 22)
        .padding(.leading, 15).accessibilityHidden(true)
      SettingsRow(
        "News", look,
        detail: names.isEmpty
          ? "Off. You choose the papers in Connectors"
          : "From " + names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
      ) {
        Button("Choose…") { model.showConnectors("News") }
      }
    }
  }
}

private struct WidgetKindRow: View {
  let model: SettingsModel
  let kind: WidgetKind
  let look: WindowLook

  var body: some View {
    let isOn = model.widgets.isOn(kind)
    HStack(spacing: 0) {
      Image(systemName: kind.symbol)
        .font(.system(size: 16))
        .foregroundStyle(look.ink2)
        .frame(width: 22)
        .padding(.leading, 15)
        .accessibilityHidden(true)
      SettingsSwitch(
        kind.title, look,
        detail: kind.disclosure.map {
          (isOn ? "Sends " : "Would send ") + $0.brief + (kind.needsKey && !isOn ? ". Needs your free key" : "")
        }
          ?? kind.detail,
        isOn: Binding(get: { isOn }, set: { model.switchWidget(kind, on: $0) }))
    }
  }
}

/// What a kind sends, to whom, and what else they see, with the choice under it.
private struct WidgetWarning: View {
  @Bindable var model: SettingsModel
  let kind: WidgetKind
  let disclosure: Disclosure
  let look: WindowLook

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(kind.title) sends data from this Mac").font(.system(size: 13, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
        line("Sent", disclosure.sent)
        line("To", disclosure.extra.map { "\(disclosure.to). \($0)" } ?? disclosure.to)
        line("They also see", disclosure.alsoSeen)
      }
      if kind.needsKey { key }
      HStack(spacing: 8) {
        Button("Turn on") { model.allowWidget(kind) }.buttonStyle(.borderedProminent)
          .disabled(kind.needsKey && model.widgetKey.isEmpty && !model.hasWidgetKey(kind))
        Button("Keep off") { model.keepWidgetOff(kind) }
      }
      .padding(.top, 2)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(look.window))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.line, lineWidth: 1))
    .padding(.horizontal, 15)
    .padding(.bottom, 14)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var key: some View {
    if model.hasWidgetKey(kind) {
      WidgetKeyRow(model: model, kind: kind)
    } else {
      SecureField("Your FlightAware key", text: $model.widgetKey)
        .modifier(SettingsFieldStyle(look: look, width: 260))
        .onSubmit { model.allowWidget(kind) }
      if let page = URL(string: "https://www.flightaware.com/commercial/aeroapi/") {
        Link("Get a key: the Personal plan is free up to $5 of questions a month", destination: page)
          .font(.system(size: 12)).underline()
      }
    }
  }

  private func line(_ name: String, _ words: String) -> some View {
    GridRow {
      Text(name).foregroundStyle(look.ink2)
      Text(words).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.system(size: 12))
    .accessibilityElement(children: .combine)
  }
}

/// A key that is saved, and the way to take it out: that turns the kind off, and another can be typed.
private struct WidgetKeyRow: View {
  let model: SettingsModel
  let kind: WidgetKind

  var body: some View {
    HStack(spacing: 8) {
      Text("Your key is in the Keychain.").font(.system(size: 12))
      Button("Remove key") { model.removeWidgetKey(kind) }.controlSize(.small)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The chosen kind's example, made smaller when the window has less room.
struct WidgetPreview: View {
  let kind: WidgetKind
  // `@State` spelt out: see `SettingsTab`.
  private var _height = State<CGFloat>(initialValue: 1)

  init(kind: WidgetKind) { self.kind = kind }

  var body: some View {
    GeometryReader { space in
      let room = CGSize(width: space.size.width - 40, height: space.size.height - 40)
      WidgetPicture(.example(kind))
        .fixedSize()
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { _height.wrappedValue = $0 }
        .shadow(color: .black.opacity(0.25), radius: 16, y: 11)
        .scaleEffect(
          min(1, room.width / WidgetPicture.width(of: .example(kind)), max(0.1, room.height / _height.wrappedValue))
        )
        .frame(width: space.size.width, height: space.size.height)
    }
    .id(kind)
  }
}
