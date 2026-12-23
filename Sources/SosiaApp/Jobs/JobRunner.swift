import AXKit
import Brain
import Foundation
import Safety
import Synchronization

/// The background tasks' sessions (plan 30), at most three at once. The conductor starts, tells, answers and stops
/// them; Esc twice and Stop end every one, and they run on while Sosia sleeps (plan 37). A session that ends by
/// itself (done, failed) leaves.
nonisolated final class JobRunner: Sendable {
  static let cap = 3

  enum Failure: Error, Equatable {
    case full
    case couldntStart(String)

    var words: String {
      switch self {
      case .full: "busy: three tasks are running already; wait for one to finish, or stop one"
      case .couldntStart(let why): "unavailable: the task's session didn't start: \(why)"
      }
    }
  }

  /// Makes a task's session: its brain, host and stop controller. Tests give fakes.
  typealias Make = @Sendable (JobSpec, _ ended: @escaping @Sendable (JobSession) -> Void) async throws -> JobSession

  private struct State {
    var sessions: [Int: JobSession] = [:]
    /// Starts under way, so a fourth can't slip in while three are being made.
    var starting: Set<Int> = []
  }

  private let state = Mutex(State())
  private let make: Make
  /// Called when a research session ends, however it ends, with whether it saved a guide (plan 32). It gives
  /// what the task that asked is told.
  private let researched: @Sendable (JobSpec, _ saved: Bool) -> String
  /// Told after a session leaves, with its id and whether it ended by itself rather than being stopped (plan 37).
  private let leaving: @Sendable (_ id: Int, _ byItself: Bool) -> Void

  init(
    researched: @escaping @Sendable (JobSpec, _ saved: Bool) -> String = { _, _ in "" },
    leaving: @escaping @Sendable (_ id: Int, _ byItself: Bool) -> Void = { _, _ in }, make: @escaping Make
  ) {
    self.researched = researched
    self.leaving = leaving
    self.make = make
  }

  var running: [Int] { state.withLock { $0.sessions.keys.sorted() } }
  /// The tasks with a session, or one being made: what runs on while Sosia sleeps (plan 37).
  var ids: Set<Int> { state.withLock { Set($0.sessions.keys).union($0.starting) } }
  var count: Int { state.withLock { $0.sessions.count + $0.starting.count } }

  func session(_ id: Int) -> JobSession? { state.withLock { $0.sessions[id] } }

  /// Starts a task's session and its first turn.
  func start(_ spec: JobSpec) async throws(Failure) {
    let room = state.withLock { state in
      guard state.sessions.count + state.starting.count < Self.cap, state.sessions[spec.id] == nil else {
        return false
      }
      state.starting.insert(spec.id)
      return true
    }
    guard room else { throw .full }
    let session: JobSession
    do {
      session = try await make(spec) { [weak self] session in self?.left(session) }
    } catch {
      _ = state.withLock { $0.starting.remove(spec.id) }
      leaving(spec.id, false)
      throw .couldntStart((error as? BrainFailure)?.words ?? "it couldn't be made")
    }
    // A Stop or sleep that came while it was made wins: the session ends at once.
    let kept = state.withLock { state in
      guard state.starting.remove(spec.id) != nil else { return false }
      state.sessions[spec.id] = session
      return true
    }
    guard kept else {
      await session.end()
      leaving(spec.id, false)
      return
    }
    await session.begin()
  }

  /// Passes the owner's words to a task. False if it isn't running.
  @discardableResult
  func tell(_ id: Int, _ words: String) async -> Bool {
    guard let session = session(id) else { return false }
    await session.tell(words)
    return true
  }

  /// The owner's clicked answer for a task. False if it isn't running.
  @discardableResult
  func answer(_ id: Int, _ choice: String) async -> Bool {
    guard let session = session(id) else { return false }
    await session.answer(choice)
    return true
  }

  /// Claude Code's hook said something for a task (plan 31). The caller sends notices in order, one at a time.
  func heard(_ id: Int, _ meaning: HookNotice.Meaning) async {
    await session(id)?.heard(meaning)
  }

  /// The running tasks, for the hook's notices: their ids, apps and app processes. Research sessions have no app.
  var hookTasks: [HookDesk.Running] {
    state.withLock { Array($0.sessions.values) }.filter { $0.spec.research == nil }.map { session in
      let spec = session.spec
      return HookDesk.Running(
        id: spec.id, bundleID: spec.bundleID, appName: spec.app,
        pid: Apps.running(named: spec.bundleID ?? spec.app)?.pid)
    }
  }

  /// A card's Stop: the task's step halts and its question is cancelled at once and locally, then its session
  /// ends.
  func halt(_ id: Int) {
    guard let session = session(id) else { return }
    session.stop.stop()
    session.host.halt()
    Task { await self.end(id) }
  }

  /// Ends one task's session.
  func end(_ id: Int) async {
    let session = state.withLock { state in
      state.starting.remove(id)
      return state.sessions.removeValue(forKey: id)
    }
    await session?.end()
    leaving(id, false)
  }

  /// Esc twice, Stop or sleep, first: every task's step halts and its confirm is cancelled, at once and locally,
  /// before the sessions end.
  func haltAll() {
    for session in state.withLock({ Array($0.sessions.values) }) {
      session.stop.stop()
      session.host.halt()
    }
  }

  /// Esc twice, Stop or sleep: every session ends, and any start under way is dropped. Each session's stop controller
  /// flips first, at once and locally.
  func endAll() async {
    let sessions = state.withLock { state in
      state.starting = []
      defer { state.sessions = [:] }
      return Array(state.sessions.values)
    }
    for session in sessions { session.stop.stop() }
    for session in sessions {
      await session.end()
      leaving(session.spec.id, false)
    }
  }

  /// A session ended. Only that session leaves: once a sleep forgets the board, ids start again, so a new task may
  /// have its id. A research that ends, however it ends, wakes the task that asked for it (plan 32).
  private func left(_ session: JobSession) {
    let byItself = state.withLock { state in
      guard state.sessions[session.spec.id] === session else { return false }
      state.sessions[session.spec.id] = nil
      return true
    }
    if byItself { leaving(session.spec.id, true) }
    guard let ask = session.spec.research else { return }
    let words = researched(session.spec, session.host.task?.research?.saved == true)
    guard let asker = ask.askedBy else { return }
    Task { await self.session(asker)?.learnt(words) }
  }
}

