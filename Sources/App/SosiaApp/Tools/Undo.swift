import AXKit
import Brain
import Foundation
import Hands
import Safety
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

nonisolated extension SosiaToolHost {
  /// How a control is held and put back, so that the tests can give their own.
  struct PutBackWays: Sendable {
    var hold: @Sendable (ElementID?, AppInfo) async -> HeldControl? = { _, _ in nil }
    var value: @Sendable (HeldControl) async -> String? = { _ in nil }
    var putBack: @Sendable (HeldControl, String) async throws(HandsError) -> PutBackEnd =
      { _, _ async throws(HandsError) in .couldnt }
    var letGo: @Sendable ([HeldControl]) async -> Void = { _ in }
    var frame: @Sendable (HeldControl) async -> CGRect? = { _ in nil }

    init() {}
    init(_ hands: Hands) {
      hold = { await hands.hold($0, in: $1) }
      value = { await hands.value(of: $0) }
      putBack = { held, after async throws(HandsError) in try await hands.putBack(held, after: after) }
      letGo = { await hands.letGo($0) }
      frame = { await hands.frame(of: $0) }
    }
  }

  /// What the last job changed.
  var changes: [ChangeMade] { ledger.all }

  private var backWays: PutBackWays { parts.putBack ?? parts.hands.map(PutBackWays.init) ?? PutBackWays() }

  /// Steps that only move about or look: there is nothing to put back.
  private static func changesNothing(_ step: Step) -> Bool {
    ["scroll", "open", "media"].contains(step.tool)
      || (step.tool == "ui_act"
        && ["focus", "expand", "collapse", "raise", "show_menu", "select", "cancel"].contains(step.action ?? ""))
  }

  /// Before a step: the control it changes, as it is.
  func holdBefore(_ step: Step) async -> HeldControl? {
    guard task == nil else { return nil }
    await ledger.settle()
    guard let app = step.app, step.tool == "type" || (step.tool == "ui_act" && !Self.changesNothing(step))
    else { return nil }
    return await backWays.hold(step.id, app)
  }

  /// After it went through: what it changed, for "undo that".
  func made(_ step: Step, _ held: HeldControl?, job: Int?) {
    guard task == nil, !Self.changesNothing(step) else { return }
    let isField = step.tool == "ui_act" && ["press", "confirm"].contains(step.action ?? "") && held?.kind != .toggle
    let change = ChangeMade(
      job: job, words: RiskRules.summary(step.proposed), held: held,
      submits: isField || step.typed?.contains(where: \.isNewline) == true)
    let (ways, gone) = (backWays, ledger.add(change))
    ledger.settling(
      Task { [ledger] in
        if !gone.isEmpty { await ways.letGo(gone) }
        guard let held else { return }
        // What was typed lands a moment later: the value once it has changed and stands still, or as the next step begins.
        var last = await ways.value(held)
        for _ in 0..<12 where !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(40))
          let now = await ways.value(held)
          if now == last, now != held.before { break }
          last = now
        }
        ledger.settled(change.id, as: last)
      })
  }

  /// Something was changed in the owner's home (plan 82). Without its state before, it can't be put back.
  func madeAtHome(_ words: String, _ home: HomeChange?) {
    guard task == nil else { return }
    let change = ChangeMade(job: jobNow, words: words, home: home)
    let (ways, gone) = (backWays, ledger.add(change))
    if !gone.isEmpty { Task { await ways.letGo(gone) } }
  }

  /// Makes one as it was, unless it has changed since.
  private func putBackAtHome(_ home: HomeChange) async -> PutBackEnd {
    guard let now = parts.home.now().things[home.before.id], !parts.doors.current.home.leftOutIDs.contains(now.id),
      parts.doors.current.home.inUse != nil
    else { return .gone }
    guard now.isUntouched(since: home.after) else { return .changedSince }
    guard let call = HomeOrder.putBack(home.before), (try? await parts.home.call(call)) != nil else { return .couldnt }
    // A blind that has set off is as good as there: it may take half a minute.
    let isBack = await homeWaits { things in
      things[home.before.id].map { $0.isSet(as: home.before) || $0.isOnItsWay } ?? false
    }
    return isBack ? .back : .couldnt
  }

  /// A step failed or was halted: what it had changed by then can still be put back.
  func cutShort(_ step: Step, _ held: HeldControl?, job: Int?) async {
    guard let held else { return }
    let now = await backWays.value(held)
    if let now, now != held.before {
      made(step, held, job: job)
    } else if !ledger.holds(held) {
      await backWays.letGo([held])
    }
  }

  /// Lets go of every control held: the conversation is forgotten.
  func letGoOfChanges() {
    let held = ledger.empty()
    guard !held.isEmpty else { return }
    let ways = backWays
    Task { await ways.letGo(held) }
  }

  /// The `undo` tool: what the last job changed that can be put back exactly, and what can't; on Return, it is put back.
  func undo(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: a task can't undo") }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    await ledger.settle()
    let hidden = parts.excluded()
    let changes = Self.merged(changes)
    func isOpen(_ change: ChangeMade) -> Bool { !hidden.contains(change.held?.app.bundleID ?? "") }
    // One that left things as they were needs nothing.
    let able = changes.filter { !$0.isLost && $0.isChange && isOpen($0) }
    let can = able.suffix(Self.putBackLimit)
    let cannot = changes.filter { $0.isLost || ($0.isChange && !isOpen($0)) }.map(\.words)
    let cannotWords = cannot.isEmpty ? "" : "\nCan’t be put back: " + Self.listed(cannot)
    guard !can.isEmpty else {
      return .text(
        changes.isEmpty
          ? "nothing: Sosia has changed nothing that it still knows of"
          : "nothing can be put back by Sosia." + cannotWords
            + "\nThe app's own Undo (cmd+z) may; look first, and say what it would undo.")
    }
    let more = able.count > can.count ? "\n(the latest \(can.count) of \(able.count); ask again for the rest)" : ""
    if let no = await refused(
      "undo", "Put these back?\n" + Self.counted(can.map(\.backWords)).joined(separator: "\n") + more + cannotWords,
      button: "Put back", reason: "it changes things",
      hash: can.map { "\($0.home?.before.id ?? "") \($0.held?.key ?? 0) \($0.held?.before ?? "")" })
    {
      return no
    }
    var (back, not): ([String], [String]) = ([], [])
    var halt: StopController.Halt?
    let ways = backWays
    let mark = parts.stop.mark()
    var over: Set<UUID> = []
    func count(_ end: PutBackEnd, _ change: ChangeMade) {
      switch end {
      case .back: back.append(change.name)
      case .changedSince: not.append(change.name + " (it has changed since)")
      case .gone: not.append(change.name + " (it isn’t \(change.home == nil ? "on the screen" : "there") any more)")
      case .couldnt: not.append(change.name + " (\(change.home == nil ? "the app" : "it") wouldn’t; look at it)")
      }
      over.insert(change.id)
    }
    for change in can.reversed() {
      await parts.typingEnds()
      do throws(StopController.Halt) { try parts.stop.check(mark) } catch {
        halt = error
        break
      }
      if let home = change.home {
        count(await putBackAtHome(home), change)
        continue
      }
      guard let held = change.held, let after = change.after else { continue }
      // Not on a screen Sosia was told to leave alone.
      if let fence = parts.fence.current {
        guard let frame = await ways.frame(held), fence.allows(rect: frame, in: parts.displays()) else {
          not.append(change.name + " (it isn’t on the screen Sosia may use)")
          continue
        }
      }
      parts.willAct()
      do {
        count(try await ways.putBack(held, after), change)
      } catch {
        halt = parts.stop.halted ?? .stopped
        break
      }
    }
    // Those tried are over with; the rest wait for the next time.
    let isAll = halt == nil && able.count == can.count
    let gone = ledger.remove(
      isAll ? Set(ledger.all.map(\.id)) : Set(can.filter { over.contains($0.id) }.flatMap { [$0.id] + $0.joined }))
    if !gone.isEmpty { await ways.letGo(gone) }
    if !back.isEmpty { did("Put back \(back.count) change\(back.count == 1 ? "" : "s")", in: nil) }
    let words =
      (back.isEmpty ? "" : "put back: " + Self.counted(back).joined(separator: "; ") + ".")
      + (not.isEmpty ? "" : "\nNot put back: " + Self.counted(not).joined(separator: "; ") + ".") + cannotWords
    // The names in it came from the screen.
    pasted(words)
    if let halt { return .notDone(halt.words + "\n" + words) }
    return back.isEmpty ? .error("failed. " + words) : .text("done. " + words + "\nSay both, shortly.")
  }

  /// As many as a question has room for.
  static let putBackLimit = 25

  /// Lines that read the same are one, with how many there are.
  static func counted(_ lines: [String]) -> [String] {
    var seen: [String: Int] = [:]
    for line in lines { seen[line, default: 0] += 1 }
    var told: Set<String> = []
    return lines.filter { told.insert($0).inserted }.map { line in
      seen[line].map { $0 > 1 ? "\(line) (\($0) of them)" : line } ?? line
    }
  }

  /// Changes one after another to the same control are one, back to how it was before the first.
  static func merged(_ changes: [ChangeMade]) -> [ChangeMade] {
    changes.reduce(into: []) { all, change in
      // Only when nobody changed it in between: else it goes back to what they had made of it.
      if let new = change.home, let index = all.lastIndex(where: { $0.home?.before.id == new.before.id }),
        let old = all[index].home, new.before.isUntouched(since: old.after)
      {
        all[index].home?.after = new.after
        all[index].joined.append(change.id)
        return
      }
      if let new = change.held, let last = all.last, let old = last.held, last.after == new.before,
        old.key == new.key, !last.submits, !change.submits
      {
        all[all.count - 1].after = change.after
        all[all.count - 1].joined.append(change.id)
      } else {
        all.append(change)
      }
    }
  }

  /// At most eight, then how many more.
  private static func listed(_ words: [String]) -> String {
    words.prefix(8).joined(separator: "; ") + (words.count > 8 ? "; and \(words.count - 8) more" : "")
  }
}
