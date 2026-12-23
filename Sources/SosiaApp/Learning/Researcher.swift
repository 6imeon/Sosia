import Foundation
import Synchronization

/// Starts research sessions (plan 32): quiet web research about one app, in a session of its own, shown as a card
/// beside the island. One at a time, inside the runner's cap of three. The conductor and the tasks share it.
nonisolated final class Researcher: Sendable {
  let guides: AppGuides
  private let desk: JobDesk
  /// Set once the runner is made: the runner makes the tasks' hosts, which hold this.
  private let runner = Mutex<JobRunner?>(nil)
  /// The research session running now, if any: set when its card is made, cleared when it ends or doesn't start.
  private let active = Mutex<Int?>(nil)
  private let lender = Mutex<String?>(nil)

  enum Failure: Error, Equatable {
    case unavailable
    case busy(String)
    case full
    case board(String)
    case couldntStart(String)

    var words: String {
      switch self {
      case .unavailable: "unavailable: research can't start here"
      case .busy(let app):
        "busy: research about \(app) is under way; one runs at a time. Wait for its card to tick, then ask again"
      case .full: JobRunner.Failure.full.words
      case .board(let words), .couldntStart(let words): words
      }
    }
  }

  init(guides: AppGuides = .standard, desk: JobDesk) {
    self.guides = guides
    self.desk = desk
  }

  /// The connection the running session borrowed, as the owner's own can't search the web (plan 51). One session runs
  /// at a time.
  var lentBy: String? { lender.withLock { $0 } }
  func setLender(_ name: String?) { lender.withLock { $0 = name } }

  func attach(_ runner: JobRunner) {
    self.runner.withLock { $0 = runner }
  }

  /// Puts a research card on the board and starts its session. `askedBy` is the task that asked, woken with the
  /// guide when the research ends; nil for the conductor.
  @discardableResult
  func start(question: String, app: String, bundleID: String?, askedBy: Int?) async throws(Failure) -> Job {
    guard let runner = runner.withLock({ $0 }) else { throw .unavailable }
    let key = AppGuides.key(bundleID: bundleID, app: app)
    let desk = desk
    let job = try active.withLock { active throws(Failure) -> Job in
      if let id = active { throw .busy(desk.current.job(id: id)?.app ?? app) }
      guard runner.count < JobRunner.cap else { throw .full }
      do throws(JobBoard.Failure) {
        let job = try desk.change { board throws(JobBoard.Failure) in
          try board.start(title: "Research: \(question)", app: app, bundleID: bundleID, startedBy: "")
        }
        active = job.id
        return job
      } catch {
        throw .board(error.words)
      }
    }
    let spec = JobSpec(
      id: job.id, title: job.title, app: job.app, bundleID: bundleID, words: "",
      research: ResearchAsk(question: question, askedBy: askedBy, key: key),
      guide: guides.read(key).map(GuideWords.fenced))
    do throws(JobRunner.Failure) {
      try await runner.start(spec)
    } catch {
      active.withLock { if $0 == job.id { $0 = nil } }
      _ = try? desk.change { board throws(JobBoard.Failure) in
        try board.update(job.name, step: JobWords.didntStart, state: .failed)
      }
      throw .couldntStart(error.words)
    }
    if let lentBy {
      // On its card, so the owner sees it whoever asked.
      _ = try? desk.change { board throws(JobBoard.Failure) in
        try board.update(job.name, step: "Reading the web with \(lentBy)")
      }
    }
    return job
  }

  /// A research session ended, however it ended: the next may start. Gives what the task that asked is told: the
  /// guide, if this session saved one, or that there is none.
  func researched(_ spec: JobSpec, saved: Bool) -> String {
    active.withLock { if $0 == spec.id { $0 = nil } }
    setLender(nil)
    guard let ask = spec.research else { return "" }
    return GuideWords.researched(app: spec.app, guide: guides.read(ask.key), saved: saved)
  }

  /// Whether this card is the research session running now.
  func isResearching(_ id: Int) -> Bool { active.withLock { $0 == id } }
}

/// A research session's host (plan 32): the guide it writes, and whether it saved one.
nonisolated final class ResearchRole: Sendable {
  let key: String
  let app: String
  let guides: AppGuides
  private let savedGuide = Mutex(false)

  init(key: String, app: String, guides: AppGuides) {
    self.key = key
    self.app = app
    self.guides = guides
  }

  var saved: Bool { savedGuide.withLock { $0 } }

  /// Writes the whole guide, from the research session's `save_guide`.
  func save(text: String, sources: [String]) throws(AppGuides.Failure) -> AppGuides.Guide {
    let guide = try guides.save(key: key, app: app, text: text, sources: sources)
    savedGuide.withLock { $0 = true }
    return guide
  }
}

/// The `research` tool's actions (plan 32).
nonisolated enum ResearchAction: String, Sendable, CaseIterable {
  case start, sources
}
