# The models Sosia offers

Until plan 42 the settings window offered two models from a list in the code (`ModelChoice`: Opus 5.5 and
Sonnet 5.5), and fast mode was tied to Opus 5.5 by name. A new model meant a new build. This note says where
each path can learn the owner's models instead, and what each source leaves out.

## 1. Path A: the CLI's `initialize` answer

Read on 2026-12-21 from Claude Code 2.1.286, with an `initialize` control request and no user message, so
nothing was billed. Only the `models` rows were printed; the `account` object was never read.

The answer has `models` and `unavailable_models` keys, among others. The `models` rows:

| `value` | `resolvedModel` | `displayName` | Efforts | Fast mode |
|---|---|---|---|---|
| `default` | `claude-opus-5-5` | Default (recommended) | low to max | yes |
| `opus` | `claude-opus-5-5` | Opus 5.5 | low to max | yes |
| `sonnet` | `claude-sonnet-5-5` | Sonnet 5.5 | low to max | no |
| `claude-fable-5-1` | `claude-fable-5-1` | Fable 5.1 | low to max | no |
| `haiku` | `claude-haiku-4-5-20251001` | Haiku 4.5 | none | no |
| `claude-sonnet-5` | `claude-sonnet-5` | Sonnet 5 | low to max | no |
| `claude-opus-5` | `claude-opus-5` | Opus 5 | low to max | yes |
| `claude-fable-5` | `claude-fable-5` | Fable 5 | low to max | no |
| `claude-opus-4-8` | `claude-opus-4-8` | Opus 4.8 | low to max | yes |
| `claude-opus-4-7` | `claude-opus-4-7` | Opus 4.7 | low to max | no |
| `claude-opus-4-6` | `claude-opus-4-6` | Opus 4.6 | low, medium, high, max | no |

Each row may also carry `description`, `supportsEffort`, `supportedEffortLevels`, `supportsAdaptiveThinking`,
`supportsFastMode` and `supportsAutoMode`.

What follows for Sosia:

- **The list is the plan's.** It follows the owner's account and the CLI's version, so it is the list to offer.
- **Aliases have a full id beside them.** Sosia passes full ids only (claude-code-brain.md §1), so each row is
  offered under its `resolvedModel`. `default` and `opus` both name Opus 5.5 and become one entry, labelled
  from the `opus` row.
- **Haiku 4.5 has no effort.** A row without `supportedEffortLevels` gets no `--effort`.
- **Fast mode on Path A is not Sosia's.** It needs `fastMode` in the CLI's settings and is paid from usage
  credits (claude-code-brain.md, measured). Sosia's fast toggle stays a Path B setting, and `supportsFastMode`
  is not used.

### What decides the list (measured 2026-12-21)

The rows above came with the owner's usage reporting on. Sosia's CLI ran with it off, and the settings window
showed four models named "Opus", "Fable", "Sonnet" and "Haiku". Two causes, each read with the same
`initialize`-only request:

| CLI | Reporting | Rows | Example |
|---|---|---|---|
| 2.1.286 | on | 11 | Opus 5.5, Opus 5, Opus 4.8 … |
| 2.1.286 | off | 5 | `displayName` "Opus", `description` "Opus 5.5 · Best for everyday, complex tasks" |
| 2.1.353 | on | 13 | adds Fable 5.2 and Haiku 5.5 |
| 2.1.354 | on | 15 | adds Opus 5.6 and Sonnet 5.6 |

- **Usage reporting decides the full list.** `DISABLE_TELEMETRY=1` alone, or
  `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` (which sets it), gives the CLI's built-in list: one model per family, with the version only in the
  description. `DISABLE_AUTOUPDATER`, `DISABLE_ERROR_REPORTING` and `DISABLE_BUG_COMMAND` each leave the full
  list. The start took 0.2 to 0.35 s either way.
- **The CLI's version decides the newest models.** The owner's desktop app had 2.1.354 and offered Opus 5.6;
  the CLI on the `PATH`, which Sosia uses, was still 2.1.286. `claude update` brought it to 2.1.354.

