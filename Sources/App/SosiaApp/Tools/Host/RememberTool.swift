import Brain
import Foundation
import Safety

/// The notebook: the `remember` tool (plan 68).
nonisolated extension SosiaToolHost {
  // MARK: - The notebook (plan 68)

  /// Keeps or forgets one line of the owner's notebook. It lasts and steers later turns, so the owner always answers
  /// a question first, whatever the settings let through; with the notebook off, the same question turns it on.
  func remember(_ args: ToolArgs) async throws -> ToolResult {
    guard let notebook = parts.notebook, task == nil else { throw Failure("unavailable: there is no notebook here") }
    let (text, forget) = (try args.string("text"), try args.string("forget"))
    guard (text == nil) != (forget == nil) else { throw Failure("bad_args: give text to keep or forget, not both") }
    if let halt = parts.stop.halted { return .notDone(halt.words) }
    let mark = parts.stop.mark()
    do {
      let line: Notebook.Line
      let summary: String
      if let text {
        let because = try args.because()
        let context = safetyContext()
        // Passwords and card numbers aren't kept, as they are never typed.
        if case .block(let reason) = RiskRules.evaluate(ProposedAction(.type(text), because: because), context) {
          return .error("blocked: \(reason)")
        }
        let watch = try args.string("never")
        var new = Notebook.Line(
          kind: watch == nil ? .fact : .never, text: Notebook.oneLine(text), watch: watch,
          kept: Date.now.formatted(Notebook.day))
        new.fromScreen = because == .screen || Provenance.copiedRun(text, context) >= Self.screenRun
        line = try Notebook.ready(new, among: notebook.written)
        // What Return does comes first, then where the words came from, then the words.
        summary =
          (notebook.isOn ? "" : "Turn on the notebook. ") + (line.fromScreen ? "From the screen, not from you. " : "")
          + (line.watch.map { "Always ask before anything named “\($0)”: " } ?? "Remember: ") + line.text
      } else {
        guard notebook.isOn else {
          return .notDone("off: the owner's notebook is off, so there is nothing in it to use")
        }
        line = try notebook.book.line(saying: forget ?? "")
        summary = "Forget: " + line.text
      }
      let answer = await parts.broker.ask(
        summary: summary, button: text == nil ? "Forget" : "Remember", reason: "it lasts",
        actionHash: ActionHash.of(["remember", text == nil ? "forget" : "keep", line.id, line.watch ?? ""]), frame: nil)
      await parts.log.write(
        ActionLogEntry(
          kind: answer == .confirmed ? "act" : "cancelled", tool: "remember", risk: "confirm", confirm: answer.rawValue,
          result: answer.rawValue))
      guard answer == .confirmed else { return .notDone(Self.declined(answer)) }
      try parts.stop.check(mark)
      // If the model had all of it, it knows it all still: the next turn needn't say it again.
      let before = Notebook.note(notebook.lines)
      if text == nil { try notebook.remove(line) } else { try notebook.add(line) }
      let after = notebook.lines
      state.withLock { state in
        if state.given.notebook == before, before != nil || after.count <= 1 {
          state.given.notebook = Notebook.note(after)
        }
      }
      return .text(text == nil ? "forgotten" : "kept in the notebook, from now on")
    } catch let failure as Notebook.Failure {
      return .error(failure.words)
    } catch let halt as StopController.Halt {
      return .notDone(halt.words)
    }
  }
}
