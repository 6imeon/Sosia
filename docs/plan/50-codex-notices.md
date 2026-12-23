# Plan 50: Codex says when it waits or is done

**Date:** 2026-12-23
**Status:** built, 2026-12-23. The live gate passed: hooks run in the ChatGPT app and are approved there
**Based on:** `docs/research/openai-and-any-model.md` §7, plan 31

## Goal

When a background task works in Codex, Sosia hears from Codex itself that it is waiting or done, as it does from Claude
Code.

## The live gate, first

Whether hooks run in the ChatGPT app, and whether they can be approved there, isn't certain. A one-line hook, added with
the owner's yes, answers both. If they don't run, the plan stops here, and tasks go on watching Codex on screen as now.

## Design

| Question | Choice | Why |
|---|---|---|
| The code | `ClaudeHook` becomes one type with two tools: file, events, how to read a notice | The merging, backup and refusal rules are the same. |
| The file | `~/.codex/hooks.json`, only with the owner's yes | `config.toml` would need a TOML reader. |
| `[hooks]` already in `config.toml` | Sosia still adds its own file, and says Codex may warn of two | Both are loaded. |
| Codex's approval | Settings says "Approve it in Codex: type /hooks", until a first notice comes | It is skipped otherwise. |
| "Waiting" | The task looks before it acts | Codex may have answered by itself. |
| What a notice says | Data, never an instruction | SPEC §11. |

## The live gate: passed, 2026-12-23

A test hook that only noted the time was added with the owner's yes, then taken out.

- The ChatGPT app listed it under **Settings → Hooks** as "2 need review", each with a **Trust** button. No terminal needed.
- Once trusted, both ran in the app: `PermissionRequest` at the question, and `Stop` five seconds later.
- **The window is titled with the conversation ("Create hello.txt on desktop"), not the project.** So a notice can't be
  matched to a task by folder.

### Changes while building

| Planned | Built | Why |
|---|---|---|
| Notices routed to the right task, by folder | Every task in Codex is told to look | The title doesn't name the folder, and guessing could bind a task to the owner's own conversation. |
| — | Codex's words are never passed on | They may come from another conversation. The task looks at its own. |
| — | Notices within 2 s are told as one | Codex can say it asks, then answer by itself, many times over. |
| "Type /hooks" | "Open Settings → Hooks and press Trust on both" | That is what the app shows. |
| Sosia says Codex may warn of two sets of hooks | Not said | Codex says so itself, when it starts. Sosia would have to read `config.toml` to know. |
| One saved answer for both tools | One each, and Codex's also remembers that a notice came | That is how Settings knows it was approved. |

## Checklist

- [x] The live gate, recorded in the research.
- [x] One hook type for both tools; Claude Code's behaves as before.
- [x] Notices from Codex reach the tasks in Codex. (Not by folder: see above.)
- [x] The Codex row in Settings: off, waiting for approval, on.
- [x] Offered the first time a task works in Codex.
- [x] The Codex recipe marked as having notices.
- [x] README, SPEC, roadmap.

## Hand tests (at the end)

1. Add it in Settings, press Trust in the ChatGPT app's Settings → Hooks, and start a task in Codex: Sosia tells you when it asks and when it is done.
2. Remove it: your own hooks are still there.

## Code review — 2026-12-23, against 640237f

### Fixes

- [x] [Correctness, Spec] A notice over 64 KB was dropped, and Codex's holds the whole change it asks about. Now 4 MB, and
  a dropped one is logged.
- [x] [Correctness, Spec] A steady run of notices could hold the news back for ever, and "done" could hide "asking". Now
  they are told every 2 s at the latest, and asking wins.
- [x] [Correctness, Spec] "Waiting for your approval" could be untrue after Remove and Add, as Codex may still trust the
  hook. Settings now says it hasn't heard from Codex yet, and how to approve.
- [x] [Correctness] Each hook has its own Trust button: Sosia now says to press both. A Remove can't be overwritten by a
  notice at the same moment.
- [x] [Standards] A clearer name for what a notice can be matched to, applied wherever a notice is made; a new program
  can't be forgotten in the saved answers; plainer words; long lines.
- [x] [Spec, Standards] The plan says why the "two sets of hooks" warning was dropped. The research no longer contradicts
  itself.

### Not fixing

- The owner's own Codex conversations wake a task in Codex, and count towards its 60 wakes. The limit is what stops a
  task and Codex answering each other for ever, and screen changes there count the same way.
- Settings can't tell that only one of the two hooks was trusted: Codex doesn't say.
- `CODEX_HOME` is ignored: an app opened from the Finder doesn't see it.
- Codex in a terminal or an editor wakes no task: the recipes there are for Claude Code.
