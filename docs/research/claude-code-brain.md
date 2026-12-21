# Research: the Claude Code brain (Path A) and the API brain (Path B)

**Date:** 2026-12-17
**Status:** research done and measured on the Max plan. One design choice is open for the owner (§3.4: tools in-process over the control channel, or the planned MCP shim and Unix socket).
**Covers:** the installed `claude` CLI and its flags; the stream-json protocol; MCP for Sosia's tools; latency, image, interrupt and permission measurements; errors and plan limits; the Swift `Brain` protocol; short notes on Path B.

## Summary

- **The installed CLI, 2.1.286, has every flag we need.** That includes `--restricted`, `--permission-prompts none`, and the hidden `--system-prompt-file` and `--max-turns`. No update is needed (§1).
- **One long-lived `claude -p` process works as a voice brain.** It took several turns, ran MCP tools with no prompt, and stopped at once on `interrupt` (§4).
- **Measured on the Max plan (one sample each, so treat as rough):**
  - Process start to ready (answers `initialize`): 0.22–0.50 s.
  - First words, first turn: Opus 5.5 at effort low 0.52–0.75 s; Sonnet 5.5 0.96 s; Haiku 5.5 1.15 s.
  - First words, later turn in the same process: Opus low 0.59 s; Sonnet 1.02 s.
  - `interrupt` to stream stopped: **2 ms**, with no words after it.
  - A tool round trip through MCP: 12–23 ms, outside the model.
  - A whole "say something, take a screenshot, answer" turn on Opus low: 1.56 s.
- **Images from MCP tools reach the model.** Haiku 5.5 and Opus 5.5 both named the colour of a solid green PNG (§4.4).
- **Opus 5.5 at effort low was the fastest model measured**, and spoke before its tool call. Haiku 5.5 thought for 0.7–1 s before answering, even on trivial prompts, at its default effort.
- **New finding: Sosia's tools can live inside Sosia, with no second binary and no socket.** The CLI accepts an MCP server of type `sdk` and routes its JSON-RPC over the same stdin/stdout control channel as an `mcp_message` control request. This is how the official Agent SDKs host in-process tools. It was verified at no cost up to `tools/list`. `tools/call` over this path was not exercised live (§3.4).
- **Errors are readable from the stream:** `rate_limit_event`, an assistant `error` code, and a `result` with `is_error` (§5).
- **The `Brain` protocol in SPEC §7 needs one change.** On Path A, the CLI waits for each tool result, so tools cannot come back to the caller as `toolCalls`. Both brains should call an injected `ToolHost` instead (§6).
- **Path B:** raw `URLSession` SSE to `/v1/messages` with `anthropic-version: 2026-10-21`. `computer_toolset_20260801` is confirmed as SPEC §7.3 describes, with some request details to note (§7).

## 1. The installed CLI

- `~/.local/bin/claude` links to `~/.local/share/claude/versions/2.1.286`. Versions 2.1.76 and 2.1.162 are also on disk.
- `claude --version` prints `2.1.286 (Claude Code)`.
- Signed in: **yes**. Plan type: **max** (from `claude auth status --json`; only `loggedIn` and `subscriptionType` were read).
- Lathe's research says 2.1.316 was installed on 2026-12-03. This Mac has 2.1.286. Sosia does not need 2.1.316.

### 1.1 Flags, checked against `claude --help` on 2.1.286

| Flag | In `--help` | Accepted in a run |
|---|---|---|
| `--tools ""` | yes | yes |
| `--restricted` | yes | yes, together with `--tools ""` |
| `--strict-mcp-config`, `--mcp-config` | yes | yes (file path or JSON string) |
| `--allowedTools mcp__sosia__*` | yes | yes |
| `--permission-mode dontAsk` | yes (also `acceptEdits`, `auto`, `bypassPermissions`, `manual`, `plan`) | yes |
| `--permission-prompts none` | yes (`host` or `none`) | yes. The docs say it needs 2.1.259 or later. |
| `--setting-sources ""` | yes | yes |
| `--system-prompt-file` | **hidden** | yes. The first-turn cache write was about 980 tokens, so our short prompt replaced Claude Code's long default. |
| `--max-turns` | **hidden** | yes |
| `--include-partial-messages`, `--input-format`, `--output-format stream-json`, `--verbose` | yes | yes |
| `--model` | yes | yes. See the Haiku note below. |
| `--effort low…max` | yes | yes |
| `--resume`, `--session-id`, `--no-session-persistence` | yes | `--no-session-persistence` used. `--resume` not run. |
| `--disable-slash-commands` | yes ("Disable all skills") | yes |

Also present and relevant: `--replay-user-messages`, `--system-prompt-snapshot on|off`, `--fallback-model`, `--exclude-dynamic-system-prompt-sections`, `--safe-mode`, `--bare`.

- **Do not use `--bare`.** It never reads OAuth or the keychain, so it cannot use the plan.
- **Do not use `--safe-mode`.** It also turns off MCP servers.

