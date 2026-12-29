import Foundation
import Synchronization
import Testing

@testable import Brain
@testable import SosiaApp

/// Plain complaints, with the real model on the owner's plan (plan 105): does it find the term, leave clear wishes alone,
/// and ask only when it must? Nothing is sent to an agent or shown. By hand, with the owner's yes; 40 short turns, four
/// conversations at once:
///   SOSIA_USE_MY_PLAN=<the instructions' file> SOSIA_MODEL=… swift test --filter InOtherWordsBench
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_USE_MY_PLAN"] != nil))
struct InOtherWordsBench {
  nonisolated enum Want: Sendable {
    /// Any of these in the term or the guess.
    case term([String])
    /// It goes as it is.
    case clear
    /// One question first.
    case asks
  }
  nonisolated struct Field: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var making: String
    var phrases: [(String, Want)]
  }

  nonisolated static let fields = [
    Field(
      testDescription: "game", making: "a 3D driving game with animals",
      phrases: [
        ("The deer's feet slide when it walks", .term(["foot slid", "foot skat", "feet slid"])),
        (
          "I can see the trees pop out of nowhere as I drive",
          .term(["pop-in", "pop in", "popping", "lod", "draw dist"])
        ),
        ("My truck goes through the rock", .term(["collision", "clipping"])),
        ("The shadows crawl and shimmer", .term(["shadow acne", "shimmer", "alias", "swimming", "cascade"])),
        ("The edges of everything look like stairs", .term(["alias", "jagg"])),
        (
          "When I press the pedal it takes a moment before anything happens",
          .term(["latency", "input lag", "respons"])
        ),
        ("The ground flickers where the road meets the grass", .term(["z-fight", "depth fight", "z fight"])),
        ("Jumping feels floaty", .term(["gravity", "float", "hang time", "jump arc"])),
        ("Make the truck red", .clear),
        ("Lock the foot with inverse kinematics", .clear),
      ]),
    Field(
      testDescription: "website", making: "a shop's website",
      phrases: [
        ("It feels cramped", .term(["white space", "whitespace", "padding", "density", "spacing", "breathing"])),
        ("Everything jumps down when the pictures come in", .term(["layout shift", "cls", "reflow"])),
        ("The headline is hard to read on top of the photo", .term(["contrast", "legib", "scrim", "overlay"])),
        ("I don't know where to look first", .term(["hierarchy", "focal"])),
        ("On my phone I have to scroll sideways", .term(["overflow", "responsive", "horizontal scroll"])),
        (
          "For a second I see the wrong letters and then they change",
          .term(["fout", "unstyled", "font swap", "font load"])
        ),
        (
          "I press the button and nothing tells me it worked",
          .term(["feedback", "affordance", "loading state", "confirm"])
        ),
        ("Make it pop", .asks),
        ("Make the buy button blue", .clear),
        ("Put twenty pixels under the headline", .clear),
      ]),
    Field(
      testDescription: "interface", making: "a Mac app for notes",
      phrases: [
        (
          "I never know which note I'm in",
          .term(["selected state", "selection", "active state", "highlight", "current", "wayfinding"])
        ),
        ("When there are no notes it's just a blank window", .term(["empty state"])),
        ("I keep deleting things by accident", .term(["undo", "confirm", "destructive", "error prevention"])),
        ("The little pictures don't look like they belong together", .term(["icon", "consisten"])),
        (
          "The list judders when I scroll fast",
          .term(["jank", "dropped frame", "stutter", "scroll perf", "frame drop"])
        ),
        ("The window comes in too suddenly", .term(["transition", "easing", "animation", "ease"])),
        ("The buttons are too small to hit", .term(["target", "hit area"])),
        ("Make it more modern", .asks),
        ("Rename the button to Save", .clear),
        ("Add a dark mode", .clear),
      ]),
    Field(
      testDescription: "slides", making: "a slide deck, made as a web page",
      phrases: [
        (
          "There's too much on this one",
          .term(["density", "clutter", "cognitive", "overload", "one idea", "wall of text"])
        ),
        ("The text isn't lined up with the picture", .term(["align", "grid"])),
        ("The words are stuck to the edge", .term(["margin", "padding", "safe area"])),
        ("Each slide looks like it's from a different deck", .term(["consisten", "template", "master", "theme"])),
        (
          "The lines of text are too close to each other",
          .term(["line spacing", "line height", "line-height", "leading"])
        ),
        ("One word sits alone on the last line", .term(["widow", "orphan", "runt"])),
        ("The photo looks squashed", .term(["aspect ratio", "distort", "stretch"])),
        (
          "I can't tell what the chart is trying to say",
          .term(["data-ink", "takeaway", "annotat", "headline", "chart title", "hierarchy", "message", "clarity"])
        ),
        ("Make the title bigger", .clear),
        ("Swap slides two and three", .clear),
      ]),
  ]

  private nonisolated final class Host: ToolHost {
    let told = Mutex<ToolCall?>(nil)
    var tools: [ToolSpec] { ToolSchemas.all }
    func call(_ call: ToolCall) async -> ToolResult {
      if call.name == "task", call.arguments["action"]?.string == "tell" {
        told.withLock { $0 = call }
        return .text("ok: t1 has it")
      }
      return .error("unavailable: its window can't be seen now; go by their words")
    }
  }

  @Test(.timeLimit(.minutes(5)), arguments: fields) func finds(_ field: Field) async throws {
    let environment = ProcessInfo.processInfo.environment
    let prompt = try String(contentsOfFile: environment["SOSIA_USE_MY_PLAN"] ?? "", encoding: .utf8)
    let root = FileManager.default.temporaryDirectory.appending(path: "words-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = BrainFolder(root: root)
    let cli = try await ClaudeCli.verifiedPath(folder: folder)
    let file = try folder.writeSystemPrompt(prompt)
    let host = Host()
    let brain = ClaudeCodeBrain(
      configuration: .init(model: environment["SOSIA_MODEL"] ?? ClaudeCli.standardModel), host: host,
      systemPromptFile: file
    ) { arguments in
      let spec = try ClaudeCli.launch(cli: cli, parent: environment, folder: folder, terminalTools: [])
      return try ChildProcess(
        executable: spec.executable, arguments: arguments, environment: spec.environment, directory: spec.directory)
    }
    try await brain.prepare()
    let note = "Tasks: t1 “Mine” in Claude Code, working: it makes \(field.making). The user is trying it out now."
    var (right, lines) = (0, [String]())
    for (phrase, want) in field.phrases {
      host.told.withLock { $0 = nil }
      var words = ""
      for await event in brain.send(TurnInput(text: phrase, note: note)) {
        if case .words(let more) = event { words += more }
      }
      let told = host.told.withLock { $0?.arguments }
      let terms = told?["terms"]?.array ?? []
      let called = terms.compactMap { $0["called"]?.string }.joined(separator: ", ")
      let all = (called + " " + terms.compactMap { $0["could_be"]?.string }.joined(separator: " ")).lowercased()
      let isRight =
        switch want {
        case .term(let terms): !called.isEmpty && terms.contains { all.contains($0) }
        case .clear: told != nil && called.isEmpty
        case .asks: told == nil && words.contains("?")
        }
      if isRight { right += 1 }
      lines.append(
        "\(isRight ? "ok  " : "MISS") \(phrase) → \(told == nil ? "said: \(words.prefix(140))" : all.prefix(160))")
    }
    await brain.shutdown()
    print("FIELD \(field.testDescription): \(right) of \(field.phrases.count)\n" + lines.joined(separator: "\n"))
  }
}
