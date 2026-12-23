# Plan 52: Codex wakes a task only for its own conversation

**Date:** 2026-12-23
**Status:** built. The event was tried live; Sosia's own hook hasn't run in Codex yet
**Based on:** `docs/research/openai-and-any-model.md` §7.1

## Goal

The owner's own Codex conversations no longer wake a Sosia task, once the task has sent a message in its own.

## Design

| Question | Choice | Why |
|---|---|---|
| How a task's conversation is known | A third hook, `UserPromptSubmit`, matches the message Sosia typed | It is the only sign that is exact and comes in time. |
| What is written down | A random salt and hashes, in a file only the owner can read | The words themselves stay out of files. |
| What is hashed | The text with spaces and punctuation taken out: alone, with what was typed before it, and each line | A newline can send the message early, a message can be typed in several goes, and the box can change quotes and spaces. |
| Very short text | Only confirms that a task is still in the conversation it was known to be in | The owner may well send "yes" too. |
| A task that types again | Also told to look at unknown conversations, until its message is seen sent | It may have moved to a new one. |
| Two tasks with the same text | Neither is matched | A guess could be wrong. |
| A matched task | Hears only its own conversation | — |
| Changes in Codex's window | Once a turn's end has been heard, a matched task is woken by them after 5 minutes, then 10, 20 and so on, unless a notice comes first | The owner's own chats change the window too. Codex says nothing when a turn ends in an error, so the task can't rely on notices alone. |
| An unmatched task | Told to look, as now, but not for a conversation matched to another task | Nothing gets worse. |
| Owners who added the hook before | Settings offers the new one, and says it needs Trust | Codex asks for each hook. |
| Where matches are kept | In memory, until the task ends | — |

## Live test (2026-12-23, with the owner's yes)

One temporary hook that wrote down only each conversation's id, the message's length and whether it matched.

| Message | Result |
|---|---|
| With quotes and a list, in a new conversation | Matched. The app had changed its spacing: 99 characters for 94 |
| In an old conversation | Matched |
| In the same one, while Codex was busy | Matched, with the same id |

The app put nothing before the message. The hook is out again.

## Changes while building

| Planned | Built | Why |
|---|---|---|
| — | A task's own conversation passes Codex's last words on, quoted as data | It is known to be the task's, as Claude Code's is (plan 31). |
| The window's changes wake a task as before | A matched task waits much longer | They would have woken it for the owner's own chats, whatever the hook said. |
| Any notice shows that the hook is trusted | For Codex, only a matched message does | Each of the three hooks is trusted separately. |

## Checklist

- [x] Live test, with the owner's yes: the ChatGPT app runs `UserPromptSubmit`, and a typed message matches.
- [x] The hashes: written before the text is typed, taken away when matched, replaced or the task ends.
- [x] The script: quick when nothing is waiting, silent always, and passes on no prompt.
- [x] The hook's third event, and the update for those who have two.
- [x] Notices go by conversation once a task is matched.
- [x] Tests, README and SPEC.

## Hand tests (at the end)

1. Have Sosia run a Codex task, and talk to Codex yourself in another conversation. The task isn't woken.
2. Let the task's own conversation finish. The task is told.
3. While a matched task waits, use another conversation for a few minutes. The task isn't woken by the window's changes.
4. Have the task start a second conversation. It hears from that one.
5. Settings → Model says the hook works only after a task has sent a message in Codex.

## Code review — 2026-12-23, against 1991fd1

### Fixes

- [x] [Spec] The window's changes still woke a matched task for the owner's own chats — it waits 5 minutes, then twice as long each time.
- [x] [Correctness] A matched task was deaf to its next conversation — typing again opens it to unknown ones until a match.
- [x] [Correctness] A message typed in several goes never matched — the draft so far is marked too.
- [x] [Correctness] Two tasks in one conversation: only one was told — both are.
- [x] [Correctness] A late end of an old task could forget a new one with its id — each start has its own token.
- [x] [Correctness] A notice with a NUL in it was dropped — it goes. A message like that still doesn't.
- [x] [Correctness] A request already answered hid the later "done" — within a conversation the latest is told.
- [x] [Correctness] Curly quotes, dashes and no-break spaces broke a match — they are left out.
- [x] [Correctness] A message that starts with the app's own heading didn't match — it does.
- [x] [Spec] Settings said the hook works when only an older one was trusted — it waits for a matched message.
- [x] [Spec] The question and Settings didn't say the hook checks the owner's messages — they do.
- [x] [Standards] Names, arguments that travelled together, and a test that didn't check what its name said.
- [x] [Tests] Four older reply tests failed now and then on a busy Mac (10 runs of 24, without this plan's tests) — two
  get longer windows, two wait for a signal in place of a clock.

### Not fixing

- Marks stay when a typing step fails — they are hashes, and go when the task next matches or ends.
- A notice from just before the match can cost one wake — harmless.
- The script waits up to 2 seconds if Sosia hangs — true of the hook since plan 31.
