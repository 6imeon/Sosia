# Plan 93: what a coding agent is doing now

On 26 December 2026 the owner's first Grok Build job looked stuck. Its card said "0 of 5" for eight minutes. In fact it had
gathered its data and written most of the app: an agent ticks a step only when all of it is done. The owner asked for a sign of
life on the card.

## What it does

A small line under the step, on the cards of all three agents:

| When | What it says |
|---|---|
| It does something | "Writing TideModel.swift", and after ten seconds "Running a command, 40 sec" |
| It has done it, and thinks | "Wrote TideModel.swift just now", then "Wrote TideModel.swift 40 sec ago" |
| It failed, or wasn't let | "Tried to write TideModel.swift 10 sec ago" |
| It waits for the owner, or is over | Nothing: the question or the end is what counts |

Sosia knows it too, for "how's it going?".

## Decisions

| Question | Decision | Why |
|---|---|---|
| What is shown | One of six plain acts, with a file's name | Short, and the same for all three |
| Commands, searches and addresses | Never, only that there was one | They can hold keys or anything else |
| "Thinking" | Not said. The last act, and how long ago | Sosia can't tell thinking from waiting for its maker |
| Several at once | The newest it is still at | One line |
| A file's name | Data. One line, no hidden characters, cut in the middle | It is somebody else's words |
| How often it changes | At each act, and every ten seconds | Enough to see that it lives |
| Kept on disk | No | |

## Where it comes from

| Agent | Began | Ended |
|---|---|---|
| Claude Code | `content_block_start`, before a long file is written, then `tool_use` with its name | `tool_result` |
| Codex | `item/started`, and `commandActions` for a command that only reads or searches | `item/completed` |
| Grok Build, 1.0 and 2.0 | `tool_call`, then `tool_call_update` with a `kind` and `locations` | The same with `status` `completed` or `failed` |

Grok Build's messages were read from both real programs with the pretend model, Codex's from its own schema.

## Checklist

- [x] The acts, and an agent in the middle of several
- [x] Each of the three tells them
- [x] The card's line, and the room the island makes for it
- [x] The turn's note
- [x] Tests for each agent, the words, the card and the board
- [x] Both real Grok programs and the real Codex, with pretend models
- [x] The card looked at by day and by night
- [x] SPEC, changelog, roadmap
- [x] Review and fixes

## Check by hand

1. Hand over a job. Does the line change while the count stands still?
2. "How's it going?" Does Sosia say what it did last?

## Code review — 2026-12-26, against 2b12842

One reviewer took the three axes, as the change is small.

### Fixes

- [x] [Correctness] Stop could miss clicks: the card takes none for 0.4 seconds after a change, and it now changed at each
  act — only other buttons, another size or another question make it wait
- [x] [Correctness] A step that was refused or failed was "done" — "Tried to…"
- [x] [Correctness] With two at once, the one that was over could seem to go on — the newest it is still at is shown, and a new
  turn of Codex's ends what the last left open
- [x] [Correctness] Waiting for the owner's yes counted as working — the time begins at their answer
- [x] [Spec] Sosia's own note told the act while the job waited for the owner — only while it works
- [x] [Correctness] Claude Code's long files were named only once written — "Writing a file" as it begins
- [x] [Spec] Long names were cut at the end — in the middle
- [x] [Standards] A comment had landed on the wrong test
