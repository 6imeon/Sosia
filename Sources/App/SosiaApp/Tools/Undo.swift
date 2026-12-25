import Foundation
import Hands
import Synchronization

/// A thing in the owner's home as Sosia found it and as it left it (plan 82).
nonisolated struct HomeChange: Sendable {
  var before: HomeThing
  var after: HomeThing
}

/// One thing a job changed, and how it was before, when it can be put back (plan 77). Only in memory.
nonisolated struct ChangeMade: Sendable {
  var id = UUID()
  /// The job it belongs to.
  var job: Int?
  var words: String
  var held: HeldControl?
  /// A thing in the owner's home, before and after (plan 82).
  var home: HomeChange?
  /// What the step left there, once it had settled.
  var after: String?
  /// It may have sent what was there: a Return typed, or the field itself pressed.
  var submits = false
  /// Later changes to the same control that go back with this one.
  var joined: [UUID] = []

  static let limit = 60

  /// The control's name, for the model and the question.
  var name: String {
    if let home { return home.before.name }
    guard let held else { return words }
    return (held.label.map { String(Notebook.oneLine($0).prefix(40)) } ?? "the text") + " in " + held.app.name
  }

  /// "Name in Form: back to “Sam”". For the owner's eyes only.
  var backWords: String {
    if let home { return "\(name): \(home.before.words) again" }
    guard let held else { return words }
    let old = Notebook.oneLine(held.before)
    let short = old.isEmpty ? "empty" : "“\(old.prefix(60))\(old.count > 60 ? "…" : "")”"
    return name + (held.kind == .toggle ? ": \(held.before == "1" ? "on" : "off") again" : ": back to \(short)")
  }

  /// It left things otherwise than they were.
  var isChange: Bool {
    if let home { return !home.after.isSet(as: home.before) }
    return after != held?.before
  }

  /// What it sent, or anything it changed that can't be read, stays as it is.
  var isLost: Bool {
    if home != nil { return false }
    guard let held, let after else { return true }
    return submits && (held.kind != .area || after == held.before)
  }
}

/// What the last job changed, oldest first.
nonisolated final class ChangeLedger: Sendable {
  private struct State {
    var changes: [ChangeMade] = []
    var settling: Task<Void, Never>?
  }
  private let state = Mutex(State())

  var all: [ChangeMade] { state.withLock { $0.changes } }

  /// Adds one, and gives the controls no longer needed: another job's, or those past the limit.
  func add(_ change: ChangeMade) -> [HeldControl] {
    state.withLock { state in
      let before = state.changes + [change]
      state.changes = before.filter { $0.job == change.job }.suffix(ChangeMade.limit)
      return Self.gone(before, state.changes)
    }
  }

  /// Takes these out, and gives the controls no longer needed.
  func remove(_ ids: Set<UUID>) -> [HeldControl] {
    state.withLock { state in
      let before = state.changes
      state.changes.removeAll { ids.contains($0.id) }
      return Self.gone(before, state.changes)
    }
  }

  func holds(_ held: HeldControl) -> Bool { state.withLock { $0.changes.contains { $0.held?.key == held.key } } }

  private static func gone(_ before: [ChangeMade], _ kept: [ChangeMade]) -> [HeldControl] {
    let kept = Set(kept.compactMap(\.held?.key))
    return before.compactMap(\.held).filter { !kept.contains($0.key) }
  }

  /// What a control held once its step had settled.
  func settled(_ id: UUID, as value: String?) {
    state.withLock { state in
      guard let index = state.changes.firstIndex(where: { $0.id == id }) else { return }
      state.changes[index].after = value
    }
  }

  func settling(_ task: Task<Void, Never>) { state.withLock { $0.settling = task } }

  /// The last step's value is read now, before another step changes it.
  func settle() async {
    guard let task = state.withLock({ $0.settling }) else { return }
    task.cancel()
    await task.value
  }

  func empty() -> [HeldControl] { remove(Set(all.map(\.id))) }
}
