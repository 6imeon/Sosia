# Plan 09: the Claude API brain (Path B)

**Date:** 2026-12-18
**Status:** done.
**Based on:** `docs/research/claude-api-brain.md`; SPEC §7.1, §7.3, §7.4, §9, §11 and §13 Phase 4.

## Goal

A second brain behind the same `Brain` protocol. It talks to the Claude Messages API directly, with the
computer toolset, and the owner can switch to it in settings once an API key exists.

**Done means:**

- `ClaudeAPIBrain` streams replies, runs Sosia's tools and the computer toolset, keeps an append-only
  history, and handles interrupts, refusals, fallbacks and retries;
- every computer action goes through Sosia's gate, rules, confirm row, Stop and action log, like its own tools;
- the key lives in the Keychain, entered in a settings window;
- the brain is chosen in settings, and Path A stays the default;
- all of it tested against fakes. A live run is an owner check: there is no key yet.

## Design

| Part | Where | What |
|---|---|---|
| Stream reading | `Brain/ClaudeAPI/ServerSentEvents.swift` | Lines into events (`event:` and `data:`) |
| One response | `Brain/ClaudeAPI/ResponseReader.swift` | Builds content blocks from events, keeping every field; words and notes as they come; the stop reason |
| History | `Brain/ClaudeAPI/History.swift` | Append-only. A user turn joins a trailing user message. Blocks before a fallback boundary are left out as the docs say |
| Request | `Brain/ClaudeAPI/MessagesRequest.swift` | Model, effort, thinking `updates`, tools and the computer toolset with members switched off, caching, fallbacks, optional fast mode |
| Transport | `Brain/ClaudeAPI/MessagesTransport.swift` | A protocol, with the `URLSession` one. The key comes from a closure for each request |
| The brain | `Brain/ClaudeAPI/ClaudeAPIBrain.swift` | An actor: the newest send wins, the tool loop, batch rules, retries, interrupt |
| Computer actions | `SosiaApp/Tools/ComputerToolset.swift` | Member and input into one of Sosia's own tool calls; key names; `wait` |
| Host | `SosiaToolHost.call` | `toolset == "computer"` goes through the translation, then the usual path |
| Key | `SosiaApp/APIKeyStore.swift` | Keychain generic password (login keychain) |
| Settings | `Settings.swift`, `SettingsWindow.swift` | Which brain; the key (save, remove; never shown again); fast mode |
| Choosing | `Talk` | `LaunchingBrain` reads the settings each time it makes a brain, so a change applies from the next wake |

