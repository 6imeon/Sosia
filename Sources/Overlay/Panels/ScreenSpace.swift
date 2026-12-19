import CoreGraphics

/// Converting between the coordinate systems the overlay meets (docs/research/edge-look.md §6.1). Pure, so it can be
/// tested with a made-up screen layout.
///
/// - **AX** (Accessibility and `CGEvent`, "Quartz"): global points, origin at the primary screen's top left, y down.
///   Hands, Eyes and Safety give the overlay everything in AX.
/// - **AppKit**: global points, origin at the primary screen's bottom left, y up. Windows and screens.
/// - **Local**: a stage view covering one screen, origin at that screen's bottom left, y up. Layers.
nonisolated enum ScreenSpace {
  static func appKit(fromAX rect: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
  }

  static func appKit(fromAX point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: primaryHeight - point.y)
  }

  /// The inverse of `appKit(fromAX:)`: for the mouse location, which AppKit gives.
  static func ax(fromAppKit point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: primaryHeight - point.y)
  }

  /// The inverse of `appKit(fromAX:)` for rects: a window's or screen's frame in AX.
  static func ax(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
  }

  static func local(fromAX point: CGPoint, screen: CGRect, primaryHeight: CGFloat) -> CGPoint {
    let global = appKit(fromAX: point, primaryHeight: primaryHeight)
    return CGPoint(x: global.x - screen.minX, y: global.y - screen.minY)
  }

  static func local(fromAX rect: CGRect, screen: CGRect, primaryHeight: CGFloat) -> CGRect {
    appKit(fromAX: rect, primaryHeight: primaryHeight).offsetBy(dx: -screen.minX, dy: -screen.minY)
  }

  /// The screen (AppKit frames) an AX point is on, if any.
  static func screenIndex(ofAX point: CGPoint, frames: [CGRect], primaryHeight: CGFloat) -> Int? {
    let global = appKit(fromAX: point, primaryHeight: primaryHeight)
    return frames.firstIndex { $0.contains(global) }
  }

  /// A rect in a screen's own points with y down from its top left (the edge strips' uniforms) to local (y up).
  static func local(fromTopDown rect: CGRect, screenHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: screenHeight - rect.maxY, width: rect.width, height: rect.height)
  }
}
