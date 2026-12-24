import Overlay
import SwiftUI
import Widgets

/// A switch for each kind of widget (plan 57, docs/design/widgets-all.html). One that sends data says what before it
/// turns on.
struct WidgetsPane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    group(
      "Use the internet", WidgetKind.allCases.filter { $0.disclosure != nil },
      note: "None of these services gets your screen or your voice, and none is told who you are.")
    group(
      "Stay on this Mac", WidgetKind.allCases.filter { $0.disclosure == nil },
      note: "Nothing extra is sent. Your question goes to your model, as always.")
  }

  private func group(_ title: String, _ kinds: [WidgetKind], note: String) -> some View {
    SettingsGroup(look, title: title, note: note) {
      ForEach(kinds) { kind in
        VStack(spacing: 0) {
          WidgetKindRow(model: model, kind: kind, look: look)
          if model.askingWidget == kind, let disclosure = kind.disclosure {
            WidgetWarning(model: model, kind: kind, disclosure: disclosure, look: look)
          }
        }
        .background(model.shownWidget == kind ? look.hover : .clear)
        .contentShape(Rectangle())
        .onTapGesture { model.shownWidget = kind }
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
        detail: kind.disclosure.map { (isOn ? "Sends " : "Would send ") + $0.brief } ?? kind.detail,
        isOn: Binding(get: { isOn }, set: { model.switchWidget(kind, on: $0) }))
    }
  }
}

/// What a kind sends, to whom, and what else they see, with the choice under it.
private struct WidgetWarning: View {
  let model: SettingsModel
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
      HStack(spacing: 8) {
        Button("Turn on") { model.allowWidget(kind) }.buttonStyle(.borderedProminent)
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

  private func line(_ name: String, _ words: String) -> some View {
    GridRow {
      Text(name).foregroundStyle(look.ink2)
      Text(words).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.system(size: 12))
    .accessibilityElement(children: .combine)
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
        .scaleEffect(min(1, room.width / WidgetPicture.width, max(0.1, room.height / _height.wrappedValue)))
        .frame(width: space.size.width, height: space.size.height)
    }
    .id(kind)
  }
}
