# Plan 52: Codex wakes a task only for its own conversation

**Date:** 2026-12-23
**Status:** planned
**Based on:** `docs/research/openai-and-any-model.md` §7.1

## Goal

The owner's own Codex conversations no longer wake a Sosia task, once the task has sent a message in its own.

## Design

| Question | Choice | Why |
|---|---|---|
| How a task's conversation is known | A third hook, `UserPromptSubmit`, matches the message Sosia typed | It is the only sign that is exact and comes in time. |
| What is written down | A random salt and hashes, in a file only the owner can read | The words themselves stay out of files. |
| What is hashed | The text with spaces and punctuation taken out: whole, and each line | A newline can send the message early, and the box can change quotes and spaces. |
| Very short text | Not used for matching | The owner may well send "yes" too. |
| Two tasks with the same text | Neither is matched | A guess could be wrong. |
| A matched task | Hears only its own conversation | — |
| An unmatched task | Told to look, as now, but not for a conversation matched to another task | Nothing gets worse. |
| Owners who added the hook before | Settings offers the new one, and says it needs Trust | Codex asks for each hook. |
| Where matches are kept | In memory, until the task ends | — |

## Checklist

- [ ] Live test, with the owner's yes: the ChatGPT app runs `UserPromptSubmit`, and a typed message matches.
- [ ] The hashes: written before the text is typed, taken away when matched, replaced or the task ends.
- [ ] The script: quick when nothing is waiting, silent always, and passes on no prompt.
- [ ] The hook's third event, and the update for those who have two.
- [ ] Notices go by conversation once a task is matched.
- [ ] Tests, README and SPEC.

## Hand tests (at the end)

1. Have Sosia run a Codex task, and talk to Codex yourself in another conversation. The task isn't woken.
2. Let the task's own conversation finish. The task is told.
