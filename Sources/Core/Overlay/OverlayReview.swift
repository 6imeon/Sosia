import AppKit

/// Going through something together (plan 106).
extension Overlay {
  /// A review is on: the island says so with `line`, and corners go round the window at `frame` (Quartz). Nil for the frame
  /// while the owner is in another app, and nil for the line when no review is on.
  public func setReview(line: String?, frame: CGRect?) {
    if model.reviewLine != line {
      model.reviewLine = line
      layoutIsland()
    }
    guard line != nil, let frame else {
      reviewFrame?.hide()
      if line == nil { reviewFrame = nil }
      return
    }
    let place = ScreenSpace.appKit(fromAX: frame, primaryHeight: primaryHeight)
    let screens = NSScreen.screens.map(\.frame)
    guard let screen = screens.max(by: { Self.shared($0, place) < Self.shared($1, place) }) else { return }
    let sign = reviewFrame ?? ReviewFrame()
    reviewFrame = sign
    sign.show(round: place, on: screen)
  }

  /// The finished list is aside while Sosia works on it (plan 110): said when nothing else is.
  public func setReviewAside(_ line: String?) {
    guard model.asideLine != line else { return }
    model.asideLine = line
    layoutIsland()
  }

  private static func shared(_ one: CGRect, _ other: CGRect) -> CGFloat {
    let both = one.intersection(other)
    return both.isNull ? 0 : both.width * both.height
  }

  /// A pin at a Quartz point, for a moment: what Sosia took the owner to mean.
  public func reviewPin(_ number: Int, at point: CGPoint) {
    reviewFrame?.pin(
      number, at: ScreenSpace.appKit(fromAX: point, primaryHeight: primaryHeight), motion: !model.display.reduceMotion)
  }

  /// The finished list, or what changed on it; nil takes it away.
  public func showReviewSheet(_ sheet: ReviewSheet?, act: @escaping (ReviewDeed) -> Void = { _ in }) {
    guard let sheet, !sheet.items.isEmpty else {
      // A title being typed is kept.
      reviewPanel?.model.keepTitle()
      reviewPanel?.orderOut(nil)
      reviewPanel = nil
      return
    }
    // Another one side by side has its own panel, as its pictures are others.
    if let panel = reviewPanel, panel.model.sheet.compared == nil, sheet.compared == nil {
      return panel.model.take(sheet)
    }
    if let panel = reviewPanel, panel.model.sheet.compared == sheet.compared { return }
    reviewPanel?.orderOut(nil)
    let shown = sheet.compared.flatMap { one in sheet.items.first { $0.id == one.id } } ?? sheet.items.first
    let window = shown?.window.map { ScreenSpace.appKit(fromAX: $0, primaryHeight: primaryHeight) }
    let screens = NSScreen.screens
    let on = window.flatMap { window in
      screens.first { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) }
    }
    guard let screen = on ?? activeScreen ?? screens.first else { return }
    let corner = CGPoint(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY)
    let list = ReviewModel(
      sheet: sheet, screen: screen.frame.size, corner: corner, motion: !model.display.reduceMotion)
    list.act = act
    let panel = ReviewPanel(list, on: screen.frame)
    reviewPanel = panel
    panel.orderFrontRegardless()
    panel.makeKey()
  }
}
