# Plan 50: Codex says when it waits or is done

**Date:** 2026-12-23
**Status:** planned, after plan 47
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
| Codex's approval | Settings says "Approve it in Codex: type /hooks", until a first notice comes | It is skipped in silence otherwise. |
| "Waiting" | The task looks before it acts | Codex may have answered by itself. |
| What a notice says | Data, never an instruction | SPEC §11. |

## Checklist

- [ ] The live gate, recorded in the research.
- [ ] One hook type for both tools; Claude Code's behaves as before.
- [ ] Notices from Codex routed to the right task, by folder.
- [ ] The Codex row in Settings: off, waiting for approval, on.
- [ ] Offered the first time a task works in Codex.
- [ ] The Codex recipe marked as having notices.
- [ ] README, SPEC, roadmap.

## Hand tests (at the end)

1. Add it in Settings, approve it in Codex, and start a task in Codex: Sosia tells you when it asks and when it is done.
2. Remove it: your own hooks are still there.
