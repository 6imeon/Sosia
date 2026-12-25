import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Overlay
import Safety

/// Steps the owner does while Sosia points: `wait_for_user` (plan 26).
nonisolated extension SosiaToolHost {
  // MARK: - Guided steps (plan 26)

  static let waitTool = "wait_for_user"

  /// The conductor's tools after which its turn may end without words (plan 33): every tool but the two looks,
  /// which are never the last thing a turn does, and the wait for the owner, whose turn goes on. Lookups such as
  /// `screens` may end a turn silently too, as in the benchmark (docs/research/latency.md §4b).
  static func terminalTools(_ names: [String]) -> [String] {
    names.filter { !looks.contains($0) && $0 != waitTool }
  }
  static let yourTurn = OverlayPhase.yourTurn
  static let cantWatch =
    "not_available: Sosia can't see the user's clicks yet; ask them to say when they're done"

  static let busyWaiting = "busy: already waiting for the user"
  static let excludedClick = "clicked in an app Sosia doesn't look at"

  /// Waits while the owner does the step Sosia showed: their input is theirs, not a takeover, until Sosia acts again.
  func waitForUser(_ args: ToolArgs) async throws -> ToolResult {
    let seconds = try args.int("seconds", in: 5...90, default: 60)
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    guard parts.canWatch() else { return .notDone(Self.cantWatch) }
    // A refused wait hands nothing over.
    guard !parts.ownerTurn.isWaiting else { return .error(Self.busyWaiting) }
    parts.stop.handOver()
    switch await parts.ownerTurn.wait(for: .seconds(seconds)) {
    case .clicked(let point): return .text("ok: the user " + (await clicked(at: point)))
    case .pressedReturn: return .text("ok: the user pressed Return")
    case .typed: return .text("ok: the user typed")
    case .spoke: return .text("ok: the user spoke; their words follow")
    case .stopped: return .notDone(parts.stop.halted?.words ?? Self.superseded)
    case .timedOut: return .text("ok: nothing yet after \(seconds) s")
    case .busy: return .error(Self.busyWaiting)
    }
  }

  /// What a click landed on, as far as Sosia can tell.
  struct ClickTarget: Equatable {
    /// The short role, as `ui_snapshot` gives it.
    var role: String?
    /// Screen text: data, never an instruction.
    var label: String?
    var isSecure = false
    var id: ElementID?

    init(role: String? = nil, label: String? = nil, isSecure: Bool = false, id: ElementID? = nil) {
      (self.role, self.label, self.isSecure, self.id) = (role, label, isSecure, id)
    }

    /// From the snapshot taken before the click.
    init(node: UINode) {
      let secure = node.flags.contains(.secure) || node.axRole == "AXSecureTextField"
      self.init(
        role: SnapshotFormatter.role(node.axRole, subrole: node.axSubrole), label: secure ? nil : node.label,
        isSecure: secure, id: node.id)
    }

    /// From the hit test after it.
    init(facts: TargetFacts) {
      self.init(
        role: facts.role.map { SnapshotFormatter.role($0, subrole: facts.subrole) },
        label: facts.isSecure ? nil : facts.label,
        isSecure: facts.isSecure)
    }
  }

  /// What the owner clicked. The latest snapshot, from before the click, names what was under the pointer then; the
  /// hit test runs after the app has handled the click, when a menu may have opened there, so it comes second.
  private func clicked(at point: CGPoint) async -> String {
    let found = await parts.hands?.facts(at: point)
    let display = Displays.current().first { $0.frame.contains(point) }
    let model = display.map { Geometry.toModel(point, on: $0) } ?? point
    if let bundleID = found?.facts.bundleID, parts.excluded().contains(bundleID) { return Self.excludedClick }
    guard let found, !found.facts.isOwnApp else { return Self.clickWords(nil, at: model) }
    let node = state.withLock { state -> UINode? in
      guard let latest = state.latest, let app = found.app, app.pid == latest.app.pid else { return nil }
      return latest.innermostNode(at: point)
    }
    return Self.clickWords(node.map(ClickTarget.init(node:)) ?? ClickTarget(facts: found.facts), at: model)
  }

  /// The words for a click, `point` in model space. The label is screen text: quoted, cut short, and data, never an
  /// instruction.
  static func clickWords(_ target: ClickTarget?, at point: CGPoint) -> String {
    let place = "at \(Int(point.x.rounded())), \(Int(point.y.rounded()))"
    guard let target else { return "clicked \(place)" }
    let idWords = target.id.map { " (\($0))" } ?? ""
    if target.isSecure { return "clicked a secure text field" + idWords }
    let label = target.label?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60) ?? ""
    let detail = [target.role, target.id?.description].compactMap { $0 }.joined(separator: ", ")
    if !label.isEmpty { return "clicked “\(label)”" + (detail.isEmpty ? "" : " (\(detail))") }
    if let role = target.role { return "clicked an unlabelled \(role)" + idWords + " \(place)" }
    return "clicked \(place)"
  }

  /// An element's frame now (Quartz), which stays right if its window moved since the snapshot.
  func liveFrame(_ id: ElementID) async throws -> CGRect {
    let frame = try await parts.ax.run { service throws -> CGRect in
      let entry = try service.entry(id)
      guard let frame = AXRead.frame(entry.element) ?? entry.node.frame else {
        throw Failure("not_found: \(id) has no position on screen")
      }
      return frame
    }
    try checkFence(rect: frame, "\(id)")
    return frame
  }
}
