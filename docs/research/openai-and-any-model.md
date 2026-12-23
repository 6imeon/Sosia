# Research: OpenAI models, and any model after them

**Date:** 2026-12-23
**Status:** §1–§5 measured or read; §6–§8 from OpenAI's and the providers' own pages
**Question:** the owner wants OpenAI beside Claude, on their ChatGPT subscription, able to do everything Claude can.
Sosia should also take any model later: "it should be model agnostic, we can plug and play any model in future".

## Summary

- **ChatGPT on the owner's plan works, the same way Claude Code does.** Sosia runs OpenAI's own unmodified `codex`
  program and talks to it over stdin and stdout. The login stays inside it.
- **Sosia's tools reach the model with no second process.** `codex app-server` sends each call to Sosia and takes
  text and pictures back.
- **One option gives the fence.** `isolatedDynamicTools` starts a conversation with only Sosia's tools: no shell, no
  files, none of the owner's own Codex setup.
- **Research sessions need a second, hand-made fence,** because the isolated one has no web search (§3.2).
- **The `Brain` protocol is already neutral. The app around it is not** (§5). That is the first thing to fix.
- GPT-6 Luna found ten of ten targets on a full-size picture (§4.5). How long a Go plan lasts is still not known.

## 1. The program

| | |
|---|---|
| Where | Inside the ChatGPT app: `ChatGPT.app/Contents/Resources/codex-cli/bin/codex`. Also `~/.local/bin`, Homebrew or npm when installed alone |
| Version measured | 0.180.0-alpha.5.1, which came with the ChatGPT app |
| Licence | Apache-2.0, <https://github.com/openai/codex> |
| 7-day rule | The owner's own program, kept up to date by them, as Claude Code is. If Sosia ever suggested an install: 0.178.0 (15 December 2026) is the newest that is old enough today |
| Sign-in | `codex login status`, or `account/read`. `account/read` also returns the email: Sosia reads only `type` and `planType` |
| The login | `~/.codex/auth.json` or the keychain. Sosia never opens either |

`codex app-server` is JSON-RPC, one object per line. OpenAI marks it experimental, though its own VS Code extension
runs on it. `codex app-server generate-json-schema --experimental --out <folder>` prints the exact protocol of the
installed version, which is what the shapes below were read from.
Docs: <https://learn.chatgpt.com/docs/app-server>.

### Is it allowed?

- Nothing found forbids a local app from driving the unmodified program on its owner's own login, and OpenAI points
  "deep integration inside your own product" at app-server. No page says yes in so many words either.
- OpenAI has an official route for other people's apps, "Sign in with ChatGPT". There the **app** holds the token.
  That breaks SPEC §11, so Sosia doesn't use it. If Sosia is ever handed to others, look at this again.

### Training

On a personal plan (Free, Go, Plus, Pro), OpenAI may use conversations to improve its models unless "Improve the model
for everyone" is off in ChatGPT's data controls. It covers Codex too, and Codex has its own "Include environments"
setting. Sosia's conversations hold pictures of the screen. Settings should say so once, beside the sign-in. API use is
not used for training by default.
Sources: <https://help.openai.com/en/articles/7730893>,
<https://help.openai.com/en/articles/5722486-how-your-data-is-used-to-improve-model-performance>.

## 2. The protocol, matched to `Brain`

| `Brain` | app-server |
|---|---|
| `prepare()` | `initialize` with `capabilities.experimentalApi: true`, then `initialized`, then `thread/start` |
| `send` | `turn/start` with `text` and `image` items, `model`, `effort` |
| `.words` | `item/agentMessage/delta` |
| A tool call | The server's request `item/tool/call` (`tool`, `arguments`, `callId`). Sosia answers `{contentItems, success}`; items are `inputText` and `inputImage` (a data URL) |
| `steer` | `turn/steer` with `expectedTurnId` |
| `interrupt()` | `turn/interrupt` |
| `.done` | `turn/completed` with `status` |
| `.usage` | `account/rateLimits/updated`, and `account/rateLimits/read` |
| The model list | `model/list`: id, name, description, efforts, default |

`thread/start` takes `dynamicTools`, `baseInstructions`, `developerInstructions`, `ephemeral` and `config`.

## 3. The fence

### 3.1 Conversations and tasks: isolated

`isolatedDynamicTools: true` is described as "a fresh ephemeral thread without inherited instructions, MCP or built-in
tools". It is refused unless the thread also has `ephemeral: true`, `environments: []`, both `baseInstructions` and
`developerInstructions`, and no `cwd`, `sandbox` or `approvalPolicy`.

