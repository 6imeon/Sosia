// sosia-chat: a typed conversation with the brain, for development (plan 02). Not bundled in the app.
//   swift run sosia-chat [--model claude-opus-5-5] [--effort low]
// Ctrl-C interrupts the reply; an empty line or /quit ends.
import Brain
import Foundation

func option(_ name: String) -> String? {
  let arguments = CommandLine.arguments
  guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
  return arguments[index + 1]
}

func say(_ text: String, newline: Bool = true) {
  FileHandle.standardOutput.write(Data((text + (newline ? "\n" : "")).utf8))
}

var configuration = ClaudeCodeBrain.Configuration()
if let model = option("--model") {
  guard ClaudeCli.isFullModelID(model) else {
    say("sosia-chat: --model needs a full model id such as claude-opus-5-5, not an alias.")
    exit(2)
  }
  configuration.model = model
}
if let name = option("--effort") {
  guard let effort = ClaudeCli.Effort(rawValue: name) else {
    say("sosia-chat: --effort is one of \(ClaudeCli.Effort.allCases.map(\.rawValue).joined(separator: ", ")).")
    exit(2)
  }
  configuration.effort = effort
}

let brain: ClaudeCodeBrain
do {
  brain = try await ClaudeCodeBrain.live(configuration: configuration, host: StubHost())
  try await brain.prepare()
} catch {
  say("sosia-chat: \(error)")
  exit(1)
}
say(
  "Connected to \(configuration.model) (\(configuration.effort?.rawValue ?? "no effort")). Tools: get_time, screenshot. Ctrl-C interrupts."
)

signal(SIGINT, SIG_IGN)
let interrupts = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
interrupts.setEventHandler { Task { await brain.interrupt() } }
interrupts.resume()

say("> ", newline: false)
for try await line in FileHandle.standardInput.bytes.lines {
  let text = line.trimmingCharacters(in: .whitespaces)
  if text.isEmpty || text == "/quit" { break }
  let clock = ContinuousClock()
  let start = clock.now
  var firstWords: Duration?
  for await event in brain.send(TurnInput(text: text)) {
    switch event {
    case .words(let words):
      if firstWords == nil { firstWords = clock.now - start }
      say(words, newline: false)
    case .toolStarted(_, let summary):
      say("\n  [\(summary)…]")
    case .toolFinished(_, let ok):
      if !ok { say("  [step failed]") }
    case .usage(let usage):
      if usage.status != .allowed { say("\n  [plan: \(usage.status.rawValue), \(usage.windowWords)]") }
    case .retrying(let attempt):
      say("\n  [retrying, attempt \(attempt)]")
    case .done(let end):
      let first = firstWords.map { " first words \($0.formatted(.units(allowed: [.milliseconds])))" } ?? ""
      say("\n  [\(end)\(first), total \((clock.now - start).formatted(.units(allowed: [.milliseconds])))]")
    }
  }
  say("> ", newline: false)
}
await brain.shutdown()
