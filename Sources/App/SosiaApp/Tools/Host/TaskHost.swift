import AXKit
import AppKit
import Brain
import Foundation
import Hands
import Safety

/// A background task's own host: the owner's words it may act on, and its reports (plan 30).
nonisolated extension SosiaToolHost {
  /// A task's text needs the owner's words behind it: a quote of what they said, found in its record and in the
  /// text itself. Without them the step isn't refused: the owner is asked first, with a look at the text (plan 40).
  /// Returns why the owner is asked, or nil when their words back it.
  func ownerWordsGap(_ tool: String, _ args: ToolArgs) throws -> String? {
    guard let task else { return nil }
    let text: String?
    if tool == "type" {
      text = try args.string("text")
    } else if tool == "ui_act", try args.string("action") == "set_value" {
      text = try args.string("value")
    } else {
      return nil
    }
    // No text at all is refused by the tool itself.
    guard let text else { return nil }
    if let quote = try args.string("owner_words"), !quote.isEmpty, task.record.covers(quote),
      OwnerRecord.contains(text, quote)
    {
      return nil
    }
    return Self.notSaid(text)
  }

  /// A task's text goes through type: as a key it presses y, n or a digit, once, to answer a prompt, and never a
  /// character in a sequence. Other character keys aren't refused: the owner is asked first (plan 40).
  func taskKeysGap(_ tool: String, _ args: ToolArgs) throws -> String? {
    guard task != nil, tool == "key" else { return nil }
    if let sequence = try args.strings("sequence") {
      return try sequence.map(Self.chord).contains(where: \.typesCharacter) ? Self.keysNotSaid : nil
    }
    guard let keys = try args.string("keys") else { return nil }
    let chord = try Self.chord(keys)
    // A paste puts text in as typing does: the clipboard's, which the owner's words don't back.
    if chord.key == "v", chord.modifiers.contains(.cmd) { return Self.keysNotSaid }
    guard chord.typesCharacter else { return nil }
    let times = try args.int("repeat", in: 1...20, default: 1)
    return chord.answersPrompt && times == 1 && !state.withLock({ $0.keyedLast }) ? nil : Self.keysNotSaid
  }

  /// Why the owner is asked before a task types text their words don't back, with its first words.
  static func notSaid(_ text: String) -> String {
    firstLine(text).map { "you didn't say this text: “\($0)”" } ?? "you didn't say this text"
  }

  /// The text's first non-empty line, cut at 60 characters.
  static func firstLine(_ text: String) -> String? {
    let line =
      text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }
      .first { !$0.isEmpty } ?? ""
    guard !line.isEmpty else { return nil }
    return line.count > 60 ? String(line.prefix(60)) + "…" : line
  }

  /// The confirm row shows only the summary, so an unbacked step's summary carries its text's first line, for the
  /// owner to see what they let through. Shown on the row only, never logged.
  static func withText(_ summary: String, _ action: ProposedAction) -> String {
    switch action.kind {
    case .type(let text), .setValue(let text): firstLine(text).map { "\(summary): “\($0)”" } ?? summary
    default: summary
    }
  }

  static let keysNotSaid = "you didn't ask for these keys"

  /// A task's step the owner's words don't back asks them first, whatever their settings let through (plan 40). A
  /// block still blocks.
  static func askingOwner(_ verdict: RiskVerdict, _ unbacked: String?, _ action: ProposedAction) -> RiskVerdict {
    guard let unbacked else { return verdict }
    switch verdict {
    case .block: return verdict
    case .confirm(let summary, let button, let reason):
      return .confirm(summary: withText(summary, action), button: button, reason: "\(reason); \(unbacked)")
    case .allow:
      let button =
        switch action.kind {
        case .key, .keys: "Press"
        default: "Type"
        }
      return .confirm(summary: withText(RiskRules.describe(action), action), button: button, reason: unbacked)
    }
  }

  /// The task has reported its end, so what it opened only to look at can go.
  func isTaskOver(_ task: TaskRole) -> Bool {
    parts.jobs.current.jobs.first { $0.id == task.job }?.state.isOpen != true
  }

  /// The task's own status on its card. It changes nothing in any app.
  func report(_ call: ToolCall, _ task: TaskRole) -> ToolResult {
    do {
      guard let names = ToolSchemas.argumentNames["report"] else { return .error("unknown_tool: report") }
      let args = try ToolArgs(call.arguments, known: names)
      let reported = try args.required("state", of: JobReportState.self)
      // A research session has no app to wait on and no question for the owner (plan 32).
      if let research = task.research {
        if reported == .waitingOnApp || reported == .needsYou {
          return .error("bad_args: a research session reports working, done or failed")
        }
        if reported == .done, !research.saved {
          return .error("not_saved: save the guide with save_guide first, or report failed")
        }
      }
      if reported == .done, let words = uncheckedWords() { return .error(words) }
      var (step, tell) = (try args.string("step"), try args.string("tell"))
      if reported == .done, let job = parts.diary.job(state.withLock { $0.job }), !job.isShownDone,
        job.doneCount >= JobDiary.worthALine
      {
        // Said by code, so a task's "done" can't hide it.
        let note = " (\(job.checkWords))"
        step = String((step ?? "Done").prefix(JobBoard.stepLimit - note.count)) + note
        tell = tell.map { String($0.prefix(JobBoard.tellLimit - note.count)) + note }
      }
      let question = try args.string("question")
      let answers = try args.strings("answers") ?? []
      let name = Job.name(id: task.job)
      let job = try parts.jobs.change(telling: true) { board throws(JobBoard.Failure) in
        switch reported {
        case .done: try board.finish(name, step: step, tell: tell)
        default:
          try board.update(
            name, step: step, state: Job.State(rawValue: reported.rawValue), question: question, answers: answers,
            tell: tell)
        }
      }
      switch job.state {
      case .needsYou:
        return .text("ok: the user sees your question on your card; end your turn, and their answer comes to you")
      case .waitingOnApp:
        return .text("ok: end your turn; Sosia wakes you when \(task.app) changes")
      case .done, .failed, .stopped:
        closeJob()
        return .text("ok: your task is \(job.state.words); end your turn")
      case .queued, .working:
        return .text("ok")
      }
    } catch let failure as JobBoard.Failure {
      return .error(failure.words)
    } catch {
      return .error(Failure.words(error))
    }
  }

  /// Brings an app to the front through Launch Services, which a background agent's `activate()` can't, and waits
  /// until it is there.
  static func bringForward(_ app: AppInfo) async {
    guard let url = NSRunningApplication(processIdentifier: app.pid)?.bundleURL else { return }
    do {
      _ = try await AppLauncher().open(app: url)
    } catch {
      log.error("couldn't bring an app forward: \(error.localizedDescription, privacy: .private)")
    }
  }
}
