import CoreGraphics
import Eyes

/// Where an app's window is, for the note beside it (plan 119). Only frames are read.
nonisolated enum VideoWindow {
  /// The largest window on screen that is the app's, in Quartz.
  static func frame(of pid: pid_t) -> CGRect? { largest(in: ListedWindow.onScreen(withOwn: true), of: pid) }

  static func largest(in windows: [ListedWindow], of pid: pid_t) -> CGRect? {
    windows.filter { $0.pid == pid && $0.layer == 0 }.map(\.frame)
      .max { $0.width * $0.height < $1.width * $1.height }
  }
}
