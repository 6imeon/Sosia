# Plan 02: the brain — Claude Code on the Max plan

**Date:** 2026-12-17
**Status:** done (2026-12-17): built, live gate passed, reviewed and fixed.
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

### Changed while building

- **`send` returns `AsyncStream<BrainEvent>`, not a throwing stream.** Every turn ends with `.done`, and a
  failure is `.done(.failed(words))`, so the caller always has words to speak and one place to end the turn.
- **`ToolHost.summary(for:)`** gives the overlay's step label; the default is the tool's name.
- **The fake CLI is an in-memory transport, not a separate executable.** The brain talks to a small
  `ClaudeTransport` protocol (`lines`, `writeLine`, `closeInput`, `kill`); `ChildProcess` is the real one and
  `FakeClaude` in the tests is scripted in Swift. Finding a test executable's path from Swift Testing is fragile,
  and the things a real process would show (arguments, environment, working directory) are pure functions,
  tested directly. `ChildProcess` itself is tested against `/bin/sh` and `/bin/cat`.
- **Environment:** the allowlist, plus `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` to cut the CLI's own
  traffic (telemetry, update checks). Still no `ANTHROPIC_*` variable. *Changed by plan 43:* usage reporting is
  back on, because with it off the CLI offers only its built-in model list; update checks, error reports and
  `/bug` stay off.
- **System prompt:** a resource of the `Brain` module (`Sources/Brain/Resources/system.md`), written at start to
  a file outside the CLI's empty working directory.
- **After a kill, the next turn starts a fresh process with no history.** Seeding it with a `shouldQuery:
  false` summary (research §6.3) waits for plan 05, which owns what the conversation remembers.
- **Provisional turns and `confirm`** (research §6.2, the early start) are left to plan 05, where Smart Turn
  drives them.
- **Locks:** `Synchronization.Mutex` instead of Lathe's `NSLock` plus `@unchecked Sendable`.
- **Shapes, against the sketch above:**
  - `toolStarted` carries the whole `ToolCall` and `toolFinished` carries its id rather than a name, so the
    overlay can pair the two when one tool runs twice;
  - `TurnInput` has an `id`, which becomes the user frame's `uuid`;
  - `Brain` is `AnyObject`, because every brain holds a process or a connection.
- **`toolStarted` comes when the CLI asks for the tool,** not at `content_block_start(tool_use)` (research
  §6.3). The step label needs the arguments, and they arrive only with the call. The Speaker's flush (SPEC §9.5)
  can move to the earlier event in plan 05 if the gap is heard.
- **The voice note is plumbing only, for now.** `TurnInput.note` puts it on the user frame (SPEC §6.4), but
  nothing supplies one until plan 05's conversation does; meanwhile `system.md` carries the voice style. On
  Path A the prompt file is fixed for the life of the process, so the cache isn't affected either way.
- **The model list** (`PlanModel`, from the `initialize` answer) is read as SPEC §7.2 asks, for the settings
  menu in plan 05. Lathe's `applyLimits` is not ported: it needs the relay's per-model limits.
- **`effort` is an enum and `model` must be a full id.** An alias or an unknown effort was silently passed or
  dropped; now the first is refused with words, and the second can't be written.
- **Only the newest send runs, and Stop reaches a turn that hasn't started yet** (code review). Sends are
  numbered in call order; `interrupt()` stops every send made so far; `shutdown()` is final.
- **Writes to the CLI go through a serial queue** off the actor and outside the process lock (code review), so a
  CLI that stops reading can't hold up Stop.

### Fallback

If the live gate shows `tools/call` failing over `sdk`, switch to option (a): the Sosia binary run with
`--mcp-stdio` as a stdio MCP server, forwarding to the app over a Unix socket with a per-run secret. Record the
switch here.

### Text harness

`sosia-chat` is an executable target: a REPL over `ClaudeCodeBrain`. It prints words as they stream, marks tool
steps, and treats Ctrl-C as an interrupt. Its stub `ToolHost` has two tools: `get_time`, and `screenshot`,
which returns a generated PNG of one colour. It's for development only and is not bundled in the app.

## Live gate results (2026-12-17)

`SOSIA_LIVE=1 swift test --filter LiveGate`, Claude Code 2.1.286, `claude-opus-5-5` at low effort, on the Max
plan. Five model requests.

