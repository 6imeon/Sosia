import CoreGraphics

/// How big Sosia's own windows open.
nonisolated enum WindowSize {
  /// The size to open a window at: the ideal one, or what the screen has room for.
  static func fitting(_ screen: CGSize?, least: CGSize, ideal: CGSize) -> CGSize {
    guard let screen else { return ideal }
    let margin: CGFloat = 40
    return CGSize(
      width: max(least.width, min(ideal.width, screen.width - margin)),
      height: max(least.height, min(ideal.height, screen.height - margin)))
  }
}
