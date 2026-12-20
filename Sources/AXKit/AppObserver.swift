import ApplicationServices
import Foundation

/// Tells when an app's accessibility tree changes (plan 30): a value changed, an element or window was made, or a
/// title changed. Used to wake a background task waiting on its app, without calling the model. It says only that
/// something changed, never what: no screen text passes through here.
///
/// The observer runs on the main run loop, so it lives on the main actor.
@MainActor
public final class AppObserver {
  public static let notifications = [
    kAXValueChangedNotification, kAXCreatedNotification, kAXWindowCreatedNotification, kAXTitleChangedNotification,
  ]

  public let pid: pid_t
  private let observer: AXObserver
  private let app: AXUIElement
  private let box: Box

  /// Holds the change closure for the C callback.
  private final class Box {
    let changed: @MainActor () -> Void
    init(_ changed: @escaping @MainActor () -> Void) { self.changed = changed }
  }

  /// Nil if the app can't be observed (it quit, or Accessibility isn't allowed).
  public init?(pid: pid_t, changed: @escaping @MainActor () -> Void) {
    var made: AXObserver?
    let callback: AXObserverCallback = { _, _, _, refcon in
      guard let refcon else { return }
      let box = Unmanaged<Box>.fromOpaque(refcon).takeUnretainedValue()
      // Delivered on the main run loop, where the observer's source was added.
      MainActor.assumeIsolated { box.changed() }
    }
    guard AXObserverCreate(pid, callback, &made) == .success, let made else { return nil }
    self.pid = pid
    observer = made
    app = AXUIElementCreateApplication(pid)
    box = Box(changed)
    let refcon = Unmanaged.passUnretained(box).toOpaque()
    var added = 0
    for notification in Self.notifications
    where AXObserverAddNotification(made, app, notification as CFString, refcon) == .success {
      added += 1
    }
    guard added > 0 else { return nil }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .defaultMode)
  }

  /// Stops observing. Call before letting it go.
  public func stop() {
    for notification in Self.notifications {
      AXObserverRemoveNotification(observer, app, notification as CFString)
    }
    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
  }
}
