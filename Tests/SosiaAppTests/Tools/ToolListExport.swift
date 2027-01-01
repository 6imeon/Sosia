import Brain
import Foundation
import Testing

@testable import SosiaApp

/// Writes the main session's tools for the benchmarks in scripts/measure/brain, exactly as Sosia sends them:
///   SOSIA_EXPORT_TOOLS=scripts/measure/brain/tools.json swift test --filter ToolListExport
/// With `SOSIA_EXPORT_HOWTOS` too, a file of both sizes of prompt and tools, and the how-tos, for bench_prompt.py (plan 123).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_EXPORT_TOOLS"] != nil))
struct ToolListExport {
  @Test func write() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SOSIA_EXPORT_TOOLS"])
    try Data((tools(.current).line + "\n").utf8).write(to: URL(fileURLWithPath: path))
    guard let path = ProcessInfo.processInfo.environment["SOSIA_EXPORT_HOWTOS"] else { return }
    let howTos: [JSONValue] = HowTo.allCases.map {
      [
        "name": .string($0.rawValue), "told": .string(HowTo.told([$0])), "cues": .array($0.cues.map(JSONValue.string)),
        "tools": .array($0.tools.sorted().map(JSONValue.string)),
      ]
    }
    let all: JSONValue = [
      "old": ["prompt": .string(try BrainFolder.bundledPrompt(named: "system", size: .long)), "tools": tools(.long)],
      "new": ["prompt": .string(try BrainFolder.bundledPrompt(named: "system", size: .short)), "tools": tools(.short)],
      "howTos": .array(howTos),
      "quiet": .array(SosiaToolHost.terminalTools(ToolSchemas.all.map(\.name)).map(JSONValue.string)),
    ]
    try Data(all.line.utf8).write(to: URL(fileURLWithPath: path))
  }

  private func tools(_ size: PromptSize) -> JSONValue {
    .array(
      ToolSchemas.all(for: size).map {
        ["name": .string($0.name), "description": .string($0.description), "inputSchema": $0.inputSchema]
      })
  }
}