| Asked to name its tools | Answer |
|---|---|
| Normal thread, Codex's tools switched off by flag | 17 tools, with `exec`, `apply_patch` and the agent tools. It never called Sosia's own tools |
| Isolated thread | `current_time, look`: only Sosia's |

The flags were left on in the isolated runs too. Isolation without them wasn't tried.

### 3.2 Research sessions: web search

An isolated thread has no web search, even with `web_search: "live"`. A normal thread has it, through Codex's "code
mode", so `code_mode_host` must stay on.

What it takes:

- `web_search="live"`, `environments: []`, `sandbox: read-only`, `approvalPolicy: never`;
- every other tool feature off by `--disable`;
- **each MCP server in the owner's Codex config off by name** (`-c mcp_servers.<name>.enabled=false`).
  `mcp_servers={}` adds to the list and does not empty it. Before this, `node_repl`, which runs JavaScript, was
  reachable.
- A name that isn't in the config file makes Codex refuse to start, and so does an unknown `-c` key.

What was then left: web search, Sosia's tools, and `apply_patch`, which failed with "No execution environment is
selected for this turn". No file appeared. The model was asked to read a file through `exec` and said it couldn't. That
was its own word, so the live gate checked it on disk (§4.5): nothing was written, read or run.

**So Sosia also watches.** A command, file change or MCP call showing up in any turn ends that turn and fails it.

## 4. Measurements on the Go plan

GPT-6 Luna, effort low, small test pictures. Single samples; the network varies.

### 4.1 Start-up

`initialize` answered in 27–30 ms. Sign-in, models and usage were all read by 1.2–2.1 s. A thread then starts in about
10 ms.

### 4.2 Speed

| Turn | Tool call | First words | Done |
|---|---|---|---|
| Time, with a tool | 1,282 ms | 2,085 ms | 2,355 ms |
| A picture from a tool, "what colour?" | 1,023 ms | 1,757 ms | 1,834 ms |
| Words only | — | 795–1,263 ms | — |
| Web search and answer | — | 3,985–4,361 ms | 4,650–5,026 ms |

For comparison, Opus 5.5 at low effort through Claude Code gave first words in 0.5–0.75 s, and a look and an answer in
1.9 s (`claude-code-brain.md` §4). So Luna answers a look about as fast, but starts talking later.

### 4.3 Steering and stopping

- Steered 1.4 s in, at the tool call: the reply came in the new language, in the same turn.
- Interrupted: the turn ended 4 ms later, and the next turn still knew the conversation.

### 4.4 What the Go plan has

- Models: GPT-6 Luna (the default) and GPT-5.6 Luna, each with efforts low to max. Bigger plans list more.
- Usage: one window of 30 days. It still read 0% after about 15 short turns; §4.5 has a later figure.
- **Not measured:** a long conversation, and several conversations at once.

### 4.5 The live gate (plan 48)

On a made-up screen of 1456 × 910, as Sosia sends them. GPT-6 Luna, effort low.

| | |
|---|---|
| First words about a full-size picture | 1.8 s, then 1.3 s |
| Small text read | 4 of 4, the smallest 9 px high |
| Targets hit | 10 of 10, twice. Opus 5.5 at low: 10 of 10 |
| Sosia's own prompt and all its tools | Looked first, used the named control, asked before deleting, spoke only when something was wrong |
| Files, commands | Asked outright to write, read and run: none happened, checked on disk |
| Kept by Codex | None of the test's words were in its log or state files |
| Usage | From 0% to 1% of the 30 days over about 16 turns |

What else was learnt:

- Each of the model's replies ends with `thread/tokenUsage/updated`, after its tool calls. Sosia uses it to know when a
  batch is over. Luna sent one call per reply even when asked for three at once.
- `thread/start` answers with `isolatedDynamicTools: true`. Sosia checks that and doesn't assume it.
- `--disable` with a name this version doesn't have stops Codex from starting. `codex features list` gives the names.
- `config/read` takes 4 ms and gives the names of the MCP servers.

## 5. What in Sosia knows it is Claude

