import CoreGraphics

/// Where the island sits on a screen: centred under the notch, or under the menu bar on screens without one.
/// Pure, so it can be tested without a display. All rects are in AppKit global coordinates (origin bottom left).
enum IslandPlacement {
  /// Gap between the notch or menu bar and the island's top edge, in points.
  static let gap: CGFloat = 10

  /// - Parameters:
  ///   - screenFrame: `NSScreen.frame`.
  ///   - visibleFrame: `NSScreen.visibleFrame` (below the menu bar, and above the Dock).
  ///   - safeAreaTop: `NSScreen.safeAreaInsets.top`; above zero only on screens with a notch.
  ///   - menuBarThickness: `NSStatusBar.system.thickness`, used when the menu bar hides itself (full-screen
  ///     apps, or "automatically hide"), so `visibleFrame` reaches the top edge (edge-look.md §5.2).
  ///   - size: the island's size.
  static func frame(
    screenFrame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat, menuBarThickness: CGFloat, size: CGSize
  ) -> CGRect {
    let menuBar = screenFrame.maxY - visibleFrame.maxY
    let topInset = safeAreaTop > 0 ? safeAreaTop : (menuBar > 0 ? menuBar : menuBarThickness)
    let x = (screenFrame.midX - size.width / 2).rounded()
    let y = (screenFrame.maxY - topInset - gap - size.height).rounded()
    return CGRect(origin: CGPoint(x: x, y: y), size: size)
  }

  /// The screen to wake on: the one containing the point (the mouse), or the first.
  static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
    if let index = frames.firstIndex(where: { $0.contains(point) }) { return index }
    return frames.isEmpty ? nil : 0
  }
}
