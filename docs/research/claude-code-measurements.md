# Research: Claude Code as Sosia's brain — measured

**Date:** 2026-12-17
**Status:** measured on the owner's Max plan, with the owner's approval. Settles the four unknowns in
`claude-subscription-connection.md` §5.
**Covers:** start-up, time to first word, warm turns, MCP images, parallel tool calls without prompts,
interrupt, carrying on after an interrupt.

## Summary

- **Path A works for voice.** In one long-lived `claude -p` process, the first spoken word arrives **0.4–0.85 s**
  after a warm turn is sent on Opus 5.5 (effort low), Sonnet 5.5 and Haiku 5.5. That fits SPEC §9's ≤ 1.2 s
  target once the ~0.4–0.55 s voice pipeline is added.
- **Start-up is cheap and can happen early.** `initialize` is answered **~220–270 ms** after spawn, with no
  model call. Sosia can start the process at wake, or at launch, before the user speaks.
- **Images from MCP tools reach the model.** A solid red PNG returned by our `screenshot` tool was described
  as "Red."
- **Tools run with no prompt.** Parallel tool calls (three `get_time` calls in one response) ran without any
  permission prompt, with `--permission-mode dontAsk --permission-prompts none --allowedTools mcp__sosia__*`.
- **Interrupt is effectively instant.** After an `interrupt` control request, the `result` event came back in
  **2–8 ms**. The process stayed alive, and the next turn worked. The model remembered the cut-off turn and
  where it was cut ("I got interrupted after 'four'").
- **Opus 5.5 at low effort was the fastest** in this small sample: 667 ms cold, 426 ms warm. Recommendation:
  start with Opus 5.5 low (as SPEC §7.1 says), and keep the model a setting.
- All flags needed exist in the installed CLI **2.1.286**, including the hidden `--system-prompt-file` and
  `--max-turns`.

## 1. Setup

- **Script:** `scripts/measure/brain/drive.py`, with a stand-in MCP server, `scripts/measure/brain/mcp_server.py`.
  The server offers two tools: `get_time` (text) and `screenshot` (a 64×64 solid red PNG).
- **Command:**
  `claude -p --model <m> --input-format stream-json --output-format stream-json --verbose
  --include-partial-messages --tools "" --restricted --strict-mcp-config --mcp-config <cfg>
  --allowedTools "mcp__sosia__*" --permission-mode dontAsk --permission-prompts none --setting-sources ""
  --system-prompt-file <file> --disable-slash-commands --no-session-persistence --max-turns 20 [--effort low]`
- **Environment:** an allowlist only (`HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR`, `LANG`, `PATH`).
- **Working directory:** empty.
- **Sequence:**
  1. Sosia sends `{"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}`.
  2. Each turn is one frame:
     `{"type":"user","message":{"role":"user","content":"…"},"parent_tool_use_id":null,"session_id":"default"}`.
- **Size:** 10 user turns in all, on the Max plan. No API key was involved.

## 2. Results

Times are from writing the user frame. "First word" is the first `stream_event` with a `text_delta`.

| Model | Turn | First word | First tool call | Done |
|---|---|---|---|---|
| Haiku 5.5 | 1, cold: "say hello" | 2,686 ms | — | 2,799 ms |
| Haiku 5.5 | 2: call `get_time`, then say the time | 2,841 ms (after the tool) | 1,024 ms | 2,874 ms |
| Haiku 5.5 | 3: call `screenshot`, name the colour | 2,281 ms (after the tool) | 1,616 ms | 2,290 ms. Said "Red." |
| Haiku 5.5 | 4: call `get_time` three times | 1,815 ms | 1,028 ms (three calls in 150 ms) | 1,819 ms |
| Haiku 5.5 | 5: long count, interrupted at the first word | 846 ms | — | result 2 ms after interrupt |
| Sonnet 5.5 | 1, cold | 809 ms | — | 1,130 ms |
| Sonnet 5.5 | 2: long count, interrupted | 2,663 ms | — | result 8 ms after interrupt |
| Sonnet 5.5 | 3: "what did I last ask?" | 1,210 ms | — | 1,589 ms. Knew it was cut off after "four" |
| Opus 5.5, low | 1, cold | 667 ms | — | 793 ms |
| Opus 5.5, low | 2, warm | 426 ms | — | 553 ms |

**Start-up:** from spawn to the `initialize` answer took 267 ms on Haiku, 238 ms on Sonnet and 221 ms on Opus.
`system/init` comes with each turn, 4–68 ms after the user frame.

**Tool round trip in Claude Code:** from `tool_use` to the result reaching the model took 45–70 ms. That
includes the CLI, our stdio server and Python start-up. A Swift server that is already running should be
faster.

**MCP methods the CLI sent:** `initialize`, `notifications/initialized`, `server/discover`, `tools/list`, and
then `tools/call`. An empty result for `server/discover` was accepted.

**Caching:** the second and later turns read 745–2,439 tokens from cache (`cache_read_input_tokens`).
Claude Code handles prompt caching on its own.

**Variance:** one Sonnet turn took 2.7 s and Haiku's cold first turn took 2.7 s, against 0.4–1.2 s for the
rest. The sample is small. Phase 0 should repeat each case about 10 times and report medians and p95.

## 3. What this means for the design

- **One `claude -p` per conversation, started early.** Spawn and `initialize` at wake, or even at app
  launch, and hold the process idle. The first user turn then pays only the model's time to first token.
- **Interrupt by control request.** It is fast enough for the ≤ 0.4 s barge-in target, with nothing to kill
  or restart. The conversation carries on, and the model knows it was cut off. Heard-words trimming (SPEC
  §6.3) becomes a note in the next user frame saying where playback stopped. The model already knows what it
  streamed.
- **Early start (SPEC §9 point 1).** Send the turn when Smart Turn first leans "finished", and `interrupt` if
  the user carries on. The cost is a few ms plus the tokens already generated.
- **Screens via MCP images work.** No need for the API's `computer_toolset` to give the model pixels.
- **Parallel tool calls work** with no prompts, so "batching" partly exists on Path A too: the model can issue
  several of our tools in one response.
- **Words before a tool call** stream as `text_delta` before the `tool_use` block starts, so the Speaker can
  flush them at once (seen in Haiku turn 4: thinking, then three tool calls, then "Done.").

## 4. Still to check in the build

- Medians and p95 over about 10 runs per case, with a real screenshot (1280 px, JPEG) and a real AX snapshot
  attached.
- Behaviour when the plan limit is reached, and when signed out. Lathe's plain-words messages apply.
- Whether `--restricted` together with `--tools ""` hides anything we need. Nothing was missing in these runs.
- The CLI updates itself. Pin a minimum version (2.1.286, the one measured), and check `--version` at
  launch.