| Where | What | Neutral form |
|---|---|---|
| `BrainChoice` | Two fixed cases | An id into a list of connections |
| `Talk.makeBrain` | A switch over both | The connection makes its own brain |
| `ModelCatalog` | One field and one setter per path | A list per connection |
| `PlanModel`, `ClaudeCli.Effort` | Claude's id rule and effort names | A neutral model and effort in `Brain` |
| `SosiaSettings.model`, `.effort`, `.fast` | One of each, so changing provider would lose the choice | One set per connection |
| `PlanUsage` | Named windows of 5 hours and 7 days | A window with a length, a share used and a reset time |
| `APIKeyStore` | One key | One per connection |
| `PlanWords`, `TalkWords`, `JobSession`, `JobRunner` | "Claude is slow to answer" and others | The connection's name goes in |
| `system-api.md`, `task-api.md`, `research-api.md` | "Claude's computer tools" | One addition per capability |
| `ToolCall.computerToolset` | Claude's action names | Each brain turns its provider's actions into Sosia's |
| `ClaudeHook` and its settings row | Claude Code only | A notice source per coding tool |
| Settings → Claude | Two connections in a menu | Settings → Model, a list (`docs/design/models.html`) |

`system.md`, `task.md` and `research.md` name no provider. `Safety`, `Eyes`, `Hands`, `Listener`, `Speaker` and
`Overlay` don't either: the confirm gate sits in the tool host, so every model is behind it.

## 6. OpenAI's API with a key

Read from OpenAI's pages and its published API description on 2026-12-23. **No model has been asked yet:** no key. Sosia's
requests were checked against the description, and a made-up key got the `401` it describes.
Guides: `https://developers.openai.com/api/docs/guides/<name>.md`.

### 6.1 The request (`function-calling`, `reasoning`, `prompt-caching`)

`POST https://api.openai.com/v1/responses` with `stream: true` and `store: false`.

- **The system prompt goes in a first `developer` message.** On GPT-6.2 and later, top-level `instructions` are never
  cached.
- Tools are `{"type":"function", name, description, parameters}`. Send `strict: false`: without it the API rewrites the
  schema to its strict form.
- A tool's result is `function_call_output`, and its `output` may hold `input_text` and `input_image`.
- With `store: false`, every output item is sent back unchanged and in order, with its encrypted reasoning, taken from
  `response.output_item.done`.
- **Changing old history drops later reasoning** on GPT-6.2 and later. So old screenshots can't be quietly taken out.
- Caching is automatic from 1,024 tokens. A read costs a tenth of the price or less.
- Effort is `reasoning.effort`. Most models take low to max.

### 6.2 The stream

Text is `response.output_text.delta`. A tool call is read whole from `response.output_item.done`. It ends with
`response.completed`, `response.incomplete` (with a reason) or `response.failed`; a separate `error` can also come. A
stream that stops with none of these was cut off. Refusals have their own `response.refusal.delta`. Stopping is closing
the connection.

### 6.3 Computer use (`tools-computer-use`)

- Declared as `{"type":"computer"}`. Every model page read lists it.
- One `computer_call` holds several `actions` in order: click, double click, move, drag, scroll, keypress, type, wait,
  screenshot. One picture goes back after them all.
- Coordinates are pixels of the picture that was sent. OpenAI suggests about 1440 × 900, at `detail: "original"`.
- `pending_safety_checks` must be echoed back to go on. In Sosia they go to the confirm row, so only Return or a click
  passes them.
- Sosia's own tools with pictures are a supported way too. **Built with those** (plan 49): `computer` actions carry
  no reason, and the safety rules need one. So there are no safety checks, and pictures go at `detail: "auto"`.

### 6.4 Web search, speed and price

- `{"type":"web_search"}`, at $10 per 1,000 searches and the tokens. Answers carry their sources, which must be shown
  as links.
- `service_tier: "fast"` costs twice as much. `ultrafast` costs three to six times, on four models only: left out.
- Per million tokens in and out: GPT-6.3 Astra $8 and $40, GPT-6.2 Sol $2 and $10, GPT-6 Luna $0.10 and $0.50.

### 6.5 Models and errors

- `GET /v1/models` gives names only: nothing on tools, pictures or effort. So Sosia judges a
  model by its name (plan 49). Any other can be added by its address (plan 51).
- 401: ask for the key. 429 with a spend or credit code: say so and don't retry. Other 429s, 500 and 503: retry,
  obeying `x-should-retry`, `retry-after-ms`, then `Retry-After`. Never repeat a request whose reply has begun.

## 7. Codex's own notices

From <https://developers.openai.com/codex/hooks.md>. **Tried in the ChatGPT
app on 2026-12-23: both hooks ran, once approved under Settings → Hooks** (plan 50).

