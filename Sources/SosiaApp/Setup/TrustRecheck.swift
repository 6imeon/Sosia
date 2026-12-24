import Foundation

/// Has macOS look twice at whether Sosia has Accessibility (plan 79). An app keeps the answer it was last given, and macOS
/// tells every app to ask again when a switch in that list changes. But it may tell them a few milliseconds before the
/// change is saved. Then the app gets the old answer, and keeps it until it is told once more.
///
/// So a moment after each change this sends the same notice again. It says nothing about Sosia but its name, which marks it
/// as an echo: no copy of Sosia answers one.
final class TrustRecheck {
  static let notice = Notification.Name("com.apple.accessibility.api")
  static let echo = "app.sosia"

  private let wait: Duration
  private let send: @MainActor () -> Void
  private var observer: (any NSObjectProtocol)?
  private var pending: Task<Void, Never>?

  init(wait: Duration = .milliseconds(700), send: @escaping @MainActor () -> Void = { TrustRecheck.sendEcho() }) {
    (self.wait, self.send) = (wait, send)
  }

  func start() {
    guard observer == nil else { return }
    observer = DistributedNotificationCenter.default().addObserver(
      forName: Self.notice, object: nil, queue: .main
    ) { [weak self] note in
      let from = note.object as? String
      // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
      MainActor.assumeIsolated { self?.changed(from: from) }
    }
  }

  /// Several changes close together get one echo, after the last.
  func changed(from sender: String?) {
    guard sender != Self.echo else { return }
    pending?.cancel()
    pending = Task { [wait, send] in
      do { try await Task.sleep(for: wait) } catch { return }
      send()
    }
  }

  static func sendEcho() {
    DistributedNotificationCenter.default().postNotificationName(
      notice, object: echo, userInfo: nil, deliverImmediately: true)
  }
}
