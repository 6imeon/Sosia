import Foundation

/// Whether Sosia is somewhere it can stay (plan 78). Opened from the disk image, or from Downloads before it is moved,
/// macOS runs it from a hidden place that changes, so "Start when you log in" and its restart would lose it.
enum HomeFolder {
  static var isLasting: Bool { isLasting(Bundle.main.bundlePath) }

  static func isLasting(_ path: String) -> Bool {
    !path.contains("/AppTranslocation/") && !path.hasPrefix("/Volumes/")
  }
}
