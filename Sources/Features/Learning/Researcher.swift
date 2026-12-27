import Foundation
import Synchronization

/// Starts research sessions (plan 32): quiet web research about one app, in a session of its own, shown as a card
/// beside the island. Several run at once and the rest wait their turn in the runner (plan 55). The conductor and the
/// tasks share it.
nonisolated final class Researcher: Sendable {
  let guides: AppGuides
  private let desk: JobDesk
  /// Set once the runner is made: the runner makes the tasks' hosts, which hold this.
  private let runner = Mutex<JobRunner?>(nil)
  /// The connection each running session borrowed, by its card, as the owner's own can't search the web (plan 51).
  private let lenders = Mutex<[Int: String]>([:])

  enum Failure: Error, Equatable {
    case unavailable
    case board(String)
    case stopped
    case couldntStart(String)

    var words: String {
      switch self {
      case .unavailable: "unavailable: research can't start here"
      case .stopped: JobRunner.Failure.stopped.words
      case .board(let words), .couldntStart(let words): words
      }
    }
  }

  init(guides: AppGuides = .standard, desk: JobDesk) {
    self.guides = guides
    self.desk = desk
  }

  func attach(_ runner: JobRunner) {
    self.runner.withLock { $0 = runner }
  }

  /// A research that has started, or waits its turn.
  struct Begun: Sendable, Equatable {
    var job: Job
    var waits: Bool
    /// The connection it borrowed to read the web. One that waits borrows when it starts; its card says so then.
    var lentBy: String?
    /// When the guide it brings up to date was written; nil for an app's first.
    var updates: Date?
  }

  /// Puts a research card on the board and starts its session, or has it wait its turn. `askedBy` is the task that
  /// asked, woken with the guide when the research ends; nil for the conductor.
  @discardableResult
  func start(
    question: String, app: String, bundleID: String?, askedBy: Int?, isHalted: @Sendable () -> Bool = { false }
  ) async throws(Failure) -> Begun {
    guard let runner = runner.withLock({ $0 }) else { throw .unavailable }
    let (key, app) = guides.place(bundleID: bundleID, app: app)
    let updates = guides.read(bundleID: bundleID, app: app)?.saved
    let ask = ResearchAsk(question: question, askedBy: askedBy, key: key)
    let job: Job
    do throws(JobBoard.Failure) {
      job = try desk.change { board throws(JobBoard.Failure) in
        try board.start(
          title: "Research: \(question)", app: app, bundleID: bundleID, startedBy: "", queued: true)
      }
    } catch {
      throw .board(error.words)
    }
    let spec = JobSpec(
      id: job.id, title: job.title, app: job.app, bundleID: bundleID, words: "", research: ask)
    do throws(JobRunner.Failure) {
      let desk = desk
      let starts = try await runner.start(spec, isHalted: isHalted) {
        _ = try? desk.change { board throws(JobBoard.Failure) in try board.update(spec.name, state: .working) }
      }
      return Begun(job: job, waits: !starts, lentBy: lenders.withLock { $0[job.id] }, updates: updates)
    } catch {
      if error == .stopped {
        desk.remove(job.id)
        throw .stopped
      }
      didntStart(job.name, telling: false)
      throw .couldntStart(error.words)
    }
  }

  /// A session is made and about to read: its card says so, and with whose connection. Gives its spec with the guide
  /// the app has now, which one before it may have just saved, and any under its other name, to be made one.
  func beginReading(_ spec: JobSpec, lentBy: String?) -> JobSpec {
    lenders.withLock { $0[spec.id] = lentBy }
    _ = try? desk.change { board throws(JobBoard.Failure) in
      try board.update(spec.name, step: lentBy.map { "Reading the web with \($0)" }, state: .working)
    }
    var spec = spec
    if let key = spec.research?.key {
      let had = [guides.read(key)].compactMap { $0 } + guides.others(than: key, app: spec.app)
      spec.guide = had.isEmpty ? nil : had.map(GuideWords.fenced).joined(separator: "\n\n")
    }
    return spec
  }

  /// A research is over, or never started. Gives what the task that asked is told: the guide, if this session saved
  /// one, or that there is none.
  func researched(_ spec: JobSpec, _ end: JobRunner.ResearchEnd) -> String {
    lenders.withLock { $0[spec.id] = nil }
    switch end {
    case .ended: break
    case .dropped:
      _ = try? desk.change { board throws(JobBoard.Failure) in try board.stop(spec.name) }
    // The owner was told it would start by itself, so its failure is news.
    case .couldntStart: didntStart(spec.name, telling: true)
    }
    guard let ask = spec.research else { return "" }
    return GuideWords.researched(app: spec.app, guide: guides.read(ask.key), saved: end == .ended(saved: true))
  }

  /// Whether this card is a research that runs or waits its turn.
  func isResearching(_ id: Int) -> Bool { runner.withLock { $0 }?.isResearch(id) == true }

  private func didntStart(_ name: String, telling: Bool) {
    _ = try? desk.change(telling: telling) { board throws(JobBoard.Failure) in
      try board.update(name, step: JobWords.didntStart, state: .failed)
    }
  }
}

/// A research session's host (plan 32): the guide it writes, and whether it saved one.
nonisolated final class ResearchRole: Sendable {
  let key: String
  let app: String
  let guides: AppGuides
  private let savedGuide = Mutex(false)
  /// The guides under the app's other name when the session began. It was given them, so the one it saves has their lines.
  private let others: [AppGuides.Guide]

  init(key: String, app: String, guides: AppGuides) {
    others = guides.others(than: key, app: app)
    self.key = key
    self.app = app
    self.guides = guides
  }

  var saved: Bool { savedGuide.withLock { $0 } }

  /// Writes the whole guide, from the research session's `save_guide`.
  func save(text: String, sources: [String]) throws(AppGuides.Failure) -> AppGuides.Guide {
    let guide = try guides.save(key: key, app: app, text: text, sources: sources)
    savedGuide.withLock { $0 = true }
    guides.setAside(others)
    return guide
  }
}

/// The `research` tool's actions (plan 32).
nonisolated enum ResearchAction: String, Sendable, CaseIterable {
  case start, sources
}
