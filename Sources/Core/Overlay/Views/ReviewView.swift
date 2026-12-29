import SwiftUI

/// The finished review, one thing at a time (plan 106, docs/design/review.html): the page as it was, dimmed but for what the
/// owner pointed at, with a note beside it and the numbers below.
struct ReviewView: View {
  let model: ReviewModel

  private static let glide = Animation.timingCurve(0.3, 0.8, 0.3, 1, duration: 0.42)

  var body: some View {
    let place = model.layout
    ZStack(alignment: .topLeading) {
      RGBA(0x0C0F18).color.opacity(model.sheet.compared == nil ? 0.6 : 0.82)
      if let compared = model.sheet.compared, let item = model.item {
        beforeAndAfter(item, compared)
      } else {
        if let item = model.item {
          picture(item, place)
          note(item).offset(x: place.card.x, y: place.card.y)
            .id(item.id).transition(.opacity)
        }
        dock(place).frame(width: max(place.picture.width, 560), alignment: .leading)
          .offset(x: max(24, min(place.picture.minX, model.screen.width - 584)), y: place.dockY)
      }
    }
    .frame(width: model.screen.width, height: model.screen.height, alignment: .topLeading)
    .animation(model.motion ? Self.glide : nil, value: model.open)
    .foregroundStyle(Theme.night.ink.color)
    .font(.system(size: 13))
  }

  // MARK: - The page

