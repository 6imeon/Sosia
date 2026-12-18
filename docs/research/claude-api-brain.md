# Research: the Claude API brain (Path B)

**Date:** 2026-12-18
**For:** plan 09. SPEC §7.1 and §7.3, §9 (targets), §11 (safety), §13 Phase 4.
**Sources:** Claude's API documentation as bundled with Claude Code's `claude-api` skill (cached 2026-11-03):
the Messages API, streaming, prompt caching, the computer use page, and the migration notes for Claude Opus
5.5. The computer use page was also read online on 2026-12-18.

No API key exists yet, so nothing here has been tried against the live API. Every request shape below comes
from the documentation. Plan 09 builds against fakes, and the first live run is an owner check.

## 1. Why build it

| | Path A: Claude Code | Path B: Claude API |
|---|---|---|
| Pays with | The Max plan's limits | An API key (the Max plan's monthly API credits, then pay as you go) |
| Who owns the history | Claude Code | Sosia |
| Computer control | Sosia's own tools | Claude's `computer_toolset`, plus Sosia's tools |
| First word | 0.4–2.7 s measured (`claude-code-measurements.md`) | Unknown: one HTTP request, no CLI in between |
| Fast mode | Not offered by the CLI | `speed: "fast"`, about 2.5 times the output speed, at twice the price |

Path B is the only way to try the two biggest speed levers SPEC §9 names: the computer toolset's batches, and
fast mode. It also lets Sosia keep the history, so an interrupted reply can be trimmed to what was heard.

## 2. The request

`POST https://api.anthropic.com/v1/messages`, streamed (`"stream": true`). Raw HTTP: there is no official Swift
SDK. `URLSession.bytes(for:)` gives the response as lines.

| Header | Value |
|---|---|
| `x-api-key` | The key, read from the Keychain for each request |
| `anthropic-version` | `2026-10-21` |
| `content-type` | `application/json` |
| `anthropic-beta` | `thinking-display-updates-2026-08-18,server-side-fallback-2026-07-01` |

API version `2026-10-21` refuses `temperature`, `top_p` and `top_k`. Sosia sends none.

| Field | Value | Why |
|---|---|---|
| `model` | `claude-opus-5-5` (setting) | SPEC §7.1 |
| `max_tokens` | 16,000 | Covers thinking and a spoken reply; a voice turn never needs more |
| `thinking` | `{"type": "adaptive", "display": "updates"}` | Thinking can't be turned off on Opus 5.5. `updates` returns the model's notes between tool calls as text |
| `output_config` | `{"effort": "low"}` (setting) | Opus 5.5's default is `medium`, so it is set every time |
| `system` | Sosia's prompt as one text block, with `cache_control` | Stable, so it caches |
| `tools` | Sosia's tools (not Path A's `screenshot`, `click`, `type`, `key`, `scroll`), then the computer toolset | §4 |
| `messages` | The history, append-only | §5 |
| `cache_control` | `{"type": "ephemeral"}` at the top level | Automatic caching: the breakpoint moves to the last block each turn |
| `fallbacks` | `"default"` | §7 |
| `speed` | `"fast"` only if the setting is on | It doubles the price, so it is the owner's call |

`tool_choice` is left out: forcing it returns a 400 on Opus 5.5. There is no assistant prefill.

## 3. The stream

Server-sent events, each an `event:` line, a `data:` line holding JSON, and a blank line.

| Event | What Sosia does |
|---|---|
| `message_start` | Notes the model's message id and input usage |
| `content_block_start` | Starts a block from the event's `content_block`, keeping every field it has (`toolset_name` among them) |
| `content_block_delta` `text_delta` | Appends the text, and passes it straight to the speaker as `.words` |
| `content_block_delta` `thinking_delta` | Appends to the thinking text. Non-empty text in a progress block is a note between tool calls (§3.1) |
| `content_block_delta` `signature_delta` | Sets the block's signature |
| `content_block_delta` `input_json_delta` | Appends to the tool input's JSON, parsed when the block stops |
| `content_block_stop` | Finishes the block |
| `message_delta` | `stop_reason`, `stop_details`, output usage |
| `message_stop` | The response is complete |
| `ping` | Ignored |
| `error` | `overloaded_error` and `api_error` are retried if nothing was said yet; anything else fails the turn |

Unknown events and unknown block types are kept as they came, so new ones pass through to history unchanged.

### 3.1 Notes between tool calls

On Opus 5.5, notes the model writes between tool calls come back as `thinking` blocks, empty unless
`display: "updates"` is set. With it, "any `thinking` block with non-empty text is a progress update", normally a
sentence or two, placed before the tool call it introduces. A response can have none.

Sosia speaks them, the same as text. That is what SPEC §9.5 wants: say what it is doing while it does it. If
they turn out to read badly aloud, a setting can show them on the island instead (owner check).

One text is special: `This part of the response was interrupted before it finished.` stands in for unfinished
work when a response stops on `max_tokens`. Sosia doesn't speak it.

### 3.2 How a response ends

Check `stop_reason` before using the content.