| Step | First words | Total | Result |
|---|---|---|---|
| Start (`initialize`) | | 250 ms | ready |
| Text turn | 753 ms | 764 ms | "ready" |
| Tool turn: `screenshot` over the `sdk` channel, returning a red PNG | 1,343 ms | 1,353 ms | "Red." |
| Interrupt after the first word | 897 ms | 904 ms | `.interrupted`, 7 ms after the interrupt |
| The next turn, with a cut-in note | 570 ms | 809 ms | "I'd only got to one when you cut in. Want me to carry on from two?" |

- **`tools/call` works over the in-process `sdk` channel**, image included. The fallback (option (a)) is not
  needed.
- The model knew where it was cut off. The cut-in note is enough (research open question 2).
- `sosia-chat` with a piped prompt: `get_time` ran, and the reply came 1.5 s after sending.

## Checklist

### Core
- [x] `JSON.swift`: a `JSONValue` enum with encode and decode, and a line splitter, with tests
- [x] `Brain.swift`: the protocol and value types above
- [x] `ChildProcess.swift` ported from Lathe (own process group, kill the group), with tests using `/bin/sh`
- [x] `ClaudeCli.swift`: find the CLI, version check (minimum 2.1.286), environment allowlist, empty working directory, argument builder, with tests (fence flags present; never `--bare` or `--dangerously-skip-permissions`; no `ANTHROPIC_*` in the environment)
- [x] `PlanState.swift`: auth status (no email or organisation read), `rate_limit_event` parsing, plain words for not installed, too old, signed out and limit reached, with tests

### Protocol
- [x] `FakeClaude`, an in-memory scripted transport (see "Changed while building"); arguments, environment and working directory tested as pure functions
- [x] `ControlChannel.swift`: frames out, events in, control request and response correlation, `mcp_message` routing, answering unknown requests
- [x] `McpServer.swift`: the JSON-RPC methods above, tool schemas from `ToolHost`, image content, `isError` for an unknown tool
- [x] `ClaudeCodeBrain.swift`: `prepare`, `send`, `interrupt` (with the kill fallback after 1 s), `shutdown`, respawn after an exit
- [x] Tests with the fake: handshake writes no user frame; text turn → words then done; tool turn → host called, image returned, `toolStarted` before later words; interrupt → `.interrupted`; an interrupt the fake never answers kills the group; signed-out words; limit words with no retry; exit mid-turn → `.failed`

### Prompt and harness
- [x] `Sources/Brain/Resources/system.md` with the SPEC §11 rules, terse and voice-first
- [x] `sosia-chat` REPL with the stub `ToolHost` (`get_time`, `screenshot`)

### Live gate (`SOSIA_LIVE=1`, by hand, about 4 model requests on the Max plan)
- [x] Text turn on `claude-opus-5-5` at low effort
- [x] `tools/call` over the in-process `sdk` channel, returning an image the model describes correctly; if this fails, switch to option (a) and record it
- [x] Interrupt mid-reply, then a second turn that knows it was cut off
- [x] Record the results and timings in this plan

### Close
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no secrets or personal data staged)

## Code review — 2026-12-17, against `cd80823`

Three reviewers (standards, spec, correctness). After the fixes: 56 brain tests pass, ten runs in a row; lint is
clean; the live gate passed again (prepare 256 ms; text 597 ms to first words; tool 1,452 ms; interrupt and the
turn after it both as before).

### Fixes

- [x] [Correctness] Stop before a turn had begun did nothing: `interrupt()` returned at once while the send was
  waiting for a cold start, and the turn then ran unheard, tools included (`ClaudeCodeBrain.begin`). Sends are
  now numbered; `interrupt()` stops every send made so far, and `begin` checks again after every await.
- [x] [Correctness] A stale send could run after a newer one, since tasks reach the actor in any order. Only the
  newest send now runs; the others end `.interrupted`.
- [x] [Correctness] Tool calls ran on after Stop unless the CLI cancelled them. Stop now cancels them at once,
  answers the CLI with an error for each, and a tool call outside a running turn is refused.
- [x] [Correctness] A blocking write held the process lock on the actor, so a CLI that stopped reading could stall
  Stop, or deadlock with the standard-error reader. Writes now go through a serial queue outside the lock; a
  failed write stops the process.
- [x] [Correctness] `shutdown()` didn't stick: a waiting send could start a new CLI afterwards. Now final.
- [x] [Correctness] A turn could fail with "I've restarted it" when nothing had restarted. `begin` now loops until
  the process is ready, and the words no longer claim a restart.
