# Plan 42: The models come from the account

**Date:** 2026-12-21
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/model-list.md`. From the owner: "Can we make sure the models Sosia can use in Claude
are not hardcoded?"

## Goal

The settings window offers the models the owner's Claude account has, on either path, and a new model appears
without a new build of Sosia.

**Done means:**

- Path A offers every model in the CLI's `initialize` list, under its full id;
- Path B offers every model `GET /v1/models` lists that has image input and adaptive thinking;
- each model's efforts come from the same source, and a model without effort gets none sent;
- fast mode is no longer tied to Opus 5.5 by name: Path B tries it on any model, and drops it for a model that
  refuses it, which the window then says;
- a Path B model that refuses fallbacks, progress updates or the computer toolset still works, with a plain
  request;
- the lists are kept between launches, and a saved model the account no longer lists stays selected and is
  marked.

## Left out

| What | Why |
|---|---|
| A field for typing any model id | The list comes from the account, so a model it doesn't list wouldn't work anyway (the CLI exits 1 for an unlisted one, claude-code-brain.md §1). |
| Fast mode on Path A | Paid from usage credits only (research §1). |
| `xhigh` and `max` efforts | Not a model limit: Sosia is spoken, and these think too long (finish.md §2). The window offers low, medium and high where the model has them. |
| Reading `unavailable_models` | Not needed: an unlisted saved model is already marked. |

## Design

| Part | Where | What it does |
|---|---|---|
| `PlanModel` | Brain | Codable. `fromHandshake` gives full ids: an alias row is offered under its `resolvedModel`, `default` merges with the row naming the same model. `standard` is the first-run model, the only model id in the code. |
| `ModelList` | Brain | `GET /v1/models`, every page; keeps models with `image_input` and adaptive thinking; efforts from `capabilities.effort`; deprecated ones labelled. |
| `RequestFit` | Brain | Path B's request parts a model may refuse, in four steps: full, normal speed, plain (no `fallbacks`, no `display`, Sosia's own tools for the computer toolset, and a prompt note saying so), plain at normal speed. The step that worked, for each model, while Sosia runs. |
| `ClaudeAPIBrain` | Brain | On a 400 `invalid_request_error` before its first answer, steps down from the step the request went at and asks again at once; goes back if no step answers. Effort optional. |
| `ClaudeCodeBrain` | Brain | Hands each `initialize` list to `onModels`. Effort optional: no `--effort` without one. |
| `ModelCatalog` | SosiaApp | The two lists, kept in UserDefaults; fetches Path B's at launch and from the window, at most every 10 minutes, or at once when the key or path changes; says why a fetch failed. |
| Settings window | SosiaApp | Model picker from the catalog, the saved model marked if unlisted; efforts by model; the fast note from `RequestFit`. `ModelChoice` goes. |
| `Talk.makeBrain` | SosiaApp | Omits effort for a model the catalog knows has none. |

## Checklist

- [x] `PlanModel` Codable, full ids from the handshake, `PlanModel.standard`
- [x] `ClaudeCli.arguments` without `--effort` when there is none; `ClaudeCodeBrain` `onModels`
- [x] `ModelList` parse and fetch, with tests
- [x] `RequestFit` and the step-down in `ClaudeAPIBrain`, with tests
- [x] `MessagesRequest` plain body and optional effort
- [x] `ModelCatalog`, kept between launches
- [x] Settings window: picker, efforts, fast note; `ModelChoice` removed
- [x] `Talk` wiring: `onModels`, effort by model
- [x] Docs: finish.md §2, claude-code-brain.md §1, README. SPEC needed no change: §7.1 names only the first
  model, and §13 a benchmark set, both still true.
- [x] Format, lint, full tests twice, build the app
- [x] Review, fixes, commit and push

## Hand tests (at the end)

1. Claude Code path: Settings → Model lists the plan's models (Opus 5.5, Sonnet 5.5, Fable 5.1, Opus 5 and
   more). Pick Fable 5.1, wake Sosia, ask something: it answers.
2. Pick Haiku 4.5: the effort picker says this model has no effort setting, and Sosia still answers.
3. Claude API path with a key: the list fills in from the API. Pick Sonnet 5.5, turn on fast mode, wake and ask:
   it answers. Reopen Settings: it says Sosia can't use fast mode with Sonnet 5.5.
4. Quit and reopen Sosia: the lists show at once.

## Code review — 21 December 2026, against 2ecd31b

Standards: 1 process breach, 2 doc-comment slips, 11 judgement calls. Worst: the SPEC checklist item ticked with
no SPEC change. Spec: 3 partial, 2 ticked-not-done, 1 wrong. Worst: the effort shown and the effort sent can
differ. Correctness: 8. Worst: one unrelated 400 could leave a model on the plain request for the whole run.

### Fixes

- [x] [Correctness] A step-down sticks to the brain even when the lower request also fails, so a later success
  (after a credit top-up, say) records `.plain` for the run (`ClaudeAPIBrain.respond`) — put the fit back unless
  a stepped-down request succeeds in the same call.
- [x] [Correctness, Spec] Fast mode is marked refused when only the extras were refused, or when it was never sent
  (`RequestFit`) — four steps: full, normal speed, plain with fast mode, plain at normal speed; fast mode counts
  as refused only at a normal-speed step reached with it on.
- [x] [Correctness] The plain request keeps the computer-toolset prompt (`system-api.md`, `task-api.md`) — a plain
  request adds a note that Sosia's own tools stand in.
- [x] [Correctness] Two overlapping requests can step from the wrong fit — step from the fit the request was sent
  with, and only for the current turn.
- [x] [Correctness] A forced fetch is dropped while another runs (`ModelCatalog.refreshAPI`) — run it after.
- [x] [Correctness] A failed fetch isn't shown and blocks retries for 10 minutes — the window says why; a failure
  is tried again after a minute.
- [x] [Spec] Path B's list is fetched only from the window — also at launch on Path B; a removed or new key
  clears the old key's list.
- [x] [Spec] A deprecated model doesn't say when it retires — use `retires_at`.
- [x] [Spec, Standards] The effort shown and the effort sent can differ, and `Talk.effort` envies `PlanModel` —
  `PlanModel.effort(nearest:)` picks the model's nearest level, and the window moves to it when the model changes.
- [x] [Standards] The SPEC checklist item is ticked with no SPEC change — SPEC names only the first model and a
  benchmark set, both still true; the item now says so.
- [x] [Standards, Spec] `makeBrain` lost its doc comment to `BrainRecipe`; `PlanModel` has two doc lines — fix
  both.
- [x] [Standards] `RequestFit.known` names a store and a step; `ModelCatalog.code` reads as source code — rename
  to `start(for:)`, `claudeCode` and `claudeAPI`.
- [x] [Standards] The fetch rule is written three times in the window — one `fetchAPIModels(force:)`.
- [x] [Standards] `Comparable` on `RequestFit` is only for one check — removed.
- [x] [Standards] The fetch-error log line differs from the brain's — log the status or the error's type.
- [x] [Spec] claude-code-brain.md §1 says every row but Haiku offers low to max — Opus 4.6 has no `xhigh`.

### Not fixing

- The fast-mode note doesn't update while the window stays open — it reads again when the window opens or Sosia
  comes to the front; the hand test says to reopen it.
- A model or account that refuses the beta header would fail at every step — plausible only; models ignore betas
  they don't use.
- Rename `PlanModel` — used across the Brain and app; its doc comment now says it is the account's model.
- `fromHandshake` and `ModelList.parse` share a shape — two sources with different fields; a shared helper would
  hide that more than it saves.
- Effort is a string on Path B's configuration — it was before this plan.
- `(tools, toolNames)` travel together — now one `Parts` value with the system prompt.
- `onModels` is optional on one type and defaulted on another — each matches its type's other settings.