**The Haiku alias.** In 2.1.286 the `initialize` model list has `haiku` → `claude-haiku-4-5-20251001` (Haiku 4.5). Haiku 5.5 is not listed. `--model claude-haiku-5-5` still works: the stream reports `claude-haiku-5-5`. But the CLI writes `[claude-code:unrecognized_model]` to stderr, and the process exits 1 at the end. Always pass full model ids, never aliases. The other rows: `default` and `opus` → `claude-opus-5-5`, `sonnet` → `claude-sonnet-5-5`. Every row except `haiku` offers efforts low to max. By 2026-12-21 the list had eleven rows, full ids among them, and Opus 4.6 offers low, medium, high and max (no `xhigh`); Sosia offers each under its `resolvedModel` (model-list.md §1, plan 42).

### 1.2 Versions and the 7-day rule

From `https://registry.npmjs.org/@anthropic-ai/claude-code`, read 2026-12-17 20:07 GMT. Dist-tags: `stable` 2.1.345, `latest` 2.1.352.

| Version | Published (UTC) | Note |
|---|---|---|
| 2.1.259 | 2026-09-02 | first with `--permission-prompts` (docs) |
| 2.1.283 | 2026-09-25 | MCP images also saved to a file (docs) |
| **2.1.286** | 2026-09-30 | installed; everything here measured on it |
| 2.1.302 | 2026-10-16 | `-p` starts in Manual mode when no mode is set (docs). We always set one. |
| 2.1.316 | 2026-10-31 | Lathe's minimum |
| 2.1.341 | 2026-12-09 | 7 days old |
| 2.1.345 | 2026-12-10 19:01 | `stable`; reached 7 days old at 2026-12-17 19:01 |
| 2.1.346 to 2.1.352 | 2026-12-11 to 12-17 | too new |

**Recommendation:** set the minimum to **2.1.286** and stay on it for now. If an update is ever wanted, 2.1.345 (`stable`) qualifies. It may list Haiku 5.5 under its alias, but that is unverified. Do not install or update as part of this work.

## 2. The stream-json protocol

Sources: the measured runs (§4); Lathe's `ClaudeCli.swift` and `ClaudePlanCall.swift`; the Agent SDK Python source (`claude-agent-sdk-python` 0.2.199: `_internal/query.py`, `types.py`, `client.py`); and the docs pages `code.claude.com/docs/en/headless` and `…/agent-sdk/typescript`.

### 2.1 Frames Sosia writes, one JSON object per line on stdin

**User turn:**

```json
{"type":"user","uuid":"<new uuid>","message":{"role":"user","content":"…"},"parent_tool_use_id":null,"session_id":"default"}
```

- `content` may also be an array of blocks (text, image).
- Optional fields:
  - `shouldQuery: false` adds the message to the history without a model call. It was acknowledged as a `result` with `num_turns: 0` and cost 0.
  - `priority: "now" | "next" | "later"` controls a message sent while a turn is running.
  - `client_composed: true` stops `/` and `@` expansion (needs 2.1.248 or later).
- Give every message a new `uuid`. The `result` then carries `user_message_uuid(s)`, so each answer can be matched to its turn.

**Control request:**

```json
{"type":"control_request","request_id":"<id>","request":{"subtype":"interrupt"}}
```

Subtypes seen in the SDK: `initialize`, `interrupt` (optional `cancel_queued: true`), `set_model`, `set_permission_mode`, `mcp_status`, `mcp_reconnect`, `mcp_toggle`, `get_context_usage`, `get_usage` (Lathe: `skip_behaviors: true`), `rewind_files`, `stop_task`.

**Answer to a CLI control request** (for `mcp_message`, §3.4):

```json
{"type":"control_response","response":{"subtype":"success","request_id":"<their id>","response":{…}}}
```

### 2.2 Events Sosia reads on stdout

Observed, in order, for one turn:

1. `control_response` to our `initialize`. It holds `models`, `capabilities` (`ui_surface_v1`), `fast_mode_state`, `current_permission_mode`, `pid` and an `account` object. **Sosia must never read or log `account`.**
2. `command_lifecycle` (`state: queued`, …): one per user frame.
3. `system/init`. **It comes once per turn, after each user frame, not at process start.** It reports `model`, `tools` (e.g. `mcp__sosia__get_time`), `mcp_servers` with `status`, `permissionMode`, `apiKeySource: "none"`, `claude_code_version` and `capabilities`. 2.1.286 lists `interrupt_receipt_v1`, `interrupt_cancel_queued_v1`, `msg_lifecycle_v1`, `sdk_mcp_tools_list_changed`, `sdk_mcp_manifests`, `mcp_read_resource_v1`, `mcp_tool_ui_meta_v1` and `ui_surface_v1`. It also lists three built-in plugins that load even with `--setting-sources ""`.
4. `system/status` (`requesting`).
5. `stream_event`: the raw API stream events (`message_start`, `content_block_start`, `content_block_delta`, `content_block_stop`, `message_delta`, `message_stop`).
   - Text arrives as `text_delta`.
   - Thinking arrives as an empty `thinking_delta` then `signature_delta`, with `system/thinking_tokens` estimates alongside.
   - A tool call is a `content_block_start` of type `tool_use` named `mcp__sosia__<tool>`, then `input_json_delta`.
6. `assistant`: the whole content block, after it finishes. It carries an `error` field on failure.
7. `user` with a `tool_result` block. Content is `["text"]` or `["image"]`.
8. `rate_limit_event` (§5).
9. `result`: `subtype`, `is_error`, `num_turns`, `duration_ms`, `stop_reason`, `terminal_reason` (`completed`, `aborted_streaming`, `api_error`), `usage`, `total_cost_usd`, `permission_denials`, `api_error_status`.

