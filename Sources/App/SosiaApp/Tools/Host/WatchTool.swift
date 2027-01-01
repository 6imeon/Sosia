import AXKit
import Brain
import Eyes
import Foundation
import Safety
import WidgetFacts

nonisolated enum WatchAction: String, CaseIterable, Sendable { case start, look, finish }

/// The way to the one video that is followed (plan 119).
nonisolated struct WatchWays: Sendable {
  /// Sound comes with the Screen Recording permission.
  var isAllowed: @Sendable () -> Bool = { ScreenCapture.allowed }
  var start: @MainActor @Sendable (AppInfo) async -> WatchDesk.Begun = { _ in .failed("There is no watching here.") }
  var look: @MainActor @Sendable (String?) -> WatchDesk.Look? = { _ in nil }
  /// For the model, with each turn: that there is one, never what was said in it.
  var line: @MainActor @Sendable () -> String? = { nil }
  /// False when nothing was followed.
  var finish: @MainActor @Sendable () -> Bool = { false }
}

nonisolated extension SosiaToolHost {
  /// "Watch this with me", and what was said in it (plan 119).
  func watch(_ args: ToolArgs) async throws -> ToolResult {
    guard task == nil else { throw Failure("unavailable: only the conversation can watch") }
    let action = try args.required("action", of: WatchAction.self)
    // The owner's mouse and keys are for the video: they stop nothing here.
    if parts.stop.halted == .stopped { return .notDone(StopController.Halt.stopped.words) }
    switch action {
    case .start: return try await startWatching(args)
    case .look: return await lookAtVideo(try args.string("about"))
    case .finish:
      return await parts.screen.watch.finish()
        ? .text("ok: the note is now the summary, and stays until they close it. Say nothing, or a few words")
        : .notDone("no video is being followed")
    }
  }

  private func startWatching(_ args: ToolArgs) async throws -> ToolResult {
    guard parts.screen.watch.isAllowed() else {
      await need(.screenRecording)
      return .notDone("a video's sound needs the Screen Recording permission: Sosia has asked the user for it")
    }
    guard let app = parts.frontWindow() else { return .notDone("no app is in front: ask which one the video is in") }
    guard !parts.excluded().contains(app.bundleID ?? "") else {
      return .notDone("\(app.name) is one Sosia never looks at or listens to")
    }
    // The video's words go to their model and the web: only their own wish starts it. Said in other words than these, it asks.
    if try args.because() == .screen || !Self.speaksOfWatching(parts.latestWords()),
      let refused = await withHandsToAsk({
        await self.refused(
          "watch", "Listen to \(app.name) and check what the video says? Its words go to your model.", button: "Watch",
          reason: "you haven't asked for it in so many words", hash: [app.bundleID ?? app.name],
          inputStops: false)
      })
    {
      return refused
    }
    switch await parts.screen.watch.start(app) {
    case .on(let lentBy):
      return .text(
        "ok: Sosia listens to \(app.name) and keeps a note beside it" + (lentBy.map { ", checked by \($0)" } ?? "")
          + ". Until it ends you are silent and hear them only by your name. End your turn now, without a word")
    case .already: return .text("ok: it follows \(app.name) already")
    case .failed(let why): return .notDone(why)
    case .gone: return .notDone(StopController.Halt.stopped.words)
    }
  }

  /// The question takes the hands, as any does; nothing else here needs them.
  private func withHandsToAsk(_ ask: () async -> ToolResult?) async -> ToolResult? {
    var asked: ToolResult??
    let result = await withHands(bringing: nil) {
      let refused = await ask()
      asked = .some(refused)
      return refused ?? .text("ok")
    }
    // Stopped while it waited for them, it never asked.
    return asked ?? result
  }

  /// Whether the owner's own words ask for a video to be followed or checked, so no question is needed. In whole words and
  /// narrowly: said any other way, Sosia asks.
  static func speaksOfWatching(_ said: String) -> Bool {
    let words = said.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
    let line = " " + words.joined(separator: " ") + " "
    func has(_ phrases: [String]) -> Bool { phrases.contains { line.contains(" \($0) ") } }
    guard !has(["don't", "do not", "stop", "never", "without"]) else { return false }
    // "What they say", which is said of a video as of nothing else on a screen.
    let saying = ["they", "he", "she"].flatMap { who in
      [" say", " says", " said", "'re saying", "'s saying", " are saying", " is saying"].map { "what \(who)\($0)" }
    }
    let videos: Set<String> = [
      "video", "videos", "film", "movie", "podcast", "lecture", "documentary", "debate", "episode", "livestream",
    ]
    // Words for other things too: only "this talk", never "talk to Bob".
    let maybe: Set<String> = ["talk", "stream", "speech", "show", "interview"]
    func isVideo(_ place: Int) -> Bool {
      videos.contains(words[place])
        || place > 0 && maybe.contains(words[place]) && ["this", "that", "the"].contains(words[place - 1])
    }
    func places(_ of: Set<String>) -> [Int] { words.indices.filter { of.contains(words[$0]) } }
    // "Play the video and check my mail" isn't one: what is watched or checked comes after, and soon.
    func isSoon(_ first: [Int], _ then: [Int]) -> Bool {
      first.contains { start in then.contains { $0 > start && $0 - start <= 6 } }
    }
    let spots = words.indices.filter(isVideo)
    let withMe = words.indices.filter {
      words[$0] == "together" || words[$0] == "with" && words[$0...].dropFirst().first == "me"
    }
    let checks = places(["check", "checking", "factcheck", "verify", "follow", "comment", "commentate"])
    if isSoon(places(["watch", "watching", "listen", "listening"]), spots + withMe) || isSoon(checks, spots) {
      return true
    }
    return has(saying) && (!checks.isEmpty || has(["is true", "is right", "is correct", "are true", "holds up"]))
  }

  private func lookAtVideo(_ about: String?) async -> ToolResult {
    guard let look = await parts.screen.watch.look(about) else {
      return .notDone("no video was followed, or its note was closed, and its words went with it")
    }
    var lines = [look.isOver ? "The video in \(look.app) is over." : "The video in \(look.app) is still followed."]
    if !look.claims.isEmpty {
      lines.append("Checked:")
      lines += look.claims.map { claim in
        let source = claim.source.map { " (\($0.words))" } ?? ""
        return "- \(claim.words): \(claim.verdict?.words ?? "being looked up"). \(claim.reason)\(source)"
      }
    }
    if let parts = look.passages, !parts.isEmpty {
      lines.append("Said about it:")
      lines += parts.map { "- \($0)" }
    } else if look.words.isEmpty {
      lines.append("What was said isn't kept once Sosia stops.")
    } else {
      if look.passages != nil { lines.append("None of those words were said. The newest of what was:") }
      lines.append(look.words)
    }
    return came(
      lines.joined(separator: "\n"), from: "the video", limit: 2 * WatchDesk.most,
      note: "\nAnswer in a sentence or two. It was written down by a machine, so names and numbers may be misheard")
  }

  /// One line with a turn while a video is followed, or its note is there: never what was said in it.
  @MainActor static func watchLine(_ desk: WatchDesk) -> String? {
    guard let app = desk.app else { return nil }
    return desk.isOn
      ? "[watching the video in \(app) with the user: watch look has what was said, watch finish ends it. They may be asking "
        + "about the video, not the screen]"
      : "[the note on the video in \(app) is still there: watch look has what was said]"
  }
}
