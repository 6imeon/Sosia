import AppKit
import Observation

/// Takes the owner through every permission Sosia lacks, one after another, without a restart in between (plan 79). macOS
/// lets nobody but the owner turn them on; this asks, opens the right pane, and goes on as soon as each is given.
@Observable final class PermissionWalk {
  /// What has to outlast the restart.
  struct Record: Codable, Equatable, Sendable {
    /// When the walk last moved on, or Sosia quit during it.
    var at: Date
    /// What the owner said no to: an answer, so it isn't asked again.
    var refused: Set<PermissionKind> = []

    /// Sosia started again soon after. Later, a start at login must not open System Settings.
    func carriesOn(now: Date = .now) -> Bool { (0..<600).contains(now.timeIntervalSince(at)) }
  }

  /// What the owner is asked for now; nil before they press Start, and when it is over.
  private(set) var current: PermissionKind?
  /// What has been given, as last looked.
  private(set) var given: Set<PermissionKind> = []
  /// The ones to show: Input Monitoring only when macOS wants it.
  var listed: [PermissionKind] { PermissionKind.allCases.filter { $0 != .inputMonitoring || !given.contains($0) } }

  @ObservationIgnored private let check: (PermissionKind) -> PermissionState
  @ObservationIgnored private let ask: (PermissionKind) async -> Void
  @ObservationIgnored private let every: Duration
  /// One was given.
  @ObservationIgnored var onGiven: (PermissionKind) -> Void = { _ in }
  /// Kept in the settings while the walk is under way; nil once it is over.
  @ObservationIgnored var onRecord: (Record?) -> Void = { _ in }
  /// The card is wanted, or no longer.
  @ObservationIgnored var onShown: (Bool) -> Void = { _ in }
  /// Everything is given, but for what the owner refused.
  @ObservationIgnored var onDone: () -> Void = {}
  @ObservationIgnored private var record: Record?
  @ObservationIgnored private var walk: Task<Void, Never>?

  init(
    check: @escaping (PermissionKind) -> PermissionState = { Permissions.check($0) },
    ask: @escaping (PermissionKind) async -> Void = PermissionWalk.ask, every: Duration = .milliseconds(500)
  ) {
    (self.check, self.ask, self.every) = (check, ask, every)
  }

  /// Shows the card with a Start button, and opens nothing: the owner may be typing in another app.
  func offer() {
    guard record == nil else { return }
    look()
    onShown(true)
  }

  /// The owner pressed Start. When it is under way, asks again for the one it waits on: its pane may be closed.
  func start() { go(record ?? Record(at: .now)) }

  /// On with a walk from before a restart.
  func carryOn(_ old: Record) { go(old) }

  /// Sosia is about to quit, most likely for the restart: the walk carries on from now.
  func willQuit() {
    if record != nil { note { $0.at = .now } }
  }

  /// The owner wants to do the rest another time.
  func later() {
    walk?.cancel()
    finish()
  }

  private func go(_ new: Record) {
    walk?.cancel()
    record = new
    onRecord(new)
    look()
    onShown(true)
    walk = Task { await run() }
  }

  private func note(_ change: (inout Record) -> Void) {
    guard var new = record else { return }
    change(&new)
    record = new
    onRecord(new)
  }

  private func run() async {
    for kind in order() {
      let state = check(kind)
      guard state != .granted else { continue }
      current = kind
      await ask(kind)
      guard !Task.isCancelled else { return }
      if state == .notDetermined {
        // macOS asked in its own words, and "Don't Allow" is an answer.
        if check(kind) != .granted { note { $0.refused.insert(kind) } }
      } else {
        while check(kind) != .granted {
          do { try await Task.sleep(for: every) } catch { return }
        }
      }
      look()
      guard given.contains(kind) else { continue }
      note { $0.at = .now }
      onGiven(kind)
      // macOS can take a moment before Accessibility lets Sosia hear the keys, which is looked at next.
      if kind == .accessibility { do { try await Task.sleep(for: every * 3) } catch { return } }
    }
    let refused = record?.refused ?? []
    finish()
    if given.union(refused).count == PermissionKind.allCases.count { onDone() }
  }

  /// Without what the owner refused. A microphone refused earlier comes last: macOS makes Sosia quit for it too.
  private func order() -> [PermissionKind] {
    let left = PermissionKind.allCases.filter { record?.refused.contains($0) != true }
    return left.filter { check($0) != .denied } + left.filter { check($0) == .denied }
  }

  private func finish() {
    look()
    current = nil
    record = nil
    onRecord(nil)
    onShown(false)
  }

  private func look() { given = Set(PermissionKind.allCases.filter { check($0) == .granted }) }

  /// macOS's own question when it was never asked; otherwise its System Settings pane.
  static func ask(_ kind: PermissionKind) async {
    if Permissions.check(kind) == .notDetermined {
      _ = await Permissions.request(kind)
    } else {
      await Permissions.allow(kind)
    }
  }
}

/// Quits Sosia and opens it again.
enum Restart {
  static func now() {
    let shell = Process()
    shell.executableURL = URL(filePath: "/bin/sh")
    // Waits for this copy to be gone, so the two never want the same shortcuts. The path is an argument, not part of
    // the script, so nothing in it can run.
    shell.arguments = [
      "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"", "sosia-restart",
      "\(getpid())", Bundle.main.bundlePath,
    ]
    do {
      try shell.run()
      NSApp.terminate(nil)
    } catch {
      Log.app.error("couldn't restart: \(String(describing: error), privacy: .public)")
    }
  }
}
