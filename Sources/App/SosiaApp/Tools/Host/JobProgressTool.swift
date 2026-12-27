import Brain
import Foundation
import WidgetFacts

/// How a job handed over is going, for `task` look, ask and show (plan 102). It looks only: the job works on.
nonisolated extension SosiaToolHost {
  func progress(_ action: JobToolAction, _ args: ToolArgs) async throws -> ToolResult {
    let name = try args.requiredString("id")
    guard let job = parts.jobs.current.job(named: name) else { throw Failure(JobBoard.Failure.unknown(name).words) }
    guard let work = job.work else {
      throw Failure("bad_args: \(job.name) isn't a job handed over; the turn note has all there is about it")
    }
    switch action {
    case .ask: return try await askOnTheSide(try args.requiredString("question"), job, work)
    case .show: return try await showPicture(job, work)
    default: return came(await howItGoes(job, work), from: work.agent.name)
    }
  }

  /// Its notes, what it did, what was committed and what there is to see.
  private func howItGoes(_ job: Job, _ work: HandedWork) async -> String {
    async let commits = Repository.commits(work.folder, since: work.began ?? .now)
    async let newest = ProjectPicture.newest(in: work.folder)
    var lines = ["\(job.name) is \(job.state.words)" + (work.count.map { ", \($0) steps done" } ?? "")]
    if let step = job.step { lines.append("Step: \(step)") }
    if job.state == .working, let latest = work.acts.latest { lines.append("Now: \(latest.words(.now))") }
    lines += Self.said(work.notes)
    // Nil without Git, or when Sosia doesn't know when it began.
    if let made = await commits, work.began != nil {
      lines.append(
        made.isEmpty ? "Nothing committed since this run began." : "Committed since this run began, newest first:")
      lines += made.map { "- \($0)" }
    }
    if let picture = await newest {
      let age = AgentFace.length(Date.now.timeIntervalSince(picture.made))
      lines.append(
        "Newest picture in the project: \(picture.file.lastPathComponent), \(age) old. show puts it on a card.")
    }
    return lines.joined(separator: "\n")
  }

  private static func said(_ notes: [AgentNote]) -> [String] {
    notes.isEmpty
      ? ["It has said nothing of its work yet."]
      : ["It said, newest first:"] + notes.reversed().map { "- \($0.said(.now))" }
  }

  private func askOnTheSide(_ question: String, _ job: Job, _ work: HandedWork) async throws -> ToolResult {
    guard question.count <= JobBoard.stepLimit else { throw Failure("bad_args: ask something shorter") }
    guard job.state.isOpen, let handovers = parts.runner?.handovers else {
      throw Failure("not_running: \(job.name) isn't at work, so it can't be asked; look has what it said and did")
    }
    if let answer = await handovers.ask(job.id, question) {
      return came(
        answer, from: work.agent.name, limit: 1_500,
        note: "\nThat is its answer from just now. It was asked on the side: it works on and won't remember it.")
    }
    // The newest notes: it may have said something meanwhile.
    let now = parts.jobs.current.job(id: job.id)?.work ?? work
    return came(
      Self.said(now.notes).joined(separator: "\n"), from: work.agent.name,
      note:
        "\nIt didn't answer the question itself. These are its own notes: say how old they are, and don't guess more.")
  }

  private func showPicture(_ job: Job, _ work: HandedWork) async throws -> ToolResult {
    guard let newest = await ProjectPicture.newest(in: work.folder),
      let picture = await ProjectPicture.read(newest.file, made: newest.made)
    else { throw Failure("not_found: there is no picture in the project yet. ask can say when there will be one") }
    guard parts.stop.halted == nil, await parts.screen.picture(picture, job.title) else {
      throw Failure("not_shown: a card can't be shown now")
    }
    return .text(
      "ok: a card shows the user the newest picture in the project, “\(picture.name)”, \(picture.age). You can't see it, so "
        + "don't describe it.")
  }
}