| `stop_reason` | Sosia |
|---|---|
| `end_turn` | The turn is done |
| `tool_use` | Run the tools (§4), send the results, ask again |
| `refusal` | `.done(.refused)`: Sosia says so aloud. The partial reply is not kept |
| `max_tokens` | Done, with what was said. A tool call in that response is answered "not run" in the next request |
| `pause_turn` | Ask again with the response appended, as the documentation says for long server work |
| anything else | Treated as `end_turn` |

## 4. Tools

### 4.1 Sosia's own tools

Each `ToolSpec` becomes `{"name", "description", "input_schema"}`. Path A's `screenshot`, `click`, `type`, `key`
and `scroll` are left out when the computer toolset is on (SPEC §7.4). `ui_snapshot`, `ui_act`, `open`, `point`,
`highlight`, `clear_marks` and `ask_confirm` stay.

`eager_input_streaming` is not set. Sosia's tool inputs are a few dozen bytes, so streaming them early gains
nothing. It would also add the risk of a truncated input that parses.

### 4.2 The computer toolset

The tools entry is `{"type": "computer_toolset_20260801"}`: no name and no display size, and no beta header.
An optional `configs` map switches members off.

| Member | Input | Sosia |
|---|---|---|
| `screenshot` | `{}` | Sosia's screenshot of the display last looked at |
| `zoom` | `region [x0, y0, x1, y1]` | Sosia's screenshot of that region. Coordinates stay in the full screenshot's space |
| `left_click`, `right_click`, `middle_click`, `double_click`, `triple_click` | `coordinate [x, y]`, `text` (held keys) | Sosia's `click` |
| `left_click_drag` | `start_coordinate`, `coordinate`, `text` | Sosia's `click` with `drag_to` |
| `scroll` | `scroll_direction`, `scroll_amount`, `coordinate`, `text` | Sosia's `scroll` |
| `type` | `text` | Sosia's `type`, into the focused control |
| `key` | `text` ("Return", "ctrl+s"), `repeat` 1–100 | Sosia's `key`; names translated (§4.3) |
| `wait` | `duration` (s) | A pause, at most 10 s |
| `mouse_move`, `left_mouse_down`, `left_mouse_up`, `cursor_position`, `hold_key` | | **Switched off** |

The five switched off would move or hold the user's real pointer and keys. Sosia never does that: its pointer
is the overlay's ghost, and the user's own mouse or keyboard pauses it (SPEC §11). A click without
`coordinate` means "where the mouse is", so Sosia refuses it and asks for a coordinate.

**Coordinates.** "Coordinates are in the pixel space of the full screenshots you return, also after a `zoom`."
Sosia's screenshots already use one space for everything, model space. That is screen points scaled so the
long edge is at most 1,568 px (`Geometry`). It is inside the limits: at most 2,576 px on the long edge and 4,784
visual tokens (⌈w/28⌉ × ⌈h/28⌉). A 1,568 × 980 frame is 56 × 35 = 1,960. So a toolset coordinate is a Sosia
model-space point, with no maths.

**Results.** Each `tool_result` echoes `"toolset_name": "computer"`; a result without it is rejected.
`screenshot` and `zoom` need an image; `OK` is enough for the rest. Sosia's acting tools return a line and a
fresh snapshot, which the model can use too.

**Batches.** The model can send several computer actions in one response. They run in order and stop at the
first failure:

- the failing action's result has `"is_error": true`;
- each later computer action's result is exactly
  `{"is_error": true, "content": "Not executed: an earlier computer action in this turn failed."}`;
- every `tool_use` still gets a `tool_result`.

Sosia applies the same rule to its own tools in the batch, with its own "skipped" words (as on Path A). A step
that didn't go through without an error, such as a "no" at the confirm row or a halt, also ends the batch, and
its computer result is marked `is_error`.

"An app may attach a screenshot to the last result of a batch." Sosia does so when a computer action that acts
(not `screenshot` or `zoom`) ran in the batch, and the last result has no picture yet. The model then sees the
result without asking again.

**One screen.** Toolset coordinates have no display. Sosia uses the display last looked at, so the toolset
assumes one screen. Several screens are a later plan.

**Safety.** Every computer action goes through the same path as Sosia's own tools: the turn gate, the risk
rules, the confirm row, Stop and the user's input, and the action log. Computer actions have no `because`
field, so they count as asked for by the user. The prompt says to call `ask_confirm` first when a step's idea
came from the screen. Its `action` can carry one computer action (`tool: "computer"`, with the member in
`args.action`), so Return runs exactly that. Screenshots are also scanned for injected instructions on Anthropic's side.

### 4.3 Key names

The toolset names keys as xdotool does. Sosia's `KeyChord` takes macOS names.

| Toolset | Sosia |
|---|---|
| `super`, `meta`, `cmd`, `command` | `cmd` |
| `ctrl`, `control` | `ctrl` |
| `alt`, `option` | `alt` |
| `Return`, `KP_Enter` | `return`, `keypadenter` |
| `BackSpace` | `delete` (Mac backspace) |
| `Delete` | `forwarddelete` |
| `Page_Up`, `Page_Down`, `Escape`, `Tab`, `space`, `Left`, … | lower case, underscores removed |

