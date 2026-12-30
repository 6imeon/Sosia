import AppKit

/// Sosia presents (plan 111).
extension Overlay {
  /// The screen it presents on: the one a Quartz place is on, else the one Sosia is on.
  private func presentScreen(_ place: CGRect?) -> NSScreen? {
    let place = place.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: primaryHeight) }
    return place.flatMap { place in NSScreen.screens.first { $0.frame.contains(CGPoint(x: place.midX, y: place.midY)) }
    }
      ?? activeScreen ?? NSScreen.screens.first
  }

  /// Shows a scene, on the screen it began on, or the window's own. The rest of that screen is dark. Nil takes it away.
  /// `name`: which product the window is, over it, when there is more than one.
  public func present(_ scene: PresentScene?, name: String? = nil) {
    guard var scene else {
      presentPanel?.orderOut(nil)
      presentPanel = nil
      return
    }
    var window: CGRect?
    if case .window(let frame) = scene { window = frame }
    guard let screen = window == nil ? presentPanel?.screen ?? presentScreen(nil) : presentScreen(window) else {
      return
    }
    let corner = CGPoint(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY)
    if let window { scene = .window(window.offsetBy(dx: -corner.x, dy: -corner.y)) }
    if let panel = presentPanel, panel.frame == screen.frame {
      panel.model.scene = scene
      if panel.model.name != name { panel.model.name = name }
      return
    }
    let model = PresentModel(scene, size: screen.frame.size, motion: !self.model.display.reduceMotion)
    model.name = name
    let panel = PresentPanel(model, on: screen.frame)
    // The new one covers before the old one goes.
    panel.orderFrontRegardless()
    presentPanel?.orderOut(nil)
    presentPanel = panel
  }

  /// A diagram is what the room sees now.
  public var showsBoard: Bool { if case .board? = presentPanel?.model.scene { true } else { false } }

  /// Lights a part of the window (Quartz), or of the slide, from 0 to 1; nil lights all.
  public func light(_ place: CGRect?, isShare: Bool = false) {
    guard let panel = presentPanel else { return }
    guard var place else { return panel.model.lit = nil }
    if isShare {
      let whole: CGRect
      switch panel.model.scene {
      case .slide(let image):
        whole = PresentModel.fitted(CGSize(width: image.width, height: image.height), in: panel.model.size)
      case .window(let frame?): whole = frame
      default: return panel.model.lit = nil
      }
      place = CGRect(
        x: whole.minX + place.minX * whole.width, y: whole.minY + place.minY * whole.height,
        width: place.width * whole.width, height: place.height * whole.height)
    } else {
      place = place.offsetBy(dx: -panel.frame.minX, dy: panel.frame.maxY - primaryHeight)
    }
    panel.model.lit = place.insetBy(dx: -8, dy: -8)
  }

  /// The presenter's buttons, on another screen than the room's when there is one. Nil takes them away.
  public func presentBar(_ state: PresentState?, act: @escaping (PresentDeed) -> Void = { _ in }) {
    guard let state else {
      presentBar?.orderOut(nil)
      presentBar = nil
      if widgets.isEmpty, !isAwake { stopWatchingPointer() }
      return
    }
    if let bar = presentBar {
      if bar.model.state != state { bar.model.state = state }
      return
    }
    let shown = presentPanel?.frame
    let screen = NSScreen.screens.first { $0.frame != shown } ?? NSScreen.screens.first
    guard let screen else { return }
    let bar = PresentBar(state, on: screen.visibleFrame, act: act)
    presentBar = bar
    bar.orderFrontRegardless()
    watchPointer()
  }

  /// Where the screen is that it presents on, in pixels, for pictures as sharp as it can show.
  public var presentPixels: CGSize {
    guard let screen = presentPanel?.screen ?? presentScreen(nil) else { return CGSize(width: 2_560, height: 1_440) }
    return CGSize(
      width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)
  }
}
