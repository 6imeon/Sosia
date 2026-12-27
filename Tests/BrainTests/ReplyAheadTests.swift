import Synchronization
import Testing

@testable import Brain

/// Whether a step has another after it in the same reply (plan 100).
@Suite(.timeLimit(.minutes(1))) struct ReplyAheadTests {
  @Test func onlyAToolThatLooksCounts() async {
    let reply = ReplyAhead()
    reply.began("a", "click")
    reply.began("b", "plan")
    reply.began("c", "type")
    reply.began("d", "plan")
    reply.ended()
    let looks: Set = ["click", "type"]
    #expect(await reply.place("a").isFollowed(by: looks))
    #expect(await reply.place("b").isFollowed(by: looks))
    #expect(await !reply.place("c").isFollowed(by: looks))
    // One the reply doesn't have.
    #expect(await !reply.place("x").isFollowed(by: looks))
  }

  @Test func aCallStillBeingWrittenIsWaitedForButNotForEver() async {
    let reply = ReplyAhead()
    reply.began("a", "click")
    #expect(await !reply.place("a").isFollowed(by: ["type"], limit: .milliseconds(40)))
    async let isFollowed = reply.place("a").isFollowed(by: ["type"], limit: .seconds(30))
    try? await Task.sleep(for: .milliseconds(30))
    reply.began("b", "type")
    #expect(await isFollowed)
  }

  /// The host asks as it answers, with the tools by Sosia's own names.
  @Test func claudeCodeTellsTheHost() async {
    final class Host: ToolHost {
      let heard = Mutex<[Bool]>([])
      var tools: [ToolSpec] { [ToolSpec(name: "click", description: "Clicks.")] }
      func call(_ call: ToolCall) async -> ToolResult {
        let isFollowed = await ReplyAhead.place?.isFollowed(by: ["click"], limit: .seconds(20)) ?? false
        heard.withLock { $0.append(isFollowed) }
        return .text("ok")
      }
    }
    @Sendable func began(_ id: String) -> JSONValue {
      [
        "type": "stream_event",
        "event": [
          "type": "content_block_start",
          "content_block": [
            "type": "tool_use", "id": .string(id), "name": .string("mcp__\(ClaudeCli.serverName)__click"),
          ],
        ],
      ]
    }
    let launches = Launches { frame, fake in
      if FakeClaude.answersInitialize(frame, fake) { return }
      if FakeClaude.isUserFrame(frame) {
        fake.emit(FakeClaude.messageStart())
        for (request, use) in [("cli-1", "one"), ("cli-2", "two")] {
          fake.emit(began(use))
          fake.emit(FakeClaude.toolCall(requestID: request, name: "click", toolUseID: use))
        }
        fake.emit(["type": "stream_event", "event": ["type": "message_stop"]])
      } else if frame["response"]?["request_id"]?.string == "cli-2" {
        fake.emit(FakeClaude.result())
      }
    }
    let host = Host()
    _ = await collect(launches.brain(host: host).send(TurnInput(text: "Hi")))
    #expect(host.heard.withLock { $0 } == [true, false])
  }
}