Also documented: `system/api_retry` (with an `error` category), `system/permission_denied`, `conversation_reset`, and `control_cancel_request`. The CLI sends `control_cancel_request` when it gives up on a control request it made to us, such as a tool call after an interrupt.

### 2.3 Several turns in one process

- The process stays up between turns. After each `result`, it waits for the next user frame.
- Closing stdin ends it in 0.6–0.8 s.
- Each turn gets its own `system/init` and `result`.
- The prompt cache carries across turns. Turn 2 read 718–811 tokens from cache.
- `--max-turns` counts model requests **per user turn**. A turn with three tool calls reported `num_turns: 4`. Set it to about 25 so one task can take many steps.

### 2.4 Interrupt

- Send `{"subtype":"interrupt"}`. On 2.1.286, the reply is a receipt: `{"still_queued":[]}`.
- Then come a synthetic `user` message, `"[Request interrupted by user]"`, and a `result` with `subtype: error_during_execution`, `is_error: true` and `terminal_reason: aborted_streaming`.
- The partial reply stays in Claude Code's history. Words that were never played are still "said" (SPEC §6.3), so the next frame should say where the user cut in.
- Add `cancel_queued: true` (capability `interrupt_cancel_queued_v1`) so a frame sent early, under SPEC §9.1, is dropped rather than run after the interrupt.

## 3. Sosia's tools over MCP

### 3.1 What Claude Code sends to a stdio MCP server

Logged by the spike server. Claude Code 2.1.286 sends, in order:

