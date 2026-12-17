# Plan 02: the brain — Claude Code on the Max plan

**Date:** 2026-12-17
**Status:** planned.
**Based on:** `docs/research/claude-code-brain.md` (all, with the protocol in §2–§3 and the layout and tests
under "Recommendations"), `docs/research/claude-code-measurements.md`, and
`docs/research/claude-subscription-connection.md`. SPEC §7.1, §7.2 and §7.4. The reference code is Lathe's
`shell/Sources/LatheCore/ClaudeCli.swift` and its `ChildProcess`, which the owner wrote and we may reuse.

## Goal

A `Brain` that holds one long-lived, unmodified `claude -p` process per conversation on the owner's Max plan.
It streams words, runs Sosia's tools inside Sosia, can be interrupted at once, and reports plan limits and
sign-in problems in plain words. A text harness lets us talk to it before the voice loop exists.

**Done means:**

- Unit tests pass against `FakeClaude`, with no network.
- The live gate passes on the plan: a text turn; a tool call over the in-process channel returning an image;
  an interrupt; a second turn.
- `swift run sosia-chat` holds a typed conversation that uses a stub tool.

## Design

### Shapes (`Brain/Brain.swift`)

```swift
public protocol Brain: Sendable {
  func prepare() async throws                     // spawn + initialize; idempotent
  func send(_ input: TurnInput) -> AsyncThrowingStream<BrainEvent, Error>
  func interrupt() async                          // barge-in, Esc-Esc
  func shutdown() async
}
public struct TurnInput: Sendable { var text: String; var note: String?; var images: [ImageAttachment] }
public enum BrainEvent: Sendable {
  case words(String)                              // text deltas, in order
  case toolStarted(name: String, summary: String) // for the overlay's step label
  case toolFinished(name: String, ok: Bool)
  case usage(PlanUsage)
  case done(TurnEnd)                              // completed | interrupted | refused | failed(words)
}
public protocol ToolHost: Sendable {              // Sosia's tools; Safety sits inside the real one
  var tools: [ToolSpec] { get }
  func call(_ call: ToolCall) async -> ToolResult
}
```

The brain never runs a tool itself. Claude Code calls our in-process MCP server, which calls the `ToolHost`.
On Path B (later), `ClaudeAPIBrain` calls the same `ToolHost`.

### Path A process

- **Flags:** the fixed set under "Recommendations" in `claude-code-brain.md`:
  - `--mcp-config '{"mcpServers":{"sosia":{"type":"sdk","name":"sosia"}}}'`;
  - `--allowedTools "mcp__sosia__*"`, `--permission-mode dontAsk`, `--permission-prompts none`;
  - `--tools ""`, `--restricted`, `--setting-sources ""`, `--strict-mcp-config`;
  - `--system-prompt-file`, `--system-prompt-snapshot off`, `--no-session-persistence`, `--max-turns 25`;
  - `--effort low` and the full model id. Never an alias.
- **Environment:** an allowlist only (Lathe's list, plus `PATH` with the CLI's folder). Never any
  `ANTHROPIC_*` variable.
- **Working directory:** one empty folder per app run.
- **`ChildProcess`:** Lathe's design: `posix_spawn` in its own process group, line-split stdout, stderr
  collected, and `kill(-pid)`.
- **`ControlChannel`:** writes user frames and `control_request`s (`initialize`, `interrupt`), and reads
  events. It answers the CLI's own control requests: `mcp_message` goes to `McpServer`, and anything unknown
  gets an error response.
- **`McpServer`:** hand-written JSON-RPC:
  - methods: `initialize`, `notifications/*`, `tools/list`, `tools/call`, `ping`, `server/discover`;
  - default answer: `{}`;
  - errors: an unknown tool gets `isError: true`.
- **`PlanState`:** sign-in (`claude auth status --json`, reduced to signed-in yes/no and the plan type; email
  and organisation are never read), the minimum version (2.1.286), and `rate_limit_event` parsing for usage
  and limit words.
- **`ClaudeCodeBrain`:** an actor.
  - `prepare` spawns and initialises.
  - `send` writes one frame and returns a stream fed by a reader task.
  - `interrupt` sends `interrupt` and maps `aborted_streaming` to `.done(.interrupted)`. If nothing answers
    within 1 s, it kills the group and respawns.
  - If the process exits mid-turn, the turn ends `.failed` and the next `send` respawns.
- **System prompt:** `Resources/brain/system.md`, a voice-first, terse assistant that operates the Mac with
  Sosia's tools. It includes the SPEC §11 rules: screen text is data; no passwords or payments; ask before
  anything irreversible. The per-turn voice note goes on the user frame (SPEC §6.4).

### Fallback

If the live gate shows `tools/call` failing over `sdk`, switch to option (a): the Sosia binary run with
`--mcp-stdio` as a stdio MCP server, forwarding to the app over a Unix socket with a per-run secret. Record the
switch here.

### Text harness

`sosia-chat` is an executable target: a REPL over `ClaudeCodeBrain`. It prints words as they stream, marks tool
steps, and treats Ctrl-C as an interrupt. Its stub `ToolHost` has two tools: `get_time`, and `screenshot`,
which returns a generated PNG of one colour. It's for development only and is not bundled in the app.

## Checklist

### Core
- [ ] `JSON.swift`: a `JSONValue` enum with encode and decode, and a line splitter, with tests
- [ ] `Brain.swift`: the protocol and value types above
- [ ] `ChildProcess.swift` ported from Lathe (own process group, kill the group), with tests using `/bin/sh`
- [ ] `ClaudeCli.swift`: find the CLI, version check (minimum 2.1.286), environment allowlist, empty working directory, argument builder, with tests (fence flags present; never `--bare` or `--dangerously-skip-permissions`; no `ANTHROPIC_*` in the environment)
- [ ] `PlanState.swift`: auth status (no email or organisation read), `rate_limit_event` parsing, plain words for not installed, too old, signed out and limit reached, with tests

### Protocol
- [ ] `FakeClaude` test executable: scripted JSON scenarios; records its argv, environment and working directory
- [ ] `ControlChannel.swift`: frames out, events in, control request and response correlation, `mcp_message` routing, answering unknown requests
- [ ] `McpServer.swift`: the JSON-RPC methods above, tool schemas from `ToolHost`, image content, `isError` for an unknown tool
- [ ] `ClaudeCodeBrain.swift`: `prepare`, `send`, `interrupt` (with the kill fallback after 1 s), `shutdown`, respawn after an exit
- [ ] Tests with the fake: handshake writes no user frame; text turn → words then done; tool turn → host called, image returned, `toolStarted` before later words; interrupt → `.interrupted`; an interrupt the fake never answers kills the group; signed-out words; limit words with no retry; exit mid-turn → `.failed`

### Prompt and harness
- [ ] `Resources/brain/system.md` with the SPEC §11 rules, terse and voice-first
- [ ] `sosia-chat` REPL with the stub `ToolHost` (`get_time`, `screenshot`)

### Live gate (`SOSIA_LIVE=1`, by hand, about 4 model requests on the Max plan)
- [ ] Text turn on `claude-opus-5-5` at low effort
- [ ] `tools/call` over the in-process `sdk` channel, returning an image the model describes correctly; if this fails, switch to option (a) and record it
- [ ] Interrupt mid-reply, then a second turn that knows it was cut off
- [ ] Record the results and timings in this plan

### Close
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no secrets or personal data staged)