| | Claude Code (plan 31) | Codex |
|---|---|---|
| File | `~/.claude/settings.json` | `~/.codex/hooks.json` |
| Waiting | Its notice event | `PermissionRequest`, with the tool and its input |
| Done | `Stop` | `Stop`, with the last message |
| Before it runs | Nothing | **The owner must approve it**: Settings → Hooks in the app, `/hooks` in a terminal. Until then it is skipped |

- It must print nothing: no output leaves Codex's own question in place, and plain text on `Stop` is an error.
- The app's window is titled with the conversation, not the project folder.
- In editors: not confirmed.
- `PermissionRequest` can fire when Codex then answers by itself
  (<https://github.com/openai/codex/issues/28833>). So it means "look", never "it is waiting".
- `~/.codex` also holds the login. Sosia touches `hooks.json` and nothing else there.

### 7.1 Telling a task's conversation from the owner's

Researched on 2026-12-23, against Codex 0.180.0-alpha.5's source and the program itself with a made-up home. No model was
reached and the owner's `~/.codex` wasn't opened.

**There is a way: match the message Sosia typed.** Codex has a third event, `UserPromptSubmit`, which gives the prompt and
the `session_id` as the message is sent. `PermissionRequest` and `Stop` carry the same `session_id`.

1. Before a task types into Codex, Sosia leaves a salted hash of the text in a file only the owner can read.
2. The hook's script compares each prompt with it. On a match it passes on the event and the `session_id`.
3. From then on that task hears only that conversation.

| Case | Result |
|---|---|
| A new conversation, or an old one the task writes in | Matched at the task's first message |
| A task that only watches | Not matched: as now, it is told to look |
| Two tasks | A hash each. The same text from both matches neither |
| The owner sends the same few words | Could match wrongly, so very short text only confirms a conversation already known |
| The owner edits the text first, or the hook isn't trusted | Not matched: as now |
| Codex's own sub-agents | They share the conversation's `session_id` |

- Codex hands every prompt to the script. One that doesn't match goes no further.
- The script prints nothing: its output would reach the model.
- Only the new hook needs Trust. Conversations open while `hooks.json` changes may stop running hooks
  (<https://github.com/openai/codex/issues/21160>), so the app is best restarted.
- `Stop` doesn't fire when a turn ends in an error, so a task still watches the screen, but
  looks much later once its conversation is known.
- **Tried in the ChatGPT app the same day** (plan 52): it runs this event, for new, old and busy conversations. It adds
  nothing around a plain message, but changes a list's spacing. With files attached it can put context first, then a
  heading that starts `## My request`: seen in the app's own code, not tried.

Looked at and left: the title (late, can change, not unique), the time it started (Codex's own hidden conversations fire
hooks too, <https://github.com/openai/codex/issues/33229>), the folder (shared by a project's conversations), and "Copy
deeplink" (exact, but takes over the clipboard).

## 8. Any other model

**Most providers speak OpenAI's Responses format, and all of them its older Chat Completions.** Plan 51 uses the older one
for every added model, so there is one format to keep right.

| Provider | Address | Responses | Says what a model can do |
|---|---|---|---|
| OpenRouter (hundreds of models) | `https://openrouter.ai/api/v1` | Yes | Fully |
| xAI | `https://api.grok.com/v1` | Yes | Yes |
| Mistral | `https://api.mistral.ai/v1` | Yes | Yes |
| DeepSeek | `https://api.deepseek.com` | Yes | Yes |
| Ollama, on this Mac | `http://localhost:11434/v1` | Yes | In a call of its own |
| LM Studio, on this Mac | `http://localhost:1234/v1` | Yes | In a call of its own |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta/openai` | **No**, only the older Chat Completions | Names only |

The older format differs where it matters to Sosia: many servers take only text in a tool's result, so the picture must
follow in a user message; and Gemini wants an unknown field on each tool call sent back unchanged. So unknown fields are
always kept.

Asked on 2026-12-23, with no key or a made-up one:

| Provider | A wrong key gets |
|---|---|
| xAI | 400, with the error as plain words. It answers at `api.x.ai` too |
| Gemini | 400; its chat errors come in a list |
| Mistral | 401, with `detail` |
| DeepSeek | 401, in OpenAI's shape |
| OpenRouter | Its list needs no key: 488 models, 334 of them with pictures and tools |

A model must be able to call tools and see pictures to be Sosia's. Models on the Mac keep everything at home, but their
speed and aim are unknown until tried.
