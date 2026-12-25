import AppKit
import SwiftUI
import WidgetFacts

/// A card at the width of what it holds: a camera's is wider (plan 84).
struct SizedWidget: View {
  let model: WidgetModel
  let content: WidgetView

  var body: some View {
    content.frame(width: model.widget.camera == nil ? Tokens.Widget.width : Tokens.Widget.cameraWidth)
  }
}

/// A camera's picture on its card, in its own shape.
struct CameraView: View {
  let camera: WidgetCard.Camera
  let player: NSView?

  private typealias Look = Tokens.Widget

  private var height: CGFloat {
    let width = Look.cameraWidth - Look.padding.left - Look.padding.right
    // A shape from outside: never none, and never a strip.
    return min(width / max(camera.shape, 0.2), Look.cameraHeight)
  }

  var body: some View {
    ZStack {
      Color.black
      switch camera.state {
      case .live: EmptyView()
      case .still(let data):
        if let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFit() }
      case .words(let words):
        Text(words).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
          .padding(24)
      }
      // There from the start, unseen: it must be in a window to begin.
      if let player { Player(view: player).opacity(camera.state == .live ? 1 : 0) }
    }
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .overlay(alignment: .topLeading) { if camera.state == .live { badge } }
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    // Clicks go to the card, so it is dragged by its picture too.
    .allowsHitTesting(false)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
  }

  private var label: String {
    switch camera.state {
    case .live: "Live picture"
    case .still: "Still picture"
    case .words(let words): words
    }
  }

  private var badge: some View {
    HStack(spacing: 5) {
      Circle().fill(.red).frame(width: 7, height: 7)
      Text("Live").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
    }
    .padding(.horizontal, 8).padding(.vertical, 4)
    .background(Capsule().fill(.black.opacity(0.55)))
    .padding(8)
  }

  private struct Player: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ holder: NSView, context: Context) {
      guard view.superview !== holder else { return }
      holder.subviews.forEach { $0.removeFromSuperview() }
      view.frame = holder.bounds
      view.autoresizingMask = [.width, .height]
      holder.addSubview(view)
    }
  }
}
