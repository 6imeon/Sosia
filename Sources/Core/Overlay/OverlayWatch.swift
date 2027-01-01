import AppKit

/// Where the note on a video goes (plan 119): beside the video's window, never over it while there is room elsewhere.
extension Overlay {
  /// The window a card belongs beside, in Quartz. Told again as the window moves; the card moves only when it is in the way.
  public func setWidgetBeside(_ id: Int, _ window: CGRect) {
    guard let widget = widgets.first(where: { $0.id == id }) else { return }
    let window = ScreenSpace.appKit(fromAX: window, primaryHeight: primaryHeight)
    guard widget.beside != window else { return }
    widget.beside = window
    if widget.corner != nil, !widget.isMoved { refitWidget(id) }
  }

  /// The place for a card of `size` beside `window`, in AppKit points. It stays at `now` when that is clear of the window. Else
  /// right of it, left, below or above; else on another screen; else in the top right corner of the window's own.
  /// `screens` are the parts of each that windows may use, the one the video is on found among them.
  nonisolated static func spot(
    beside window: CGRect, size: CGSize, now: CGRect?, screens: [CGRect], gap: CGFloat = Tokens.Watch.gap
  ) -> CGRect {
    func overlap(_ screen: CGRect) -> CGFloat {
      let part = screen.intersection(window)
      return part.isNull ? 0 : part.width * part.height
    }
    guard let own = screens.max(by: { overlap($0) < overlap($1) }) else { return CGRect(origin: .zero, size: size) }
    if let now {
      // It grows down from its top.
      let box = CGRect(x: now.minX, y: now.maxY - size.height, width: size.width, height: size.height)
      if !box.intersects(window), screens.contains(where: { $0.contains(box) }) { return box }
    }
    let seen = window.intersection(own)
    // Level with the window's top, or as near to it as the screen lets it.
    let y = max(own.minY, min(seen.maxY, own.maxY) - size.height)
    let x = max(own.minX, min(seen.maxX, own.maxX) - size.width)
    let places = [
      CGPoint(x: seen.maxX + gap, y: y), CGPoint(x: seen.minX - gap - size.width, y: y),
      CGPoint(x: x, y: seen.minY - gap - size.height), CGPoint(x: x, y: seen.maxY + gap),
    ]
    for place in places {
      let box = CGRect(origin: place, size: size)
      if own.contains(box) { return box }
    }
    let edge: CGFloat = 20
    for other in screens where other != own {
      let box = CGRect(
        x: other.maxX - edge - size.width, y: other.maxY - edge - size.height, width: size.width, height: size.height)
      if other.contains(box), !box.intersects(window) { return box }
    }
    return CGRect(
      x: own.maxX - edge - size.width, y: own.maxY - edge - size.height, width: size.width, height: size.height)
  }
}
