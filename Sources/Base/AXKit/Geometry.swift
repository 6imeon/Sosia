import CoreGraphics

// One coordinate space for the model (docs/research/eyes-hands-safety.md §3): screen points of one display, scaled
// down only when the display is wider or taller than 1,568 points. Snapshot frames, screenshot pixels and tool
// coordinates all use it, so the model never does any maths.

/// One display, in Quartz global points (origin top-left of the primary display, y down).
public struct DisplayInfo: Sendable, Equatable {
  /// 1 for the primary display, then the others in the system's order. What the tools call `display`.
  public let number: Int
  public let id: CGDirectDisplayID
  public let frame: CGRect

  public init(number: Int, id: CGDirectDisplayID, frame: CGRect) {
    self.number = number
    self.id = id
    self.frame = frame
  }

  /// Model px per screen point: 1 up to 1,568 points on the long edge, less above it.
  public var scale: Double { Geometry.modelScale(for: frame.size) }

  /// The size of a full-display screenshot, in model px (= image pixels).
  public var modelSize: CGSize {
    CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
  }
}

public enum Geometry {
  /// The longest edge the model is sent (Opus 5.5's high-resolution tier allows more; this keeps an image near
  /// 2,000 tokens).
  public static let modelLongEdge = 1568.0

  public static func modelScale(for size: CGSize) -> Double {
    let long = max(size.width, size.height)
    guard long > 0 else { return 1 }
    return min(1, modelLongEdge / long)
  }

  // MARK: Cocoa ↔ Quartz

  /// Cocoa global (origin bottom-left of the primary display, y up) to Quartz global. The same formula works both
  /// ways. `primaryHeight` is the height of `NSScreen.screens[0]`, never `NSScreen.main`.
  public static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
  }

  public static func flip(_ point: CGPoint, primaryHeight: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: primaryHeight - point.y)
  }

  // MARK: Quartz ↔ model

  public static func toModel(_ point: CGPoint, on display: DisplayInfo) -> CGPoint {
    let s = display.scale
    return CGPoint(x: (point.x - display.frame.minX) * s, y: (point.y - display.frame.minY) * s)
  }

  public static func toModel(_ rect: CGRect, on display: DisplayInfo) -> CGRect {
    let s = display.scale
    return CGRect(
      origin: toModel(rect.origin, on: display), size: CGSize(width: rect.width * s, height: rect.height * s))
  }

  public static func toQuartz(_ point: CGPoint, on display: DisplayInfo) -> CGPoint {
    let s = display.scale
    return CGPoint(x: point.x / s + display.frame.minX, y: point.y / s + display.frame.minY)
  }

  public static func toQuartz(_ rect: CGRect, on display: DisplayInfo) -> CGRect {
    let s = display.scale
    return CGRect(
      origin: toQuartz(rect.origin, on: display), size: CGSize(width: rect.width / s, height: rect.height / s))
  }

  // MARK: Which display

  /// The display that holds most of `rect` (Quartz), or the one under its centre, or the primary.
  public static func display(for rect: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
    let best = displays.max { area($0.frame.intersection(rect)) < area($1.frame.intersection(rect)) }
    if let best, area(best.frame.intersection(rect)) > 0 { return best }
    return display(containing: CGPoint(x: rect.midX, y: rect.midY), in: displays) ?? displays.first
  }

  public static func display(containing point: CGPoint, in displays: [DisplayInfo]) -> DisplayInfo? {
    displays.first { $0.frame.contains(point) }
  }

  public static func display(number: Int, in displays: [DisplayInfo]) -> DisplayInfo? {
    displays.first { $0.number == number }
  }

  private static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}

/// The displays connected now.
public enum Displays {
  public static func current() -> [DisplayInfo] {
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
    let main = CGMainDisplayID()
    let active = Array(ids.prefix(Int(count)))
    let ordered = active.filter { $0 == main } + active.filter { $0 != main }
    return ordered.enumerated().map { index, id in
      DisplayInfo(number: index + 1, id: id, frame: CGDisplayBounds(id))
    }
  }
}
