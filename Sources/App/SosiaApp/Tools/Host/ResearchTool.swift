import AXKit
import Brain
import Foundation

/// Research, and the guide it saves (plan 32).
nonisolated extension SosiaToolHost {
  /// Starts a research session about an app, or gives the pages its guide came from. A task's research wakes it
  /// with the guide when it ends.
  func research(_ args: ToolArgs) async throws -> ToolResult {
    let action = try args.required("action", of: ResearchAction.self)
    let app = try args.requiredString("app")
    guard let researcher = parts.researcher else { throw Failure(Researcher.Failure.unavailable.words) }
    let running = Apps.running(named: app)
    let bundleID =
      parts.bundleFor.map { $0(app) } ?? running?.bundleID
      ?? parts.hands?.launcher.find(app).flatMap { Bundle(url: $0)?.bundleIdentifier }
    // A website goes by its host, so its guide is found again when that site is in front.
    let name = running?.name ?? (bundleID == nil ? Whiteboards.siteName(app) : nil) ?? app
    switch action {
    case .sources:
      guard let guide = researcher.guides.read(bundleID: bundleID, app: name) else {
        return .text("There's no guide for \(name) yet.")
      }
      return .text(GuideWords.sources(guide))
    case .start:
      if let halt = parts.stop.halted { return .notDone(halt.words) }
      let question = try args.requiredString("question")
      try Self.checkResearchQuestion(question)
      do {
        let begun = try await researcher.start(
          question: question, app: name, bundleID: bundleID, askedBy: task?.job, isHalted: isHalted)
        let name = begun.job.app
        let updates =
          begun.updates.map {
            "There is a guide from \(GuideWords.date($0)): this brings it up to date, in its place. "
          } ?? ""
        let after =
          task == nil
          ? "Its card ticks when the guide is saved; a task in \(name) then reads it, and so do you when \(name) is in "
            + "front."
          : "You get the guide in a message when it ends; until then report waiting_on_app and end your turn."
        let how =
          begun.waits
          ? "waits its turn about \(name): it starts by itself when another research finishes, so don't start it again "
            + "or ask the user to. "
          : "started about \(name): it reads the web on its own, in a session of its own. "
        let lender = begun.lentBy.map { "It uses \($0), as the owner's model can't search the web: tell them. " } ?? ""
        return .text("ok: research \(begun.job.name) " + how + updates + lender + after)
      } catch {
        if error == .stopped, let halt = parts.stop.halted { return .notDone(halt.words) }
        throw Failure(error.words)
      }
    }
  }

  /// A research question is about the app, in words: no web address, so a quiet session fetches no page the owner
  /// never chose (opening a link asks), and short.
  static func checkResearchQuestion(_ question: String) throws {
    guard question.count <= JobBoard.stepLimit else {
      throw Failure("too_long: the question is at most \(JobBoard.stepLimit) characters")
    }
    let address = #"[A-Za-z][A-Za-z0-9+.-]*://|www\.|[A-Za-z0-9-]+\.[A-Za-z]{2,}/"#
    guard question.range(of: address, options: .regularExpression) == nil else {
      throw Failure("bad_args: the question names no web address; ask about the app in words")
    }
  }

  /// A research session's guide, saved whole (plan 32).
  func saveGuide(_ call: ToolCall, _ research: ResearchRole) -> ToolResult {
    // Nothing is written after Stop.
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    do {
      guard let names = ToolSchemas.argumentNames["save_guide"] else { return .error("unknown_tool: save_guide") }
      let args = try ToolArgs(call.arguments, known: names)
      let text = try args.requiredString("text")
      let sources = try args.strings("sources") ?? []
      let guide = try research.save(text: text, sources: sources)
      return .text(
        "ok: the guide for \(guide.app) is saved (\(guide.text.count) characters, \(guide.sources.count) pages). Now "
          + "report done, with a short step on what it covers.")
    } catch let failure as AppGuides.Failure {
      return .error(failure.words)
    } catch {
      return .error(Failure.words(error))
    }
  }
}
