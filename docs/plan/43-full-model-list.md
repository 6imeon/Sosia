# Plan 43: The full model list

**Date:** 2026-12-21
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/model-list.md` §1 ("What decides the list"). From the owner, on the settings window
after plan 42: "Don't see options, just says name, no version?" and "Why is Opus 5.6 not displaying? I can see it
in the Claude Code app."

## Goal

On the Claude Code path, the settings window offers every model the owner's plan has, each named with its
version.

**Done means:**

- the CLI Sosia starts sends its full model list, not its built-in one;
- a model named without its version ("Opus") is shown with the version from its description ("Opus 5.6");
- the CLI's update checks, error reports and `/bug` stay off.

## Design

| Question | Choice | Why |
|---|---|---|
| Usage reporting | On, as in the owner's own Claude Code | With it off the CLI lists one model per family and no versions (research §1). The owner chose the full list. |
| Other quiet switches | `DISABLE_AUTOUPDATER`, `DISABLE_ERROR_REPORTING`, `DISABLE_BUG_COMMAND` | Each was measured to leave the list whole. The owner keeps the CLI up to date. |
| Versions | Taken from the description when, up to " · " or whole, it is the name, a space and a version number | Covers the built-in list without guessing; a description naming another model, or more than a version, is left alone. |
| Older CLI | Not handled in code | The newest models come with a newer CLI. Sosia already says when the CLI is too old to run; a merely older one still works. `claude update` brought the owner's CLI to 2.1.354. |

## Checklist

- [x] `ClaudeCli.environment`: no `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`; the three quiet switches instead.
- [x] `PlanModel.nameWithVersion` moves the version from the description into the name.
- [x] Tests: the environment has the three switches and neither reporting switch; names with and without
  versions.
- [x] Docs: research model-list.md §1, plan 02's environment note.
- [x] `claude update` on the owner's CLI (2.1.286 to 2.1.354).

## Hand tests (at the end)

1. Quit and reopen Sosia, wake it once, then open Settings → Model: Opus 5.6, Sonnet 5.6, Fable 5.2, Haiku 5.5
   and the older models are listed, each with its version.
2. Pick Opus 5.6 and ask something: Sosia answers.

## Code review — 2026-12-21, against 6f019de

### Fixes

- [x] [Correctness] `versioned` took anything before " · " that started with the name, PlanState.swift — only a
  version number is taken now.
- [x] [Correctness] A description that is only the name and version ("Haiku 5.5") left the name bare — taken too.
- [x] [Correctness] Check that reporting on brings in no claude.ai connectors — `mcp_status` after `initialize`
  listed none; recorded in research §1.
- [x] [Standards] Rename `versioned` to `nameWithVersion`, which says it also trims the description.
- [x] [Standards] The reason reporting stays on moved from an inline comment onto `quietSwitches`; the doc no
  longer calls `/bug` traffic.
- [x] [Standards] A test comment quoted the wrong string.
- [x] [Standards] A research line ran past the wrap.
- [x] [Spec] Done-means said any unversioned name is fixed, where the design took only " · " descriptions — the
  design now matches.

### Not fixing

- Plan 02 still states the old rule above its "Changed by plan 43" note — that is how plans record a change.
- The tuple `nameWithVersion` returns — small and used once.
- `claude update` can't be checked from the diff — it was run by hand; research §1 records the versions before
  and after.