  @ViewBuilder private func picture(_ item: ReviewSheet.Item, _ place: ReviewLayout) -> some View {
    let corner = RoundedRectangle(cornerRadius: 12, style: .continuous)
    ZStack(alignment: .topLeading) {
      Group {
        if let image = model.pictures[item.id] {
          Image(nsImage: image).resizable().interpolation(.high)
        } else {
          Theme.night.window.color.overlay(Text(item.place).foregroundStyle(Theme.night.ink2.color).padding(40))
        }
      }
      .frame(width: place.picture.width, height: place.picture.height)
      let lit = place.lit?.offsetBy(dx: -place.picture.minX, dy: -place.picture.minY)
      // Nothing was pointed at: the page is what was meant.
      Hole(hole: lit ?? .zero).fill(
        RGBA(0x0C0F18).color.opacity(lit == nil ? 0.15 : 0.62), style: FillStyle(eoFill: true))
      if let lit {
        RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ReviewFrame.ink.color, lineWidth: 2.5)
          .frame(width: lit.width, height: lit.height).offset(x: lit.minX, y: lit.minY)
        number(item.id, size: 30, isOn: true).offset(x: lit.maxX - 15, y: lit.minY - 15)
      }
    }
    .frame(width: place.picture.width, height: place.picture.height, alignment: .topLeading)
    .clipShape(corner)
    .shadow(color: .black.opacity(0.45), radius: 30, y: 24)
    .offset(x: place.picture.minX, y: place.picture.minY)
    .opacity(item.isDropped ? 0.6 : 1)
    .accessibilityElement().accessibilityLabel(item.place)
  }

  private func number(_ id: Int, size: CGFloat, isOn: Bool, seen: Bool = true) -> some View {
    Text("\(id)").font(.system(size: 14, weight: .bold)).monospacedDigit()
      .foregroundStyle(isOn ? ReviewFrame.onInk.color : seen ? ReviewFrame.ink.color : Theme.night.ink.color)
      .frame(minWidth: size, minHeight: size)
      .background(isOn ? ReviewFrame.ink.color : Theme.night.window.color, in: Capsule())
  }

  // MARK: - Before and after (plan 107)

  @ViewBuilder private func beforeAndAfter(_ item: ReviewSheet.Item, _ compared: ReviewSheet.Compared)
    -> some View
  {
    let isSame = compared.isSame
    let (before, after) = model.pair
    one("Before", model.pictures[item.id], item, before, box: item.box)
    one("After", model.after, item, after, box: compared.isResized ? nil : item.box)
    VStack(spacing: 4) {
      Text(item.title).font(.system(size: 18, weight: .bold)).lineLimit(2)
      Text(isSame ? "No difference to be seen here." : item.said.last.map { "“\($0)”" } ?? "").lineLimit(2)
        .foregroundStyle(isSame ? ReviewFrame.ink.color : Theme.night.ink2.color)
      HStack(spacing: 10) {
        Button("Not yet") { model.act(.settle(item.id, isGood: false)) }
        Button("Good") { model.act(.settle(item.id, isGood: true)) }
      }
      .buttonStyle(DockKey()).padding(.top, 10)
    }
    .multilineTextAlignment(.center).frame(width: 560)
    .offset(x: model.screen.width / 2 - 280, y: min(before.maxY + 18, model.screen.height - 124))
  }

  @ViewBuilder private func one(
    _ name: String, _ image: NSImage?, _ item: ReviewSheet.Item, _ place: CGRect, box: CGRect?
  ) -> some View {
    ZStack(alignment: .topLeading) {
      if let image {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
      } else {
        Theme.night.window.color
      }
      if let box {
        RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(ReviewFrame.ink.color, lineWidth: 2)
          .frame(width: box.width * place.width + 10, height: box.height * place.height + 10)
          .offset(x: box.minX * place.width - 5, y: box.minY * place.height - 5)
      }
    }
    .frame(width: place.width, height: place.height).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .offset(x: place.minX, y: place.minY)
    .accessibilityElement().accessibilityLabel("\(name): \(item.place)")
    Text(name).fontWeight(.semibold).offset(x: place.minX + 2, y: place.minY - 24)
  }

  // MARK: - The note

  private func note(_ item: ReviewSheet.Item) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      title(item)
      ViewThatFits(in: .vertical) {
        said(item)
        ScrollView { said(item) }
      }
      .frame(maxHeight: 96, alignment: .top).fixedSize(horizontal: false, vertical: true)
      .foregroundStyle(Theme.night.ink2.color).padding(.top, 4)
      if let called = item.called {
        Text(called).fontWeight(.semibold).padding(.top, 12)
      }
      if let could = item.couldBe {
        Text(could).padding(.top, item.called == nil ? 12 : 0).fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 16) {
        if item.isDropped {
          Button("Put back") { model.act(.putBack(item.id)) }
        } else {
          Button("Drop") { model.act(.drop(item.id)) }
          if model.sheet.items.count > 1 {
            Button(model.isJoining ? "Click the number it belongs with" : "Join with another") {
              model.isJoining.toggle()
            }
          }
        }
      }
      .buttonStyle(QuietKey()).padding(.top, 14)
    }
    .padding(16).frame(width: ReviewLayout.card, alignment: .leading)
    .background(Theme.night.window.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.night.glassLine.color, lineWidth: 0.5)
    )
    .shadow(color: .black.opacity(0.5), radius: 22, y: 16)
  }

  private func said(_ item: ReviewSheet.Item) -> some View {
    Text(item.said.map { "“\($0)”" }.joined(separator: "\n")).fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func title(_ item: ReviewSheet.Item) -> some View {
    let font = Font.system(size: 18, weight: .bold)
    if model.draft != nil {
      TitleField(text: Binding(get: { model.draft ?? "" }, set: { model.draft = $0 }), font: font) { model.keepTitle() }
    } else {
      Button {
        model.draft = item.title
      } label: {
        Text(item.title).font(font).strikethrough(item.isDropped).multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain).disabled(item.isDropped).help("Click to change it")
      .accessibilityHint("Changes the title")
    }
  }

  // MARK: - The numbers

  private func dock(_ place: ReviewLayout) -> some View {
    HStack(spacing: 10) {
      // As many as there are: more than fit are reached by scrolling.
      ViewThatFits(in: .horizontal) {
        numbers
        ScrollView(.horizontal) { numbers }.scrollIndicators(.never)
      }
      Spacer(minLength: 12)
      Button(model.asksToThrow ? "Move to Bin?" : "Delete") {
        if model.asksToThrow { model.act(.throwAway) } else { model.asksToThrow = true }
      }
      Button("Show in Finder") { model.act(.finder) }
      Button("Done") {
        model.keepTitle()
        model.act(.close)
      }
      if let send = model.sheet.send {
        Button(send) {
          model.keepTitle()
          model.act(.send)
        }
        .buttonStyle(DockKey(isMain: true))
      }
    }
    .buttonStyle(DockKey()).frame(height: ReviewLayout.dock)
  }

  private var numbers: some View {
    HStack(spacing: 8) {
      ForEach(model.sheet.items) { item in
        Button {
          model.go(to: item.id)
        } label: {
          number(item.id, size: 30, isOn: item.id == model.open, seen: model.seen.contains(item.id))
            .opacity(item.isDropped ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.id), \(item.title)" + (item.isDropped ? ", dropped" : ""))
      }
    }
  }
}

/// Dark all over but for a rounded hole, which glides.
nonisolated private struct Hole: Shape {
  var hole: CGRect
  var animatableData: CGRect.AnimatableData {
    get { hole.animatableData }
    set { hole.animatableData = newValue }
  }

  func path(in rect: CGRect) -> Path {
    var path = Path(rect)
    if !hole.isEmpty { path.addRoundedRect(in: hole, cornerSize: CGSize(width: 10, height: 10), style: .continuous) }
    return path
  }
}

private struct TitleField: View {
  @Binding var text: String
  let font: Font
  let done: () -> Void
  @FocusState private var isFocused: Bool

  var body: some View {
    TextField("Title", text: $text, axis: .vertical).textFieldStyle(.plain).font(font).focused($isFocused)
      .padding(4).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5)).padding(-4)
      .onSubmit(done).onAppear { isFocused = true }
  }
}

private struct QuietKey: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.foregroundStyle(Theme.night.ink2.color.opacity(configuration.isPressed ? 0.6 : 1))
      .contentShape(Rectangle())
  }
}

private struct DockKey: ButtonStyle {
  var isMain = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize()
      .padding(.horizontal, 12).frame(height: 32)
      .foregroundStyle(isMain ? ReviewFrame.onInk.color : Theme.night.ink.color)
      .background(
        isMain ? ReviewFrame.ink.color : Theme.night.window.color,
        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(
          Theme.night.glassLine.color, lineWidth: 0.5)
      )
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}
