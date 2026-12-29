import AXKit
import Brain
import Foundation
import Safety
import Synchronization

/// The background tasks' sessions (plan 30), at most three at once, and the research sessions beside them, three more
/// (plan 55). The conductor starts, tells, answers and stops them; Esc twice and Stop end every one, but ask about the
/// jobs handed over (plan 104). They run on while Sosia sleeps (plan 37). A session that ends by itself (done, failed) leaves.
nonisolated final class JobRunner: Sendable {
  /// Tasks at once: they share the mouse and keyboard.
  static let taskCap = 3
  /// Research at once: each is a program of its own and uses the owner's plan. The rest wait their turn (plan 55).
  static let researchCap = 3

  enum Failure: Error, Equatable {
    case full
    /// Stop came first.
    case stopped
    case couldntStart(String)

    var words: String {
      switch self {
      case .full: "busy: three tasks are running already; wait for one to finish, or stop one"
      case .stopped: "stopped: the user pressed Stop"
      case .couldntStart(let why): "unavailable: the task's session didn't start: \(why)"
      }
    }
  }

  /// Makes a task's session: its brain, host and stop controller. Tests give fakes.
  typealias Make = @Sendable (JobSpec, _ ended: @escaping @Sendable (JobSession) -> Void) async throws -> JobSession

  private struct State {
    var sessions: [Int: JobSession] = [:]
    /// Starts under way, so a fourth can't slip in while three are being made.
    var starting: [Int: JobSpec] = [:]
    /// Research waiting its turn, in the order it was asked for (plan 55).
    var waiting: [JobSpec] = []

    /// What runs or is being made.
    private var active: [JobSpec] { sessions.values.map(\.spec) + starting.values }
    var hasRoomForTask: Bool { active.count { $0.research == nil } < JobRunner.taskCap }

    /// Whether this research may start now. Each rewrites its app's whole guide, so one app has one at a time.
    func hasRoom(for ask: ResearchAsk) -> Bool {
      let asks = active.compactMap(\.research)
      return asks.count < JobRunner.researchCap && !asks.contains { $0.key == ask.key }
    }

    /// Takes the research that can start now from what waits, and marks it as starting.
    mutating func takeReady() -> [JobSpec] {
      var ready: [JobSpec] = []
      var left: [JobSpec] = []
      for spec in waiting {
        guard let ask = spec.research, hasRoom(for: ask) else {
          left.append(spec)
          continue
        }
        starting[spec.id] = spec
        ready.append(spec)
      }
      waiting = left
      return ready
    }
  }

  /// How a research session ended (plan 32), or that it never started (plan 55).
  enum ResearchEnd: Sendable, Equatable {
    case ended(saved: Bool)
    /// It waited its turn and never ran: it was stopped, or the task that asked for it ended.
    case dropped
    /// It waited its turn, and then its session couldn't be made.
    case couldntStart
  }

  private let state = Mutex(State())
  private let make: Make
  /// The jobs handed over to coding agents (plan 87). They have no session here, but are told, stopped and counted as such.
  let handovers: Handovers?
  /// Called when a research session ends, however it ends (plan 32). It gives what the task that asked is told.
  private let researched: @Sendable (JobSpec, ResearchEnd) -> String
  /// Told after a session leaves, with its id and whether it ended by itself rather than being stopped (plan 37).
  private let leaving: @Sendable (_ id: Int, _ byItself: Bool) -> Void

  init(
    researched: @escaping @Sendable (JobSpec, ResearchEnd) -> String = { _, _ in "" },
    leaving: @escaping @Sendable (_ id: Int, _ byItself: Bool) -> Void = { _, _ in }, handovers: Handovers? = nil,
    make: @escaping Make
  ) {
    self.handovers = handovers
    self.researched = researched
    self.leaving = leaving
    self.make = make
  }

  var running: [Int] { state.withLock { $0.sessions.keys.sorted() } }
  /// What runs on while Sosia sleeps (plan 37): what has a session, one being made, or waits its turn for one.
  var ids: Set<Int> {
    let handed = handovers?.ids ?? []
    return state.withLock { Set($0.sessions.keys).union($0.starting.keys).union($0.waiting.map(\.id)).union(handed) }
  }
  var hasRoomForTask: Bool { state.withLock { $0.hasRoomForTask } }
  /// Whether this is a research that runs, is being made or waits its turn.
  func isResearch(_ id: Int) -> Bool {
    state.withLock { state in
      let spec = state.sessions[id]?.spec ?? state.starting[id] ?? state.waiting.first { $0.id == id }
      return spec?.research != nil
    }
  }

  func session(_ id: Int) -> JobSession? { state.withLock { $0.sessions[id] } }

  /// Starts a session and its first turn. A task needs room; research with none waits its turn, starts by itself, and
  /// gives false. `isHalted` is read with the runner locked: Stop flips it before `haltAll` takes that lock, so a
  /// start racing Stop is refused here or dropped there. `starting` is called once it has its place, before its
  /// session is made.
  @discardableResult
  func start(
    _ spec: JobSpec, isHalted: @Sendable () -> Bool = { false }, starting: @Sendable () -> Void = {}
  ) async throws(Failure) -> Bool {
    var ready = try state.withLock { state throws(Failure) -> [JobSpec] in
      guard !isHalted() else { throw .stopped }
      if spec.research != nil {
        // Behind any that wait, so a new one never takes their turn.
        state.waiting.append(spec)
        return state.takeReady()
      }
      guard state.hasRoomForTask else { throw .full }
      state.starting[spec.id] = spec
      return [spec]
    }
    let starts = ready.contains { $0.id == spec.id }
    ready.removeAll { $0.id == spec.id }
    launchWaited(ready)
    guard starts else { return false }
    starting()
    try await launch(spec)
    return true
  }

  /// Something left: what waited and now has room starts (plan 55).
  private func startWaiting() {
    launchWaited(state.withLock { $0.takeReady() })
  }

  private func launchWaited(_ specs: [JobSpec]) {
    for spec in specs {
      Task {
        do { try await self.launch(spec, waited: true) } catch { self.tellAsker(spec, .couldntStart) }
      }
    }
  }

  /// Makes the session of a spec marked as starting, and begins it. One that `waited` and can't start ended by itself:
  /// its card stays for the owner to see (plan 37).
  private func launch(_ spec: JobSpec, waited: Bool = false) async throws(Failure) {
    let session: JobSession
    do {
      session = try await make(spec) { [weak self] session in self?.left(session) }
    } catch {
      let wasWanted = state.withLock { $0.starting.removeValue(forKey: spec.id) } != nil
      leaving(spec.id, waited && wasWanted)
      startWaiting()
      throw .couldntStart((error as? BrainFailure)?.words ?? "it couldn't be made")
    }
    // A Stop or sleep that came while it was made wins: the session ends at once.
    let kept = state.withLock { state in
      guard state.starting.removeValue(forKey: spec.id) != nil else { return false }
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

  /// Where a job handed over is looked after. Nil for a task of Sosia's own, or one that isn't at work.
  private func handed(_ id: Int) -> Handovers? { handovers?.ids.contains(id) == true ? handovers : nil }

  /// Passes the owner's words to a task. False if it isn't running.
  @discardableResult
  func tell(_ id: Int, _ words: String) async -> Bool {
    if let handovers = handed(id) { return handovers.tell(id, words) }
    guard let session = session(id) else { return false }
    await session.tell(words)
    return true
  }

  /// Passes on what Sosia put together from the talk, once the owner has said yes to it (plan 103). False if it isn't
  /// running.
  func send(_ id: Int, _ words: String) async -> Bool {
    if let handovers = handed(id) { return handovers.send(id, words) }
    guard let session = session(id) else { return false }
    await session.tell(words, areOwners: false)
    return true
  }

  /// The owner's clicked answer for a task. False if it isn't running.
  @discardableResult
  func answer(_ id: Int, _ choice: String) async -> Bool {
    guard let session = session(id) else { return false }
    await session.answer(choice)
    return true
  }

  /// A coding program's hook said something for a task (plan 31). The caller sends notices in order, one at a time.
  func heard(_ id: Int, _ notice: HookNotice) async {
    await session(id)?.heard(notice)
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
  /// ends. One still being made, or waiting its turn, never runs.
  func halt(_ id: Int) {
    if let handovers = handed(id) { return handovers.halt(id) }
    let dropped = drop(id)
    if let session = session(id) {
      session.stop.stop()
      session.host.halt()
    }
    Task { await self.end(id, dropped: dropped) }
  }

  /// Ends one task's session, or the start or the wait for one.
  func end(_ id: Int) async {
    if let handovers = handed(id) { return handovers.halt(id) }
    await end(id, dropped: drop(id))
  }

  private func end(_ id: Int, dropped: JobSpec?) async {
    await state.withLock { $0.sessions.removeValue(forKey: id) }?.end()
    if let dropped { tellAsker(dropped, .dropped) }
    dropAsked(by: id)
    leaving(id, false)
    startWaiting()
  }

  /// A task is over: research it asked for that still waits has no one to read it.
  private func dropAsked(by id: Int) {
    let dropped = state.withLock { state in
      let asked = state.waiting.filter { $0.research?.askedBy == id }
      state.waiting.removeAll { $0.research?.askedBy == id }
      return asked
    }
    for spec in dropped { tellAsker(spec, .dropped) }
  }

  /// Takes back a start under way, or a wait. Gives the research that waited: nothing else says that it is over.
  private func drop(_ id: Int) -> JobSpec? {
    state.withLock { state in
      state.starting[id] = nil
      guard let index = state.waiting.firstIndex(where: { $0.id == id }) else { return nil }
      return state.waiting.remove(at: index)
    }
  }

  /// Esc twice, Stop or sleep, first: every task's step halts and its confirm is cancelled, at once and locally,
  /// before the sessions end. What is being made or waits its turn is dropped, so none starts as they leave.
  /// `sparingHanded` leaves the jobs handed over at work: the owner is asked about them (plan 104).
  func haltAll(sparingHanded: Bool = false) {
    if !sparingHanded { handovers?.haltAll() }
    let sessions = state.withLock { state in
      state.starting = [:]
      state.waiting = []
      return Array(state.sessions.values)
    }
    for session in sessions {
      session.stop.stop()
      session.host.halt()
    }
  }

  /// Esc twice, Stop or sleep: every session ends, and any start under way is dropped. Each session's stop controller
  /// flips first, at once and locally.
  func endAll() async {
    let sessions = state.withLock { state in
      state.starting = [:]
      state.waiting = []
      defer { state.sessions = [:] }
      return Array(state.sessions.values)
    }
    for session in sessions { session.stop.stop() }
    for session in sessions {
      await session.end()
      leaving(session.spec.id, false)
    }
  }

  /// A session ended. A research that ends, however it ends, wakes the task that asked for it (plan 32).
  private func left(_ session: JobSession) {
    let byItself = state.withLock { state in
      guard state.sessions[session.spec.id] === session else { return false }
      state.sessions[session.spec.id] = nil
      return true
    }
    if byItself {
      dropAsked(by: session.spec.id)
      leaving(session.spec.id, true)
    }
    tellAsker(session.spec, .ended(saved: session.host.hasSavedGuide))
    startWaiting()
  }

  /// A research is over: the task that asked for it is told.
  private func tellAsker(_ spec: JobSpec, _ end: ResearchEnd) {
    guard let ask = spec.research else { return }
    let words = researched(spec, end)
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

  /// Removes a task's controller, only if it is still that one.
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
