import AXKit
import AppKit
import CoreGraphics
import Synchronization

/// The screens' names and visible frames, which only AppKit knows. Read on the main actor at launch and whenever
/// the screens change, and kept here for the tool host, which isn't on the main actor.
nonisolated final class ScreenDetails: Sendable {
  struct Screen: Sendable, Equatable {
    var name: String
    /// Quartz: the screen less the menu bar and the Dock.
    var visible: CGRect
  }

  private let screens = Mutex<[CGDirectDisplayID: Screen]>([:])

  init(_ screens: [CGDirectDisplayID: Screen] = [:]) {
    self.screens.withLock { $0 = screens }
  }

  var current: [CGDirectDisplayID: Screen] { screens.withLock { $0 } }

  /// Reads every screen's name and visible frame from AppKit.
  @MainActor func refresh() {
    let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
    var found: [CGDirectDisplayID: Screen] = [:]
    for screen in NSScreen.screens {
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
        continue
      }
      found[number.uint32Value] = Screen(
        name: screen.localizedName, visible: Geometry.flip(screen.visibleFrame, primaryHeight: primaryHeight))
    }
    screens.withLock { $0 = found }
  }

  /// The screens plugged in, asleep or mirrored ones included: a monitor that sleeps hasn't been unplugged.
  static func online() -> Set<CGDirectDisplayID> {
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
    return Set(ids.prefix(Int(count)))
  }

  /// Where the pointer is, in Quartz.
  static func pointer() -> CGPoint? { CGEvent(source: nil)?.location }
}

/// The turn's line about the screens (plan 28).
nonisolated enum ScreenLine {
  /// `Displays: 1 Built-in Retina Display 1512×982 (main, you're here) · 2 LG 2560×1440`, then the fence if there
  /// is one. Nil with one screen and no fence: there is nothing to choose between.
  static func text(
    displays: [DisplayInfo], names: [CGDirectDisplayID: String], here: CGDirectDisplayID?, fence: ScreenFence?
  ) -> String? {
    guard displays.count > 1 || fence != nil else { return nil }
    let main = CGMainDisplayID()
    let list = displays.map { display in
      var marks: [String] = []
      if display.id == main || (display.number == 1 && !displays.contains { $0.id == main }) { marks.append("main") }
      if display.id == here, displays.count > 1 { marks.append("you're here") }
      let name = names[display.id].map { " " + $0 } ?? ""
      let size = "\(Int(display.frame.width))×\(Int(display.frame.height))"
      return "\(display.number)\(name) \(size)" + (marks.isEmpty ? "" : " (\(marks.joined(separator: ", ")))")
    }
    var line = "Displays: " + list.joined(separator: " · ")
    if let fence {
      if let fenced = fence.display(in: displays) {
        line +=
          ". Use display \(fenced.number) only: the user asked; screenshots, looks, steps and marks elsewhere "
          + "are refused"
      } else {
        line +=
          ". The user asked Sosia to use only the screen \(fence.name), which isn't connected: nothing on "
          + "screen can be done until they plug it back in or lift the limit"
      }
    }
    return line
  }
}

/// Where a window Sosia opened goes on a screen (plan 28): where it is if it already fits there, else moved in
/// and, if too big, shrunk to the screen's visible frame.
nonisolated enum WindowPlacement {
  static func frame(for window: CGRect, in visible: CGRect) -> CGRect {
    if visible.contains(window) { return window }
    let size = CGSize(width: min(window.width, visible.width), height: min(window.height, visible.height))
    let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
    return CGRect(origin: origin, size: size).integral.intersection(visible)
  }
}