So Sosia leaves usage reporting on, as the owner's own Claude Code has it, and turns off only the other three
(plan 43). When the built-in list does arrive, the version is taken from the description into the name.

With reporting on and Sosia's flags, an `mcp_status` request straight after `initialize` listed no MCP servers:
no claude.ai connectors came in with it (`--strict-mcp-config`). Sosia's own server joins at the first message.

The list arrives with every start of the CLI. It is kept between launches, so the window can show it before the
CLI next starts.

## 2. Path B: `GET /v1/models`

From the API reference (`https://platform.claude.com/docs/en/api/models/list.md`, read 2026-12-21):

- Headers: `x-api-key` and `anthropic-version`. Query: `limit` (1 to 1000, default 20), `after_id`,
  `before_id`, `lifecycle[]` (default: active and deprecated).
- The reply: `data`, `has_more`, `first_id`, `last_id`.
- Each model has `id`, `display_name`, `created_at`, `lifecycle`, `deprecated_at`, `retires_at`, `line`,
  `max_input_tokens`, `max_tokens` and `capabilities`.
- `capabilities` has `supported` leaves for `image_input`, `effort` (`low` to `max`), `thinking.types`
  (`adaptive`, `between_tools`, `disabled`, `enabled`), `structured_outputs`, `context_management` and
  others.

What follows for Sosia:

- **Offer a model only if Sosia's request can work on it.** Sosia sends screenshots and always uses adaptive
  thinking, so a model needs `image_input` and `thinking.types.adaptive`. That rules out Haiku 4.5 on this
  path.
- **Efforts come from `capabilities.effort`.** With `effort.supported` false, `output_config.effort` is left
  out.
- **A deprecated model is listed with its retirement date** (`retires_at`). A retired one is not returned.
- **Fetched at launch on Path B, and when the window opens, at most every 10 minutes.** At once when the key or
  the path changes; a new or removed key clears the old key's list. A failure is shown in the window and tried
  again after a minute.

## 3. What neither source reports

Sosia's Path B request has four parts that only some models accept:

| Part | Where it is documented | Reported by `/v1/models`? |
|---|---|---|
| `speed: "fast"` | fast-mode page: Fable 5.2, Mythos 5.2 and Opus 5.5 on the Claude API; Opus 5 in preview. "A model that doesn't support fast mode returns an error." | no |
| `fallbacks: "default"` | model pages; Haiku 5.5 has no server-side fallback | no |
| `thinking.display: "updates"` | the progress-updates beta, on recent models | no |
| `computer_toolset_20260801` | model pages; recent models only | no |

Keeping a table of these in the code would be the same hard-coding again. Instead, the brain **steps down** when
the API refuses the request:

| Step | `speed` | `fallbacks`, progress updates, computer toolset |
|---|---|---|
| 1. Full | when fast mode is on | yes |
| 2. Normal speed | no | yes |
| 3. Plain | when fast mode is on | no: Sosia's own screenshot, click, type, key and scroll tools stand in, and the prompt says so |
| 4. Plain at normal speed | no | no |

With fast mode off, steps 2 and 4 are the same requests as 1 and 3, so only 1 and 3 are tried.

The brain steps down only on HTTP 400 with `invalid_request_error`, only for the turn that is current, and only
before this brain's first answer from that model. A refusal later in a conversation is something else, and is
reported as before. A 400 is not billed and comes back quickly.

The step that worked is kept for each model while Sosia runs, so later brains start there. It is kept only once
a request succeeds. If every step fails, the cause was something else (an account out of credit gives the same
error type), so the brain goes back to the step it started at. Fast mode counts as refused only when a
normal-speed step answered after it was tried.

The error's message is never read, as before: it can quote the request.

When fast mode was refused by a model, the settings window says so under the toggle the next time it opens.

## 4. The default

The first-run model is Opus 5.5, the CLI's own `default` today. It lives in one constant, `ClaudeCli.standardModel`.
It is only a starting choice: the window offers whatever the account has, and a saved model the account no
longer lists stays selected and is shown as not offered now.
