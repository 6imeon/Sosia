import SwiftUI

/// The dark round what is presented, and the light on what is talked about (plan 111).
struct PresentView: View {
  let model: PresentModel

  static let ground = RGBA(0x0B0D13)
  private static let glide = Animation.timingCurve(0.3, 0.8, 0.3, 1, duration: 0.5)

  var body: some View {
    ZStack(alignment: .topLeading) {
      switch model.scene {
      case .title(let title, let detail):
        Self.ground.color
        words(title, detail).transition(.opacity)
      case .window(let frame):
        Hole(hole: frame ?? .zero).fill(Self.ground.color, style: FillStyle(eoFill: true))
        if let frame {
          shade(within: frame)
          if let name = model.name { tag(name, over: frame) }
        }
      case .slide(let image):
        Self.ground.color
        let place = PresentModel.fitted(CGSize(width: image.width, height: image.height), in: model.size)
        if let before = model.before { page(before).transition(.identity) }
        page(image).id(ObjectIdentifier(image)).transition(.asymmetric(insertion: .opacity, removal: .identity))
        shade(within: place)
      case .board(let board):
        Self.ground.color
        PresentBoardView(board: board, size: model.size, motion: model.motion).transition(.opacity)
      }
    }
    .frame(width: model.size.width, height: model.size.height, alignment: .topLeading)
    .animation(model.motion ? Self.glide : nil, value: model.lit)
    .animation(model.motion ? .easeInOut(duration: 0.35) : nil, value: key)
    .ignoresSafeArea()
  }

  private func page(_ image: CGImage) -> some View {
    let place = PresentModel.fitted(CGSize(width: image.width, height: image.height), in: model.size)
    return Image(decorative: image, scale: 1).resizable().interpolation(.high)
      .frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
  }

  /// What is new enough to fade: another title, slide or kind of thing. A window that moves is followed at once.
  private var key: String {
    switch model.scene {
    case .title(let title, _): "title \(title)"
    case .window: "window"
    case .slide(let image): "slide \(ObjectIdentifier(image))"
    case .board: "board"
    }
  }

  @ViewBuilder private func shade(within place: CGRect) -> some View {
    // With nothing lit the hole is the whole of it, so the light closes in from its edges.
    let hole = model.lit ?? place
    Hole(hole: hole.offsetBy(dx: -place.minX, dy: -place.minY))
      .fill(Self.ground.color.opacity(model.lit == nil ? 0 : 0.5), style: FillStyle(eoFill: true))
      .frame(width: place.width, height: place.height).clipped()
      .offset(x: place.minX, y: place.minY)
  }

  static let tagHeight: CGFloat = 34

  /// Over the page, where the browser's own tabs are covered. A window with no room there goes without.
  @ViewBuilder private func tag(_ name: String, over frame: CGRect) -> some View {
    if frame.minY >= Self.tagHeight {
      Text(name).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
        .frame(width: max(frame.width - 24, 0), height: Self.tagHeight, alignment: .leading)
        .offset(x: frame.minX + 12, y: frame.minY - Self.tagHeight)
        .id(name).transition(.opacity).animation(model.motion ? .easeInOut(duration: 0.35) : nil, value: name)
    }
  }

  private func words(_ title: String, _ detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(title).font(.system(size: min(84, model.size.width / 18), weight: .bold)).lineLimit(3)
        .foregroundStyle(.white)
      if let detail {
        Text(detail).font(.system(size: min(28, model.size.width / 52))).foregroundStyle(.white.opacity(0.66))
      }
    }
    .frame(maxWidth: model.size.width * 0.72, alignment: .leading)
    .frame(width: model.size.width, height: model.size.height, alignment: .leading)
    .offset(x: model.size.width * 0.1)
  }
}

struct PresentBarView: View {
  let model: PresentBar.Model

  var body: some View {
    VStack(spacing: 6) {
      if let note = model.state.note {
        Text(note).font(.system(size: 12)).lineLimit(2).multilineTextAlignment(.center)
          .foregroundStyle(ReviewFrame.ink.color)
          .padding(.horizontal, 12).padding(.vertical, 5)
          .background(Theme.night.window.color.opacity(0.94), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      }
      HStack(spacing: 4) {
        if !model.state.isOver {
          key("backward.end.fill", "Back to the scene before", .back)
          key(
            model.state.isPaused ? "play.fill" : "pause.fill", model.state.isPaused ? "Go on" : "Pause",
            model.state.isPaused ? .goOn : .pause)
          key("forward.end.fill", "Skip this scene", .skip)
        } else if model.state.hasClose {
          word("Closing words", .close)
        }
        VStack(spacing: 1) {
          Text(model.state.line).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.night.ink.color)
          if let hint = model.state.hint {
            Text(hint).font(.system(size: 11)).foregroundStyle(Theme.night.ink.color.opacity(0.7))
          }
        }
        .lineLimit(1).truncationMode(.tail).padding(.horizontal, 10).frame(maxWidth: 300)
        if model.state.isOver { word("End", .end) } else { key("xmark", "End the presentation", .end) }
      }
      .padding(5).background(Theme.night.window.color.opacity(0.94), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
    }
    .frame(width: PresentBar.size.width, height: PresentBar.size.height, alignment: .bottom)
    .fixedSize()
  }

  private func word(_ name: String, _ deed: PresentDeed) -> some View {
    Button {
      model.act(deed)
    } label: {
      Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.night.ink.color).fixedSize()
        .padding(.horizontal, 13).frame(height: 30).background(.white.opacity(0.13), in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  private func key(_ symbol: String, _ name: String, _ deed: PresentDeed) -> some View {
    Button {
      model.act(deed)
    } label: {
      Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.night.ink.color)
        .frame(width: 34, height: 30).contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityLabel(name).help(name)
  }
}