- [x] [Correctness] The version read used `PATH=/usr/bin:/bin`, so an npm-installed CLI couldn't find `node`. It
  now uses the same allowlist as the brain.
- [x] [Correctness] Pipes leaked when a later `pipe()` failed. Closed now.
- [x] [Correctness, Standards] The launch error, which holds the user's home path, was logged as public. Now
  private.
- [x] [Spec] `TurnEnd.refused` was missing. Added, from `stop_reason: refusal`.
- [x] [Spec] No model-list read (SPEC §7.2). `PlanModel.fromHandshake` ported; the brain keeps `models`.
- [x] [Spec] Model aliases weren't refused, and an unknown effort was dropped silently. See "Changed while
  building".
- [x] [Spec] `client_composed: true` on user frames (research §2.1): no `/` or `@` expansion of what was said.
- [x] [Spec] Notifications were answered with `"id": null`. The id is now left out.
- [x] [Spec] Tool calls cancelled when the process went away gave no `toolFinished`. They now finish `ok: false`.
- [x] [Spec] Ticked items that the diff only partly delivered: tests added for the missing and too-old words
  (`ClaudeCli.verify`), and for how `live` launches the process (`ClaudeCli.launch`: allowlist, empty folder).
- [x] [Spec] Deviations not recorded: added to "Changed while building" (shapes, `toolStarted` timing, the voice
  note, the model list).
- [x] [Spec] SPEC §7.2 still described the Unix-socket MCP server and `--resume`. Updated to the `sdk` channel and
  a fresh process.
- [x] [Standards] `JSON.swift` and `PlanState.swift` named their Lathe source below the top line, and
  `PlanState.swift` didn't say that sign-in failure is now read from the error code only. Fixed.
- [x] [Standards] Untested logic: MCP `initialize`, `shutdown`, the 429 fallback, the billing words. Tests added.
- [x] [Standards] Repeated switch: the stream-json event types were sorted in two places. `ControlChannel.classify`
  now returns `.words`, `.usage`, `.assistantError`, `.result` and `.other`, and the actor no longer parses JSON.
- [x] [Standards] `McpServer` took a message and a pre-parsed call, and the actor read `isError` out of its JSON.
  Now `McpServer.Request` parses once, and `handle` returns a `Response` with `ok`.
- [x] [Standards] Names: `ClaudeCli.check` → `verifiedPath`; the stale doc on `toolCall(in:)` went with it; the
  `toolTasks` tuple is a `ToolTask` struct; `StubHost.colour` is a constant.

### Not fixing

- [Correctness] "Retain cycle through `onTermination`." Tried and reverted: that reference is what keeps a brain
  alive while someone holds its turn's stream, and without it a brain the caller let go of never finished the
  turn. The stream drops the closure when it ends, so nothing outlives the turn. A `deinit` now kills the process
  if a brain is freed.
- [Correctness] `kill(-pid)` after the child is reaped could in theory reach a reused group number. The kill must
  still reach a leaderless group (a server the CLI started), POSIX keeps the number while any member lives, and
  reuse of an emptied group's number within the same moment is vanishingly rare.
- [Correctness] No overall turn timeout. A hung stream ends with Stop, which is local and immediate; plan 05
  decides what a silent turn should say.
- [Spec] `system/api_retry` words and the once-per-window usage warning (research §5.2). Both are things Sosia
  says or shows, so they belong to plan 05's conductor. The brain already passes `.usage` through.
- [Spec] The live gate's cut-in note didn't say where the user cut in. Placing heard words is plan 05's job
  (SPEC §6.3); the gate showed the model remembers a cut-off reply.
- [Spec] A fresh process after a kill isn't seeded with a summary. Recorded above, for plan 05.
- [Standards] The PNG drawing in `StubHost` and the live gate's `RedScreen` is duplicated. A test can't import an
  executable target, and fifteen lines don't justify a shared module.
- [Standards] `PlanUsage.window` and the CLI's error codes stay strings: they come from the CLI, and an unknown
  value must still pass through to the default words.
- [Standards] `PlanUsage.sessionUtilization` and `weeklyUtilization` are read only by tests for now; plan 05's
  overlay shows them.
- [Standards] `sosia-chat` isn't in CLAUDE.md's target list. It's a development harness that this plan asked for,
  depends only on `Brain`, and isn't bundled.
- [Standards] (cli, environment, directory) travelling together: now one `ClaudeCli.Launch` where they meet.
  `ChildProcess.init` keeps Lathe's parameters.