`repeat` above 20 is capped at 20, Sosia's own limit.

## 5. History

Sosia owns the conversation. It lasts one wake, as on Path A: sleep starts a new one (SPEC §7.2).

**Append-only.** On Opus 5.5, thinking blocks are bound to what came before them. If an earlier message
changes, they can be dropped, or the request refused. So Sosia never edits or removes a message. It only
appends, and passes every block back exactly as it came (thinking text and signature included).

**After a fallback** (§7), only text blocks are echoed from before the last `fallback` block: thinking,
`redacted_thinking`, `tool_use` and any other model-internal block there are left out, as the docs say.
Everything after the boundary is echoed. The `fallback` block stays where it was.

**A user turn** is appended as one user message. The content is, in order:

1. any `tool_result`s still owed from an interrupted turn;
2. the turn's note (where the user cut in, or the voice note);
3. images, if any;
4. what the user said.

If the last message is already a user message, the new content is added to it. This happens after a refusal or
an interruption that kept no reply. No thinking block comes after it, so extending it is safe.

**An interrupted turn.** The stream is cancelled at once. A response that hadn't finished is not kept. The
user's next turn carries the note "Your previous response was interrupted…". On Path A this is what
`Conversation`'s cut-off note already says.

If the interruption came while tools ran, the response that asked for them is already in history. Each
`tool_use` gets a result in the next user message. Finished ones get their real result. The one running gets
`interrupted_by_user: the user stopped this while it ran; it may have happened, so look before doing it again`.
The rest get `interrupted_by_user: the user stopped this; it wasn't done`. Both are marked `is_error`.

**Size.** Screenshots stay in history, as append-only requires. A long session grows. The context is 1M tokens
and each frame is about 2,000, so a wake of a few hundred steps fits in tokens. The request size cap (32 MB) comes
first, at perhaps 100 to 200 frames. Then every turn fails until the user says goodbye. Message threads, or
starting over near the cap, are a later plan.

## 6. Caching

The prompt is cached from the start: tools, then system, then messages. Sosia sends:

- `cache_control` on the system block, the stable part;
- top-level `cache_control`, so each request also caches up to its last block.

Each turn then pays full price only for what is new. `usage.cache_read_input_tokens` shows it working. It goes
in the log, as numbers. The tool list is built once per brain, in a fixed order, so it doesn't change between
requests.

Message threads (beta) would send only the new messages. They are best-effort, and Sosia must still keep its
own copy. Left for later: caching already removes most of the cost, and threads can't be combined with some
other features.

## 7. Refusals and fallbacks

A refusal is HTTP 200 with `stop_reason: "refusal"`. It can come before any output or partway through. With
`fallbacks: "default"` and the beta header `server-side-fallback-2026-07-01`, the API retries on the model
Anthropic recommends for that kind of refusal, on the same stream. A pre-output retry is seamless. A mid-stream
one keeps what was said, marks the boundary with a `fallback` block, and goes on. If no fallback applies, the
refusal comes back as usual. The fallback model can't read Opus 5.5's thinking blocks; the API drops them
itself.

## 8. Errors and retries

| Status | Sosia |
|---|---|
| 408, 429, 500, 502, 503, 504, 529 | Retry after `retry-after` if given, else 1 s, then 2 s, 4 s. At most three retries, so four requests. `.retrying(attempt)` each time. A `retry-after` over 20 s fails at once |
| 401, 403 | Fail: "The Claude API key was refused. Check it in Sosia's settings." |
| 400 | Fail with plain words. Only the error type is logged, never the request |
| Network lost | Retry as for 503 |

A retry is only made if nothing has been said in that response yet. Otherwise the turn fails with what was said.

## 9. The key

- Stored in the Keychain as a generic password. Service `app.sosia.claude-api`, account `default`. It is the
  login keychain (plan 09), which ignores "when unlocked, this device only": it is locked while the Mac is and
  isn't synced, but a backup carries it.
- Typed or pasted into Sosia's settings window. Once saved it is never shown again, only "A key is saved", with
  Remove.
- Read for each request, off the brain's actor, and never cached in memory longer than that request. Never logged, never written to a
  file, never put in an environment variable.
- The key is the owner's API credential, not the Claude login. SPEC §11 covers the Claude login, which stays
  in the `claude` CLI; Path B doesn't touch it.

## 10. Interrupt and Stop

`interrupt()` cancels the turn's task. The `URLSession` stream ends and running tools are cancelled (Hands
checks for cancellation before anything irreversible). It returns at once, without waiting for the task: the
turn's results are settled then, and a late tool result is dropped. There is no process
to kill and no CLI to ask, so this is faster than Path A's one-second worst case.

## 11. Open questions (owner checks once a key exists)

1. Time to first word and first action against Path A, with `scripts/timings.py`.
2. Does speaking the notes between tool calls sound right?
3. Do batches arrive in practice, and how many actions do they hold?
4. Fast mode: worth twice the price for voice?
5. Effort `low` against `medium` on task success.
6. Computer actions count as the user's own request. Is the prompt rule enough, or should coordinate clicks
   from the toolset always confirm?