/// The owner's own input, for the background tasks (plan 30): it pauses each task's step under way at once, and
/// starts the idle wait again. Called from the input tap's thread, so it only flips the stop controllers and notes
/// the time.
nonisolated final class TaskPauses: Sendable {
  let idle: OwnerIdle
  private let stops = Mutex<[Int: StopController]>([:])

  init(idle: OwnerIdle = OwnerIdle()) {
    self.idle = idle
  }

  func add(_ id: Int, _ stop: StopController) { stops.withLock { $0[id] = stop } }

  /// Removes a task's controller, only if it is still that one: a new task may have its id once a sleep forgets the
  /// board.
  func remove(_ id: Int, _ stop: StopController) {
    stops.withLock { stops in
      guard stops[id] === stop else { return }
      stops[id] = nil
    }
  }

  /// The owner's input pauses every task's step.
  func input() {
    for stop in stops.withLock({ Array($0.values) }) { stop.userInput() }
  }
}

/// The tasks' plan usage, shared by their sessions (plan 30): told on the island once, and named in each turn note
/// after that.
nonisolated final class TaskUsage: Sendable {
  /// Each maker's plan has a limit of its own.
  private let watches = Mutex<[String: UsageWatch]>([:])

  /// Notes a session's usage; true the first time it is high.
  func note(_ usage: PlanUsage, maker: String) -> Bool {
    watches.withLock { $0[maker, default: UsageWatch()].note(usage) }
  }

  /// The turn note's line, once usage is high: the most used plan's.
  var line: String? {
    let told = watches.withLock { $0.filter(\.value.told) }
    guard let (maker, watch) = told.max(by: { $0.value.highest < $1.value.highest }) else { return nil }
    let percent = Int((watch.highest * 100).rounded())
    let used = percent > 0 ? "\(percent) % of" : "most of"
    return "Usage: background tasks have used \(used) the user's \(maker) limit; say so before starting another."
  }
}

/// High plan usage across every session (plan 30): told once, at 80 % or a warning, so the owner knows tasks are
/// using their plan. Pure, so it is tested.
nonisolated struct UsageWatch: Sendable, Equatable {
  static let high = 0.8
  private(set) var told = false
  private(set) var highest: Double = 0

  /// Notes a session's usage; true the first time it is high.
  mutating func note(_ usage: PlanUsage) -> Bool {
    let used = usage.highest
    highest = max(highest, used)
    guard !told, used >= Self.high || usage.status == .warning || usage.status == .rejected else { return false }
    told = true
    return true
  }
}