1. `server/discover` with id `server-discover-probe-1`. Answering `{}` is accepted, as Lathe found.
2. `initialize`, with `protocolVersion: "2025-11-25"`, client capabilities `roots.listChanged` and `elicitation` (form and url), and `clientInfo` `claude-code` 2.1.286. We echoed the version back, and Lathe's `2024-11-05` also works.
3. `notifications/initialized`. It has no id, so we send no reply.
4. `tools/list`.
5. `tools/call`, with `params: {"name": "get_time", "arguments": {}, "_meta": {"claudecode/toolUseId": "toolu_…", "progressToken": 2}}`.
   - `claudecode/toolUseId` is the same id as the `tool_use` block in the stream, so Sosia can match a call to what the overlay shows.
   - No `ping` was seen. Still answer `ping` with `{}`, and any unknown method with `{}` (Lathe's rule).

The stdio server starts **lazily, at the first user frame**: a run with no user frame never started it.

The server's environment is not the allowlist Sosia gave the CLI. It contains:

- the CLI's own `CLAUDE_CODE_SESSION_ID`, `CLAUDE_CODE_MESSAGING_SOCKET` and `CLAUDE_CODE_MESSAGING_TOKEN`. These were checked by hash against this session's values: they are the child's own, not leaked from the parent.
- `CLAUDECODE`, `AI_AGENT` and `CLAUDE_PROJECT_DIR`;
- login-shell variables such as `CPATH` and `SDKROOT`, which suggests the CLI merges the user's shell environment.

So **the shim must never log or forward its environment.**

### 3.2 Tool shapes

- **Tool:** `{"name", "description", "inputSchema": {JSON Schema}}`. Seen by the model as `mcp__sosia__<name>`.
- **Allow rule:** `--allowedTools "mcp__sosia__*"`. The permissions docs say an allow glob is valid only after a literal `mcp__<server>__` prefix. A bare `mcp__*` allow rule is ignored.
- **Result:**
  - `{"content":[{"type":"text","text":…}]}`, or
  - `{"content":[{"type":"image","data":"<base64>","mimeType":"image/png"}]}`.
  - `isError: true` marks a failure.
- **Approval before running:** `_meta["anthropic/requiresUserInteraction"]: true` on a tool would force an approval, which is then denied under `dontAsk`. Do not set it. Sosia's own confirm gate does that job.

### 3.3 Limits that matter for Sosia's tools

From `code.claude.com/docs/en/mcp`.

- **Images reach the model.** The docs say MCP images (PNG, JPEG, GIF, WebP) are shown inline and "may be scaled down or compressed". Measured in §4.4.
- **Images are also saved to disk.** From 2.1.283, Claude Code saves the original image bytes under `~/.claude/projects/…/tool-results/` unless session persistence is off. **With `--no-session-persistence`, no image file and no transcript are written.** That matters for SPEC §11, "nothing stored locally".
- **Text results over 50,000 characters, or over `MAX_MCP_OUTPUT_TOKENS` (default 25,000 tokens), are written to a file.** The model then gets only a path, which it cannot read with our tools off. So `ui_snapshot` must cap itself well below that, for example 20,000 characters.
- **Time limits are not a problem for `ask_confirm`, which waits for a key press.** The stdio idle limit is 30 minutes, and `MCP_TOOL_TIMEOUT` defaults to about 28 hours. Calls in `-p` runs are not moved to the background.

### 3.4 Two ways to connect Sosia's tools

**(a) As decided: an MCP shim plus a Unix socket.**

- `--mcp-config` names `Sosia --mcp-shim <socket>`.
- The shim speaks stdio JSON-RPC to the CLI and relays `tools/list` and `tools/call` to the app over a Unix socket.
- The socket is in a 0700 folder. The shim proves itself with a per-run secret. The secret goes in the config's `env` block, in a 0600 file, never on the command line. The app also checks the peer's uid (`getpeereid`).
- Cost: a second entry point, a socket server, a secret, and a relay to test.

**(b) New option: in-process tools over the control channel (`"type":"sdk"`).**

```
--mcp-config '{"mcpServers":{"sosia":{"type":"sdk","name":"sosia"}}}'
```

- The CLI then sends each JSON-RPC message to Sosia as a control request on stdout:

  ```json
  {"type":"control_request","request_id":"…","request":{"subtype":"mcp_message","server_name":"sosia","message":{…JSON-RPC…}}}
  ```

- Sosia answers on stdin with `{"type":"control_response","response":{"subtype":"success","request_id":"…","response":{"mcp_response":{…JSON-RPC reply…}}}}`.
- A notification still gets an answer, with `{"jsonrpc":"2.0","result":{}}`.
- This is exactly how the Python and TypeScript Agent SDKs host in-process tools (`query.py`, the `mcp_message` branch).
- **Verified at no model cost:**
  - `initialize`, `notifications/initialized` and `tools/list` came over the channel 0.22 s after start, **before any user frame**;
  - `system/init` showed `mcp__sosia__get_time`, `status: connected`, `source: sdk`;
  - `mcp_status` listed the tool.
- **Not verified live:** `tools/call` over this path. It would cost a model call, and the budget was spent. It is the path the SDKs rely on.
- **Gains:**
  - no shim binary, no socket, no secret, no second process;
  - tools are connected before the first turn, so no lazy start lands on turn 1;
  - on interrupt, the CLI sends `control_cancel_request` for the pending call, so Sosia can cancel an action in flight.
- **Risk:** the control protocol is the SDKs' private wire format, so it can change. The same is true of everything else on the stream. The docs say only an SDK host can register an `sdk` server, which is what Sosia would be. The login still never leaves the unmodified CLI.

**Recommendation:** build (b) first, because it is smaller and faster. Prove `tools/call` in the first live gate. Keep (a) as the fallback if the gate fails. This changes SPEC §7.2's "Sosia binary in MCP-server mode", so the owner should agree.

### 3.5 A Swift MCP SDK?

- The official `modelcontextprotocol/swift-sdk` 1.0.0 was published 2026-12-16, so it **fails the 7-day rule**. 0.12.1 (2026-05-07) qualifies.
- Either version pulls in swift-nio, swift-crypto, swift-log, swift-system and Yams, and needs macOS 15 and swift-tools 6.2.3.
- **Do not use it.** The server side needed here is four methods plus defaults, about 150 lines of hand-written Swift, and Lathe's `InertToolServer.swift` already has the shape.

## 4. Measurements on the Max plan

**Setup:**

- Spike files: `/private/tmp/claude-501/s/498792260002/scratchpad/brain/`. They are `tools/mcp_server.py` (stdio MCP server with `get_time` and `screenshot`, which returns a 64×64 solid green PNG), `tools/driver.py`, `tools/sdk_mcp_probe.py` and `system.md`. The working directory was the empty `cwd/`. Logs are in `logs/<run>/`.
- Environment allowlist: `HOME USER LOGNAME SHELL TMPDIR LANG PATH`, and nothing else. `apiKeySource` was `none` in every run.
- **12 model requests in all:** Haiku 6, Sonnet 2, Opus 4.

**Command** (paths shortened):

```
claude -p --model <id> --input-format stream-json --output-format stream-json --verbose \
  --include-partial-messages --tools '' --restricted --system-prompt-file system.md \
  --setting-sources '' --strict-mcp-config --mcp-config mcp.json --allowedTools 'mcp__sosia__*' \
  --permission-mode dontAsk --permission-prompts none --disable-slash-commands \
  --no-session-persistence --max-turns 20 [--effort low]
```

The `mcp.json` used: `{"mcpServers":{"sosia":{"command":"/usr/bin/python3","args":["-I","…/mcp_server.py","<log>"]}}}`.

Nothing prompted for login or permission.

### 4.1 Start-up

| | Haiku run (first) | Sonnet | Opus | Opus tools |
|---|---|---|---|---|
| spawn → `initialize` answered | 474 ms | 221 ms | 247 ms | 256 ms |
| first user frame → `system/init` | 54 ms | 65 ms | 63 ms | 76 ms |
| stdin closed → exit | 613 ms | 722 ms | 726 ms | 769 ms |

The dry run with no user frame answered `initialize` in 496 ms. The first runs are slower, probably because of a cold disk cache.

**So:** start the process at app launch or at wake, and it is ready well inside the time the user takes to speak.

### 4.2 Time to first words

Measured from writing the user frame to the first `text_delta`.

| Model | Turn | First event | First words | Turn done | Thinking |
|---|---|---|---|---|---|
| Haiku 5.5 (default effort) | 1, cold, "Reply with exactly: ready." | 1151 ms | 1151 ms | 1161 ms | 0 tokens |
| Haiku 5.5 | 3, warm, counting prompt | 568 ms (thinking) | **1321 ms** | interrupted | ~0.75 s of thinking |
| Haiku 5.5 | 2, warm, tool task | 896 ms (thinking) | — (tool first) | 4642 ms | 158 tokens |
| Sonnet 5.5 (default effort) | 1, cold | 963 ms | 963 ms | 974 ms | 0 |
| Sonnet 5.5 | 2, warm | 1019 ms | 1019 ms | 1031 ms | 0 |
| **Opus 5.5, effort low** | 1, cold | 747 ms | **747 ms** | 839 ms | 0 |
| **Opus 5.5, effort low** | 2, warm | 587 ms | **587 ms** | 593 ms | 0 |
| **Opus 5.5, effort low** | 1, cold, tool task | 517 ms | **518 ms** ("One moment.") | 1625 ms | 0 |

These are single samples. The network varies, so take the spread as ±0.3 s. **Even so, Opus low is not slower than the smaller models through the CLI.** Haiku at its default effort spends time thinking before it speaks, so pass `--effort low` for Haiku too.

### 4.3 Tool steps

- The **Haiku** turn "call get_time, then screenshot, then get_time, then name the colour" made 3 MCP calls and 4 model requests in 4.6 s.
  - `tool_use` event to `tool_result` event: 23, 17 and 11 ms. MCP plus the CLI is negligible.
  - Tool result to the next `message_start` (the model's own latency per step): 1.27 s, 0.62 s and 0.56 s.
- The **Opus low** turn "say 'one moment', call screenshot, name the colour" ran like this:
  - words at 0.52 s;
  - `tool_use` complete at 1.01 s;
  - image result at 1.04 s;
  - answer at 1.87 s;
  - `duration_ms` 1556.
- **That is inside SPEC §9's 1–2 s for one see-then-act step, and words came before the action, as §9.5 wants.**

### 4.4 Images from MCP tools

- Both runs returned `tool_result` content `["image"]`.
- Haiku 5.5 answered "The main colour of the screenshot is green." Opus 5.5 answered "Green."
- **Images reach the model.** The resolution at which they reach it was not measured.

### 4.5 Interrupt

- Haiku, a long counting reply, interrupted after the second text delta:
  - `control_response` 1 ms after sending;
  - `result` (`aborted_streaming`) 2 ms after;
  - 0 text deltas after the interrupt.
- **The ≤ 0.4 s barge-in target is limited by audio, not by the brain.** Killing the process and resuming is not needed as a fallback for speed.

### 4.6 Permissions

- Four MCP calls across two runs ran with no prompt.
- `permission_denials: []` every time, and no `permission_denied` events.
- `current_permission_mode` was `dontAsk`.

### 4.7 Not measured

- `--resume` restart time. It is not needed given §4.5, and `--no-session-persistence` rules it out anyway (§8).
- A rate-limited stream. The plan was not near its limits: the 5-hour window was 30–32% used and the 7-day window 6%.
- Image resolution as the model sees it.
- `tools/call` over the `sdk` channel (§3.4).

## 5. Plan limits and errors

### 5.1 How each failure shows up

| Situation | What shows up | Source |
|---|---|---|
| CLI missing | `ClaudeCli.find` finds nothing in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` or `PATH` | Lathe |
| CLI too old | `claude --version` below the minimum | Lathe |
| Not signed in | `auth status --json` gives `loggedIn: false`. On a turn: `assistant` with `error: "authentication_failed"` and text `Not logged in · Please run /login`, then `result` with `is_error: true`, `subtype: success` and `terminal_reason: api_error`. Exit 1. | **measured** with an empty `HOME`, no model call |
| Plan state, each turn | `rate_limit_event.rate_limit_info`: `status` (`allowed`, `allowed_warning` or `rejected`), `rateLimitType` (`five_hour`, `seven_day`, `seven_day_opus`, `seven_day_sonnet` or `overage`), `resetsAt` (Unix seconds), `unifiedWindows.{five_hour,seven_day}.{utilization,resetsAt}`, `overageStatus`, `isUsingOverage` | measured shape; SDK `types.py` |
| Limit used up | `rate_limit_event` with `status: rejected`; `assistant.error: "rate_limit"`; `result.is_error` with `api_error_status: 429`. `errorCode: "credits_required"` when included usage is gone. | SDK types and docs; not measured |
| Transient API failure | `system/api_retry` with `attempt`, `retry_delay_ms`, `error_status` and `error` (`overloaded`, `server_error`, …) | docs |
| Other assistant errors | `billing_error`, `invalid_request`, `server_error`, `unknown` | SDK `AssistantMessageError` |
| Process died | stdout closes; exit status; first 4 KB of stderr (Lathe's `ChildProcess`) | Lathe |

### 5.2 What Sosia should say (spoken, short)

- **Missing:** "I can't reach Claude. Claude Code isn't installed on this Mac."
- **Too old:** "Claude Code needs an update before I can use it. Run `claude update` in Terminal."
- **Signed out:** "Claude Code isn't signed in. Open Terminal and run `claude auth login`, then try again."
- **Limit used up:** "Your Claude plan's session limit is used up. It resets at 21:30." Name the window: session, weekly, weekly Opus or weekly Sonnet. Do not retry, because the window resets in hours (Lathe's `PlanWords.planLimit`).
- **Warning, once per window:** "Heads up: you've used most of this session's Claude limit." Show it on screen. Don't interrupt the user to say it.
- **Retrying:** speak nothing for the first retry. After about 4 s: "Claude is slow to answer, still trying."
- **Crashed:** "Something went wrong with Claude. I've restarted it. Please say that again." Restart the process.

Lathe's `PlanWords`, `PlanSignIn`, `PlanModel.fromHandshake` and `PlanUsage` can be reused almost unchanged. Feed `planLimit` from `rate_limit_event` instead of from relay headers.

## 6. The `Brain` protocol

### 6.1 The problem with SPEC §7 as written

SPEC §7 returns `toolCalls` to the caller and takes `toolResults` back in the next `TurnInput`. That fits Path B. It does not fit Path A, where the CLI blocks inside its own loop until the MCP reply arrives.

The way to make both paths the same: **the caller hands each brain a `ToolHost`, and both brains call it.**

- On Path A, the CLI calls it through MCP.
- On Path B, Sosia's own loop calls it.

The event stream then only *reports* tool activity, for the overlay, the log and the Speaker.

### 6.2 Proposed shape

```swift
public protocol ToolHost: Sendable {
    var tools: [ToolSpec] { get }                       // name, description, JSON schema
    /// Runs one call. The Safety gate lives here. Throwing = isError result.
    func call(_ call: ToolCall) async -> ToolResult     // ToolResult: [.text(String) | .image(Data, mime)]
}

public struct TurnInput: Sendable {
    public var id: UUID                                 // becomes the stream-json `uuid`
    public var text: String
    public var images: [ImageAttachment] = []           // e.g. a frame attached up front (§9.4)
    public var cutIn: String? = nil                     // "you were cut off after: …" (SPEC §6.3)
    public var provisional = false                      // early start (§9.1): only read-only tools may run
}

public enum BrainEvent: Sendable {
    case thinking                                       // thinking block started: show "working"
    case words(String)                                  // text delta, straight to the Speaker
    case toolStarted(ToolCall)                          // Speaker flushes its partial sentence now (§9.5)
    case toolFinished(id: String, ok: Bool)
    case limit(PlanLimitInfo)                           // rate_limit_event, for the overlay
    case done(TurnEnd)                                  // .completed / .interrupted / .failed(spokenWords)
}

public protocol Brain: AnyObject, Sendable {
    /// Warm up: spawn the CLI and connect tools (A), or open the HTTPS connection (B).
    func prepare() async throws
    func send(_ input: TurnInput) -> AsyncThrowingStream<BrainEvent, Error>
    /// Barge-in or Esc-Esc. Returns when the turn has stopped.
    func interrupt() async
    /// Confirms a provisional turn (§9.1), so mutating tools may run.
    func confirm(_ turn: UUID)
    func shutdown() async
}
```

### 6.3 Path A: `ClaudeCodeBrain`, an actor

- **One `ChildProcess`** (Lathe's, unchanged) per conversation.
- **One reader task** parses lines into events, routed by type:
  - text deltas become `.words`;
  - `content_block_start(tool_use)` becomes `.toolStarted`;
  - a `result` becomes `.done`;
  - control requests (`mcp_message`) go to the `ToolHost`, and each answer is written back;
  - `control_cancel_request` cancels the matching tool task.
- **`send`** writes a user frame. If a turn is still running, it first sends `interrupt` with `cancel_queued: true`.
- **`interrupt`** writes the control request and waits for the `result`. If none arrives within 1 s, it kills the process group and starts a new conversation, seeded with one `shouldQuery: false` summary frame.
- **The early start:**
  - Sosia sends a provisional turn when Smart Turn leans "finished".
  - While the turn is provisional, the `ToolHost` holds any call to a mutating tool. Holding is possible because the CLI waits for the MCP reply.
  - When the turn is confirmed, the held calls run.
  - If the user keeps talking, Sosia sends `interrupt`, then resends the whole utterance as a new turn. The interrupted one stays in the history as interrupted, so the new frame says "(continuing what I was saying)".

### 6.4 Path B: `ClaudeAPIBrain`, an actor

- It keeps its own append-only `messages`, streams `/v1/messages` and maps the SSE events to the same `BrainEvent`s.
- On `stop_reason: tool_use`:
  - for `computer_toolset` members, it runs the batch in order and stops at the first failure;
  - for Sosia's own tools, it calls the `ToolHost`;
  - then it appends every result in one user message, and loops.
- **`interrupt`** cancels the `URLSession` task. Unlike Path A, it can trim the last assistant message to the words actually heard.

### 6.5 Shared rules

The Speaker treats `.toolStarted` as "flush now". Both brains emit `.words` before `.toolStarted` when the model speaks first, which Opus did in §4.3.

## 7. Path B notes

- **Request:**
  - `POST https://api.anthropic.com/v1/messages`.
  - Headers `x-api-key`, `anthropic-version: 2026-10-21` and `content-type: application/json`. Body `"stream": true`.
  - On this API version, `temperature`, `top_p` and `top_k` return a 400.
- **Streaming in Swift:** `URLSession.bytes(for:)`, then `.lines`, parsing `event:` and `data:` pairs.
  - Events: `message_start`, `content_block_start`, `content_block_delta` (`text_delta`, `input_json_delta`, `thinking_delta`, `signature_delta`), `content_block_stop`, `message_delta` (with `stop_reason`), `message_stop`, `ping` and `error`.
  - These are the same events the CLI forwards as `stream_event`, so one parser can serve both brains.
- **Effort:** `output_config: {"effort": "low"}`.
  - Opus 5.5 cannot turn thinking off (a 400 at every effort), and its default effort is `medium`, so set `low` explicitly.
  - Sonnet 5.5 turns thinking off with `thinking: {"type": "between_tools"}`, at effort `high` or below.
  - Haiku 5.5 accepts `{"type": "disabled"}` at `high` or below.
  - On Opus 5.5 and Sonnet 5.5, text *between* tool calls can come back as empty progress `thinking` blocks unless `display: "updates"` is set (beta `thinking-display-updates-2026-08-18`). Check that "speak before acting" still works there.
- **Do not force `tool_choice`:** `any` or `tool` returns a 400 on Opus 5.5 and Sonnet 5.5.
- **Refusals:** check `stop_reason` before reading content. On `refusal`, say so aloud. The server-side `fallbacks: "default"` (beta `server-side-fallback-2026-07-01`) is worth turning on.
- **Computer use** (`platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool`, read 2026-12-17):
  - Add `{"type":"computer_toolset_20260801"}`, with no beta header.
    - It has **no display-size fields**: `display_width_px`, `display_height_px`, `name` and `enable_zoom` are rejected.
    - Optional fields: `configs` (e.g. `{"zoom":{"enabled":false}}`), `cache_control`, `allowed_callers`.
  - It has 17 members: `screenshot`, `zoom` (`region`), `left_click`, `right_click`, `middle_click`, `double_click`, `triple_click`, `left_click_drag`, `mouse_move`, `left_mouse_down`, `left_mouse_up`, `cursor_position`, `scroll`, `type`, `key` (with `repeat`), `hold_key` and `wait`.
  - Each call is a `tool_use` whose `name` is the member, with `"toolset_name":"computer"` and no `action` field.
  - Several calls can come in one response, run in order. Every one needs a `tool_result` that echoes `toolset_name`.
    - When an action fails, the actions after it get `is_error` with the exact text "Not executed: an earlier computer action in this turn failed."
  - Screenshot size: at most **2,576 px on the long edge and 4,784 visual tokens** (⌈w/28⌉×⌈h/28⌉). The API rejects bigger images rather than shrinking them.
    - On Retina, send at 1x or halve the coordinates.
    - Coordinates are in the screenshot's pixels.
  - It must not share a request with a custom tool named `computer`. Sosia's own tools are fine alongside it.
- **Caching:** `cache_control` on the system prompt and tools.
  - Mid-conversation `{"role":"system"}` messages keep the prefix stable. Use them for the voice note (SPEC §6.4) instead of editing the system prompt.
  - Message threads (beta `message-threads-2026-08-12`, a `thread` field) send only the new messages. They are best-effort, so keep the full history to replay.
- **The key:** a Keychain generic password (`kSecClassGenericPassword`, service `Sosia`, account `anthropic-api-key`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
  - Read it only to build the request header.
  - Never log it, and never put it in an environment variable or a child's environment.
- **Fast mode:** on Opus 5.5 it is `speed: "fast"` at 2x the price.
  - Through the CLI, the plan reports `fast_mode_state: off` with reason `sdk_opt_in_required`. It would need `fastMode: true` in settings, and extra usage, which this account has turned off.
  - So it is not available on Path A as things stand.

## Recommendations for the plan

### Package layout (inside SPEC §5's `Brain` package)

```
Packages/Brain/Sources/Brain/
  Brain.swift              protocol, TurnInput, BrainEvent, TurnEnd, ToolHost, ToolSpec, ToolCall, ToolResult
  JSON.swift               small JSONValue enum + line splitter (Lathe's LineSplitter)
  StreamParser.swift       API stream events → BrainEvent (shared by A and B)
  ClaudeCode/
    ChildProcess.swift     Lathe's, as is (posix_spawn, own process group, kill(-pid))
    ClaudeCli.swift        find, version, minimumVersion = "2.1.286", allowlist, empty cwd, arguments
    ControlChannel.swift   request ids, control_request/response, mcp_message routing, cancel
    McpServer.swift        JSON-RPC: server/discover, initialize, notifications/*, tools/list, tools/call, ping, default {}
    ClaudeCodeBrain.swift  the actor
    PlanState.swift        Lathe's PlanWords / PlanSignIn / PlanModel / PlanUsage, fed by rate_limit_event
  ClaudeAPI/
    MessagesClient.swift   URLSession SSE
    ClaudeAPIBrain.swift   history, tool loop, computer_toolset batches
    KeyStore.swift         Keychain
Packages/Brain/Sources/FakeClaude/   test-only executable (see Tests)
```

### Fixed flags for Path A

```
-p --model <full id> --effort low
--input-format stream-json --output-format stream-json --verbose --include-partial-messages
--tools "" --restricted --setting-sources "" --strict-mcp-config
--mcp-config '{"mcpServers":{"sosia":{"type":"sdk","name":"sosia"}}}'
--allowedTools "mcp__sosia__*" --permission-mode dontAsk --permission-prompts none
--system-prompt-file <app support>/system.md --system-prompt-snapshot off
--disable-slash-commands --no-session-persistence --max-turns 25
```

- Environment: Lathe's allowlist, plus `PATH` with the CLI's folder. Add **no** `ANTHROPIC_*` variables and **no** `ANTHROPIC_BASE_URL`.
- Working directory: one empty folder per app run.
- Models: full ids `claude-opus-5-5` (default), `claude-sonnet-5-5`, `claude-haiku-5-5`. Never the aliases.

### Order of work

1. **Port the CLI basics from Lathe.** `ChildProcess`, the `ClaudeCli` basics and `PlanState`, with their unit tests.
2. **Build `ControlChannel` and `McpServer`,** and unit-test them with the fake CLI.
3. **Build `ClaudeCodeBrain`:**
   - `prepare` sends `initialize`; the `sdk` server connects;
   - `send`, `interrupt`, `confirm` and `shutdown`;
   - a reader task routes the events.
4. **Live gate.** Run it once, by hand, on the plan, at about 4 model requests:
   - a text turn;
   - a `tools/call` over `sdk` that returns an image (proves §3.4 (b));
   - an interrupt;
   - a second turn.
   If `tools/call` fails over `sdk`, switch to option (a), the shim and socket, before going further.
5. **Wire the brain to the rest of the app,** with a stub `ToolHost` (`get_time`, `screenshot` from Eyes), into the Speaker and Listener.
6. **Build `ClaudeAPIBrain`** once a key exists. Use the same `ToolHost` and the same tests with a fake SSE server (`URLProtocol` stub).
7. **Phase 0 benchmark.** Run each model 10 times on the same prompts, reading first-word time from the stream. This costs plan usage, so ask first.

### Tests

**`FakeClaude`** is a small Swift executable target, so the tests do not depend on Node or Python. Each scenario is a JSON script, named in a test-only variable that the test passes explicitly. The script says what to print after each line of input. The fake records its argv, environment and working directory to a file for checks.

Unit tests that run the fake:

- **Arguments:** the arguments include every fence flag, and never `--bare` or `--dangerously-skip-permissions`.
- **Environment:** an allowlist. `ANTHROPIC_API_KEY`, `CLAUDE_CODE_*` and the proxy variables are dropped (Lathe test 10).
- **Working directory:** the empty folder.
- **Versions:** comparison, and a CLI that is too old gives words.
- **Handshake:** `initialize` writes no user frame, the models parse, and `account` is never read.
- **A text turn:** deltas come out as `.words`, then `.done(.completed)`.
- **A tool turn:**
  - the fake sends an `mcp_message` `tools/call`;
  - `ToolHost` is called;
  - the `control_response` carries an image;
  - `.toolStarted` comes before `.words` after it.
- **An unknown tool** gets `isError`. An unknown MCP method gets `{}`. `server/discover` gets `{}`.
- **Interrupt:**
  - `interrupt` is written with `cancel_queued`;
  - `aborted_streaming` maps to `.done(.interrupted)`;
  - a `control_cancel_request` cancels the `ToolHost` task.
- **Interrupt when the fake never answers:** the process group is killed within 1 s, and the child is gone (Lathe test 16).
- **A provisional turn:** a mutating tool is held until `confirm`, and refused after `interrupt`.
- **Errors:**
  - `authentication_failed` gives the signed-out words;
  - `rate_limit_event` `rejected` gives the limit words with the reset time, and there is no retry;
  - a process exit mid-turn gives `.failed`.
- **`PlanUsage` and `PlanModel` parsing,** on the rows captured in §1.1 and §5. Lathe tests 25–30 carry over.
- **Live gate (`SOSIA_LIVE=1`, never in CI):** step 4 above.

## Open questions

1. **Which tool channel?** In-process over the control channel (§3.4 (b), recommended), or the decided shim and socket (a)? The owner should agree to the change. The live gate settles whether (b) works for `tools/call`.
2. **History after an interrupt.** Claude Code keeps the cut-off reply. Is a `cutIn` note in the next frame enough, or does the model repeat itself? Test it in the live gate.
3. **Image resolution.** At what size do MCP images reach the model, and does Claude Code downscale them? It matters for click coordinates on Path A. Send frames at a known size (for example a long edge of 1,568 px or less) and give coordinates in those pixels.
4. **Built-in plugins.** `cc-plugin-agents-md`, `cc-plugin-telemetry` and `cc-plugin-plugin-authoring` load even with `--setting-sources ""`. Do they add anything to the prompt, or send anything out? `--safe-mode` would remove them, but it also drops MCP servers.
5. **Haiku 5.5 in this CLI.** 2.1.286 does not know `claude-haiku-5-5`, though it works. Does a newer CLI (2.1.345) list it? Does the exit status of 1 matter for a long-lived process? It only appeared at shutdown.
6. **Speed: one sample per model.** The 0.5–1.2 s range needs the Phase 0 benchmark (n ≥ 10) before choosing between Opus low and Sonnet.
7. **The early start cost.** Every provisional turn that gets interrupted still counts against the plan. How often does Smart Turn's "probably finished" turn out wrong? Speechy's numbers should say.
8. **Words before tools on Path B.** On Opus 5.5 and Sonnet 5.5 through the API, does text before a tool call arrive as text, or as an empty thinking update (§7)?
