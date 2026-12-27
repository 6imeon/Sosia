// sosia-chat: a typed conversation with the brain, for development (plan 02). Not bundled in the app.
//   swift run sosia-chat [--connection claude-code] [--model claude-opus-5-5] [--effort low]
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

let id = option("--connection").map(ConnectionID.init(rawValue:)) ?? Connections.with(.claudeCode).id
guard let connection = Connections.all.first(where: { $0.id == id }) else {
  say("sosia-chat: --connection is one of \(Connections.all.map(\.id.rawValue).joined(separator: ", ")).")
  exit(2)
}
var pick = connection.standard
if let model = option("--model") { pick.model = model }
if let name = option("--effort") {
  guard Effort(rawValue: name) != nil else {
    say("sosia-chat: --effort is one of \(Effort.allCases.map(\.rawValue).joined(separator: ", ")).")
    exit(2)
  }
  pick.effort = name
}
// Typed, not shown and not kept: the app's own key is in the app's Keychain entry.
// `getpass` would cut a long key short.
func readKey() -> String? {
  var typed = [CChar](repeating: 0, count: 1_024)
  guard readpassphrase("API key: ", &typed, typed.count, 0) != nil else { return nil }
  return String(decoding: typed.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
}
let typedKey = connection.payment == .key ? readKey() : nil

let brain: any Brain
do {
  brain = try await connection.makeBrain(BrainRequest(pick: pick, key: { typedKey }), host: StubHost())
  try await brain.prepare()
} catch {
  say("sosia-chat: \(error)")
  exit(1)
}
say(
  "\(connection.name): \(pick.model), \(pick.effort) effort. Tools: get_time, screenshot. Ctrl-C interrupts.")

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
    case .round, .restarted: break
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
