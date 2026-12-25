import Brain
import Foundation
import Testing

@testable import SosiaApp

/// Writes the main session's tools for the benchmarks in scripts/measure/brain, exactly as Sosia sends them:
///   SOSIA_EXPORT_TOOLS=scripts/measure/brain/tools.json swift test --filter ToolListExport
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_EXPORT_TOOLS"] != nil))
struct ToolListExport {
  @Test func write() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SOSIA_EXPORT_TOOLS"])
    let tools: [JSONValue] = ToolSchemas.all.map {
      ["name": .string($0.name), "description": .string($0.description), "inputSchema": $0.inputSchema]
    }
    try Data((JSONValue.array(tools).line + "\n").utf8).write(to: URL(fileURLWithPath: path))
  }
}
