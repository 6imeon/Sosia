import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Brain

/// Plan 02's live gate, on the owner's Max plan: about five model requests. Runs only by hand:
///   SOSIA_LIVE=1 swift test --filter LiveGate
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE"] == "1"), .timeLimit(.minutes(3)))
struct LiveGate {
  struct RedScreen: ToolHost {
    var tools: [ToolSpec] { [ToolSpec(name: "screenshot", description: "A picture of the user's screen.")] }

    func call(_ call: ToolCall) async -> ToolResult {
      guard let png = Self.redPNG() else { return .error("no picture") }
      return ToolResult(content: [.image(png, mimeType: "image/png")])
    }

    static func redPNG() -> Data? {
      guard
        let context = CGContext(
          data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      context.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
      guard let image = context.makeImage() else { return nil }
      let data = NSMutableData()
      guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
        return nil
      }
      CGImageDestinationAddImage(destination, image, nil)
      return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
  }

  struct Timed {
    var events: [BrainEvent] = []
    var firstWords: Duration?
    var total: Duration = .zero
  }

  func run(_ brain: ClaudeCodeBrain, _ input: TurnInput, interruptAfterFirstWords: Bool = false) async -> Timed {
    let clock = ContinuousClock()
    let start = clock.now
    var timed = Timed()
    for await event in brain.send(input) {
      timed.events.append(event)
      if case .words = event, timed.firstWords == nil {
        timed.firstWords = clock.now - start
        if interruptAfterFirstWords { await brain.interrupt() }
      }
    }
    timed.total = clock.now - start
    return timed
  }

  func report(_ name: String, _ timed: Timed) {
    let first = timed.firstWords.map { "\($0.formatted(.units(allowed: [.milliseconds])))" } ?? "none"
    print(
      "LIVE \(name): first words \(first), total \(timed.total.formatted(.units(allowed: [.milliseconds]))), "
        + "end \(String(describing: timed.events.last)), words: \(words(timed.events).prefix(160))")
  }

  @Test func gate() async throws {
    let brain = try await ClaudeCodeBrain.live(host: RedScreen())
    let clock = ContinuousClock()
    let prepared = try await clock.measure { try await brain.prepare() }
    print("LIVE prepare: \(prepared.formatted(.units(allowed: [.milliseconds])))")

    let text = await run(brain, TurnInput(text: "Reply with exactly the word: ready"))
    report("text", text)
    #expect(text.events.last == .done(.completed))
    #expect(words(text.events).lowercased().contains("ready"))

    let tool = await run(
      brain, TurnInput(text: "Use the screenshot tool, then tell me in one word what colour the picture is."))
    report("tool", tool)
    #expect(
      tool.events.contains { if case .toolStarted(let call, _) = $0 { call.name == "screenshot" } else { false } })
    let callID = tool.events.compactMap { if case .toolStarted(let call, _) = $0 { call.id } else { nil } }.first
    #expect(tool.events.contains(.toolFinished(id: callID ?? "none", ok: true)))
    #expect(words(tool.events).lowercased().contains("red"))
    #expect(tool.events.last == .done(.completed))

    let cut = await run(
      brain, TurnInput(text: "Count slowly from one to forty in words, one number per line."),
      interruptAfterFirstWords: true)
    report("interrupt", cut)
    #expect(cut.events.last == .done(.interrupted))

    let after = await run(
      brain,
      TurnInput(
        text: "Sorry, where had you got to?", note: "The user cut in while you were speaking; your reply was cut off."))
    report("after interrupt", after)
    #expect(after.events.last == .done(.completed))
    await brain.shutdown()
  }
}