`ToolCall` gains `toolset: String?` (nil for Sosia's own tools). Path A never sets it.

**Path A tools on Path B.** With the toolset on, Sosia's `screenshot`, `click`, `type`, `key` and `scroll` are
not offered (SPEC §7.4). A short addition to the system prompt, `system-api.md`, says how the computer tools
fit with Sosia's own.

## Different from the design

| What | Why |
|---|---|
| The key is in the login keychain, not the data protection keychain | The data protection keychain needs a signing entitlement Sosia's local certificate can't carry (`SecItemAdd` gave -34018). The login keychain ignores "when unlocked, this device only"; it is locked with the Mac and not synced |
| Tools run once the whole response has arrived, not as each `tool_use` block ends | Simpler, and a refusal or fallback later in the same response can't leave a step already done. Starting at each block's end is a later speed-up |
| The batch-end screenshot is skipped when the last result already has a picture | Sosia's acting tools attach one when the snapshot is thin; two would double the tokens |
| The note is its own text block, `[note]`, before the images | Research §5's order. Path A puts it in front of the words in one block |
| Usage is logged as numbers, not sent as `.usage` events | `.usage` carries the Max plan's windows, which Path B doesn't have |
| A model id that isn't a full id fails the turn, as on Path A | The setting is shared by both paths |
| Computer actions are all `because: user` | The toolset has no `because`. Marking them `screen` would confirm every click. The intrinsic rules still apply, and the prompt asks for `ask_confirm`, which can carry a computer action. Weaker than Path A against screen text (SPEC §11): an owner decision |
| `prepare` opens no connection | `URLSession` connects on the first request. A warm connection is a later speed-up (SPEC §9 points 7 and 8) |
| No message threads | Caching removes most of the cost; threads are best-effort and need their own care (research §6) |
| At most 25 model requests in one turn | A loop that never ends would cost money in silence. "Carry on" continues |
| 408 is retried, and a `retry-after` over 20 s fails at once | A timeout is worth one more try; a long wait in silence isn't |
| A settings change while asleep makes the brain again at once; while awake, at the next sleep | The brain made at launch would otherwise stay until a wake with turns ended |

## Dependencies

None. `URLSession`, `Security` and SwiftUI are Apple frameworks.

## Checklist

- [x] `ToolCall.toolset`
- [x] Server-sent events reader, with tests (split lines, several data lines, comments, a last event without
      a blank line)
- [x] Response reader with tests: text, thinking with signature, tool use with streamed JSON, `toolset_name`
      kept, unknown blocks kept, the interrupted sentinel not spoken, stop reasons
- [x] History with tests: append-only, a user turn joins a trailing user message, owed tool results go first,
      the fallback boundary rule
- [x] Request body with tests: every field in §2 of the research, no sampling fields, no `tool_choice`, Path A
      tools left out, members switched off, fast mode only when set
- [x] Transport over `URLSession`: headers, status, `retry-after`; the key read per request
- [x] `ClaudeAPIBrain` with a fake transport and host:
  - [x] words stream as they come; notes between tools are spoken; `.done(.completed)`
  - [x] a tool round trip; results in order; `toolset_name` echoed; images sent as base64
  - [x] a failed step ends the batch: later computer results say exactly "Not executed…", later Sosia tools
        say skipped
  - [x] a screenshot attached to the last result of a batch with a computer action
  - [x] refusal: `.done(.refused)` and the partial not kept
  - [x] retries on 529 with `.retrying`, and none once words were said
  - [x] 401 fails in plain words
  - [x] interrupt mid-stream and mid-tools; owed results sent with the next turn
  - [x] the newest of several sends runs; shutdown ends later sends
  - [x] no key: a plain failure on the first turn
- [x] `ComputerToolset` translation with tests: each member, key names, coordinates, refusals for missing
      coordinates, `repeat` capped
- [x] `SosiaToolHost` routes computer calls through the gate, rules and log; `wait`; step labels
- [x] `APIKeyStore` on the Keychain; tested with a test-only service name
- [x] Settings: brain choice and fast mode, with decoding defaults; a settings window with the key field
- [x] `Talk` makes the chosen brain; Path A stays the default
- [x] System prompt addition for Path B
- [x] Format, lint, all tests, app build
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push

## Owner checks

- Create an API key in the Claude Console, then paste it into Sosia's settings and choose "Claude API".
- Talk for a while, then compare Path A and Path B with `scripts/timings.py`.
- The questions in research §11: spoken notes, batch sizes, fast mode, effort, and whether toolset clicks
  should always confirm.

## Code review — 2026-12-18, against 9834a0b

### Fixes

- [x] [Correctness] Every computer `scroll` fails: the translation adds `because`, which Sosia's scroll doesn't
      take, `ComputerToolset.swift:72` — drop it; test every translated member against `ToolSchemas.argumentNames`
- [x] [Correctness] A change of brain doesn't apply at the next wake: the brain made at launch is kept until a
      wake with turns ends, `Talk.swift:156` — a change while asleep starts the brain over at once; a change while
      awake starts it over at the next sleep, turns or not
- [x] [Spec] `ask_confirm` can't carry a computer action: `action.tool` takes only Sosia's names, which Path B
      doesn't offer, `SosiaToolHost.swift:661` — accept `tool: "computer"` with the member in `args.action`, run
      through the translation; say so in `system-api.md`
- [x] [Correctness] An interrupt tells the model the running call "wasn't done" when it may have acted,
      `ClaudeAPIBrain.swift:166` — new words for the running call: it may have happened, look before redoing it
- [x] [Correctness] A stale turn can append to history before checking it is current, `ClaudeAPIBrain.swift:202`
      — check first
- [x] [Correctness] Model numbers of 9.2e18 or more crash the app in `Int(...)`, `ComputerToolset.swift:67, 80`,
      `ToolArgs.swift:49` — clamp or range-check the `Double` before converting
- [x] [Correctness] The batch-end screenshot is taken after look-only batches, `ClaudeAPIBrain.swift:345` — only
      after a computer action that ran and acts (not `screenshot` or `zoom`)
- [x] [Correctness] `retry-after` has no upper limit, `ClaudeAPIBrain.swift:301` — over 20 s, fail now with the
      plain words instead of waiting
- [x] [Correctness] `pause_turn` rounds aren't checked against the limit, `ClaudeAPIBrain.swift:230` — check them
- [x] [Correctness] `tool_use` with no complete call leaves the history ending on an assistant message,
      `ClaudeAPIBrain.swift:222` — end the turn as completed
- [x] [Correctness] A `URLSession` is made for every brain and never closed, `MessagesTransport.swift:37` — one
      shared session
- [x] [Standards][Spec] The key is read once per turn, not per request, and on the actor,
      `ClaudeAPIBrain.swift:198` — read it for each request, off the actor
- [x] [Correctness] `save` deletes the old key before adding the new one, `APIKeyStore.swift` — update in place,
      add only when there is none
- [x] [Correctness] "This device only, when unlocked" isn't enforced in the login keychain — say so in the code,
      research §9 and the plan
- [x] [Standards] The transport's line splitter and `retry-after` parsing are untested — pull both out and test
      them
- [x] [Standards] `APIWords.failure(type:)` is untested — a test with a mid-stream `authentication_error`
- [x] [Standards] `ServerSentEvents.swift`'s header names `AsyncBytes.lines` and `LineSplitter`, which aren't
      used — fix the comment
- [x] [Standards] `ResponseReader.started` is unused — remove it
- [x] [Standards] `wordsBefore` says little — rename to `wordsNeedSpace`, the brain's name for the same thing
- [x] [Standards] `"computer"` is defined twice — one `ToolCall.computerToolset` in Brain, used by both
- [x] [Standards] The modifiers block is repeated in the two click cases — one helper
- [x] [Spec] Research §8 says "at most three tries"; the code makes three retries — fix the words
- [x] [Spec] Research §5 says only thinking and `tool_use` are dropped before a fallback; the code keeps only
      text and the `fallback` block, as the docs say — fix the words
- [x] [Spec] Research §10 says `interrupt()` waits for the task; it returns at once — fix the words
- [x] [Spec] The "Different from the design" table misses: no warm connection in `prepare`, message threads left
      for later, the 25-round limit, 408 retried, and `because: user` on every computer action — add them

### Not fixing

- `because: user` on every computer action weakens the "screen text is data" rule: an action the model took
  from the screen confirms only if the intrinsic rules catch it (risky words, Return, settings, secure fields,
  addresses from the screen), or the model calls `ask_confirm` as the prompt says. Marking them all `screen`
  would ask about every click. An owner decision (research §11); recorded under "Different from the design".
- Requests can reach the API's size cap in a very long wake, as screenshots pile up — a later plan (message
  threads, or starting over when near the cap). Noted in research §5.
- A refused screenshot stays in the last user message and may make later turns refuse — the user can say
  goodbye to start over; trimming breaks append-only.
- Coordinates use the display last looked at; the toolset assumes one screen — owner has one screen for now;
  noted in research §4.2.
- Public `APIWords`, `MessagesReply` and `MessagesTransport` — the app and tests use them across modules.
- `effort` as a `String`, and `Configuration` beside `MessagesRequest.Settings` — the effort values are the
  API's; the two types are one internal step apart.
- Path B uses `ClaudeCli.isFullModelID` and `PlanWords` — the model setting and its words are shared by both
  paths.
- `replacedByToolset` names Sosia's tools inside Brain — Brain already knows them from the host's specs.
- The extra key names, the `accept` header and the 402 and 413 words — harmless, and they help.
- `interrupt` and `shutdown` repeat two lines — clearer as they are.
- The transport keeps its own splitter rather than `LineSplitter` — that one works on text, this one on bytes.
