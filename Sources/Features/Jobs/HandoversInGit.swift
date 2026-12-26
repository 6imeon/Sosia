import Brain
import Foundation

/// What Sosia itself does with Git for a job handed over: versions of what it made (plan 88), and care for a repository of
/// the owner's (plan 90).
nonisolated extension Handovers {
  /// How a project that isn't Sosia's stands.
  enum OwnersWork: Equatable {
    /// The folder has no repository of its own, or it can't be read.
    case unknown
    /// Nothing is committed in it yet.
    case nothingCommitted
    /// Everything is committed, or all that isn't is what they weren't asked about. With where it stands when Sosia could
    /// commit there: it is on a branch, and all that isn't committed is the agent's.
    case settled(String?)
    /// Something of theirs isn't committed.
    case uncommitted

    var head: String? { if case .settled(let head) = self { head } else { nil } }
  }

  func ownersWork(in folder: URL) async -> OwnersWork {
    guard let look = await Repository.look(folder) else { return .unknown }
    guard look.commit != nil else { return .nothingCommitted }
    if look.isClean { return .settled(look.head) }
    // As the last job left it: they said then that it could work there, or all of it is the agent's.
    guard let last = records.all.first(where: { PastProject.isSame($0.folder, folder) }),
      last.left == look.fingerprint
    else { return .uncommitted }
    return .settled(last.standing == look.head ? look.head : nil)
  }

  /// What isn't committed there, for Sosia to commit first when the owner wants a commit from an agent that can't make one.
  /// Nil when there is nothing, or it can't.
  func waiting(in folder: URL) async -> Repository.Look? {
    guard let look = await Repository.look(folder), look.branch != nil, !look.isClean else { return nil }
    return look
  }

  /// Commits that, as the owner said yes to it, so that what the agent does next is a version of its own.
  func commitFirst(_ look: Repository.Look, _ work: HandedWork) async throws(Failure) -> String {
    let words = "What was there before \(work.agent.name)"
    guard let head = await Repository.commitWhatIsThere(work.folder, words, fingerprint: look.fingerprint) else {
      throw Failure(
        words:
          "failed: what is there changed meanwhile, or Git couldn't commit it, so nothing was started. Ask them again")
    }
    return head
  }

  /// Keeps what a run that is over has made, finished or not.
  func keepVersion(_ id: Int, _ last: String = "") {
    guard let job = desk.current.job(id: id), let work = job.work, work.hasBegun, work.isMade, !work.agent.commitsItself
    else { return }
    let words = Self.message(job.title, work, last)
    Task { [keep] in _ = await keep(work.folder, words) }
  }

  /// Makes a commit the agent asked for, under its own words, and gives what it is told.
  func commit(_ id: Int, _ message: String, isStopped: @escaping @Sendable () -> Bool) async -> String {
    guard let work = desk.current.job(id: id)?.work, !isStopped() else { return "It was stopped." }
    let failed = "Nothing was committed: Git couldn't. Go on, and say so at the end."
    if work.isMade { return await keep(work.folder, message) ? "Committed." : failed }
    guard work.wantsCommit else {
      return "Nothing was committed: the owner hasn't asked for that. At the end, say that they can."
    }
    guard let standing = work.standing else {
      return "Nothing was committed: it is on no branch, or something of the owner's isn't committed. Go on without it."
    }
    switch await Repository.commit(work.folder, message, since: standing, isStopped: isStopped) {
    case .nothingNew: return "There was nothing new to commit."
    case .failed: return failed
    case .done:
      let head = await Repository.look(work.folder)?.head
      _ = try? desk.change { board throws(JobBoard.Failure) in
        board.handed(id) { ($0.standing, $0.commits) = (head, $0.commits + 1) }
      }
      return "Committed."
    }
  }

  /// What changed, as the agent put it at its end, for one that had no commit made of it. Its first sentence is the first
  /// line. Without such words, the job's name and the steps it did.
  static func message(_ title: String, _ work: HandedWork, _ words: String = "") -> String {
    let words = plain(words)
    if words.split(separator: " ").count > 2 {
      let end = words.firstRange(of: #/[.!?](\s|$)/#)
      let first = end.map { String(words[..<$0.lowerBound]) } ?? words
      let rest = end.map { words[$0.upperBound...].trimmingCharacters(in: .whitespaces) } ?? ""
      guard first.count <= 72 else { return JobBoard.cut(first, 72) + "\n\n" + words }
      return rest.isEmpty ? first : first + "\n\n" + rest
    }
    let done = work.steps.filter { $0.state == .done }.map { "- \($0.name)" }
    return ([title] + (done.isEmpty ? [] : [""] + done)).joined(separator: "\n")
  }

  /// Notes how the owner's own project was left, so what is the agent's there is known next time.
  func noteHowItIs(_ work: HandedWork, hasCommitted: Bool = false) async {
    guard !work.isMade else { return }
    let look = await Repository.look(work.folder)
    let standing = hasCommitted ? look?.head : work.standing
    records.change(work.folder) { ($0.left, $0.standing) = (look?.fingerprint, standing) }
  }

  /// Sosia's own part once the agent is done, and what it adds to the agent's last words: how the commit went, and which
  /// branch it is on.
  func wrapUp(
    _ job: Job, _ work: HandedWork, _ words: String, isStopped: @escaping @Sendable () -> Bool
  ) async -> (words: String, hasCommitted: Bool) {
    if work.commitsForOwner {
      let commit = await commitForOwner(job, work, words, isStopped)
      if commit.isSettled { records.change(work.folder) { $0.wantsCommit = nil } }
      return (commit.words, commit.isSettled)
    }
    guard let branch = work.branch else { return ("", false) }
    if work.isMade, !work.agent.commitsItself, await !keep(work.folder, Self.message(job.title, work, words)) {
      return ("It couldn’t be committed to the branch \(branch): it is only in the folder.", false)
    }
    return ("It’s on the branch \(branch).", false)
  }

  private func commitForOwner(
    _ job: Job, _ work: HandedWork, _ words: String, _ isStopped: @escaping @Sendable () -> Bool
  ) async -> (words: String, isSettled: Bool) {
    guard let standing = work.standing else {
      return ("Sosia didn’t commit it: it is on no branch, or something of yours wasn’t committed.", false)
    }
    let message = Self.message(job.title, work, words)
    let name = work.agent.name
    return switch await Repository.commit(work.folder, message, since: standing, isStopped: isStopped) {
    case .done: (work.commits > 0 ? "\(name) committed it, and Sosia the rest." : "Sosia committed it.", true)
    case .nothingNew: (work.commits > 0 ? "\(name) committed it." : "There was nothing to commit.", true)
    case .failed: (work.commits > 0 ? "\(name) committed only part of it." : "Sosia couldn’t commit it.", false)
    }
  }

  /// What the card adds when a run ended before it was done.
  static func unfinished(_ work: HandedWork) -> String {
    let words = [
      work.branch.map { "It’s on the branch \($0)." },
      work.commitsForOwner ? work.commits > 0 ? "Part of it is committed." : "Nothing is committed." : nil,
    ]
    return words.compactMap { $0 }.joined(separator: " ")
  }
}
