# Research: feel — making Sosia quick (plan 08)

**Date:** 2026-12-18
**For:** `docs/plan/08-feel.md`. SPEC §9 (targets and tactics) and §13 Phase 4.
**Builds on:** `claude-code-measurements.md` (Claude Code's own timings), `claude-code-brain.md` (early start,
open questions 6 and 7), `talk-loop-harness.md` (`sosia-sim`), and plans 05–07 as built.

## Summary

- **Most of the tactics already exist in some form.** The turn goes to the brain as soon as Smart Turn says
  "finished". Words before a tool are said at once. Every acting tool returns a fresh snapshot. The brain
  process is started at wake. What is missing is measurement, and three gaps.
- **Gap 1: nothing records where the time goes.** There is no per-turn timing, so SPEC §9's targets can't be
  checked on real use.
- **Gap 2: an early turn can act.** When the user carries on talking after Smart Turn ended their turn, the
  reply is held (plan 05), but the brain's tool calls still run, including clicks and typing. SPEC §9's early
  start allows only read-only tools until the turn is confirmed.
- **Gap 3: tool calls can run at the same time.** The CLI sends each `tools/call` as its own request, and
  `ClaudeCodeBrain` answers each in its own task. If the model sends two acting steps in one response, they can
  interleave: two pointer moves, or the click before the typing. Confirms still gate irreversible steps, so
  safety holds, but order does not. Batching (tactic 2) makes this likelier, so it must be fixed first.
- **The benchmarks need the owner.** Comparing models costs plan usage, and SPEC §13 says to ask first. The
  script can be ready; the run waits.

## 1. Where a turn's time goes

The stages, and where each is visible in the code:

| Stage | Where | Notes |
|---|---|---|
| Speech ends | Listener `speechStopped(atMs)` | 0.2 s of silence after the last word. The real end is 200 ms before the event |
| Turn ends | Listener `turnEnded(atMs)` | Smart Turn's answer, a finished sentence plus 0.3 s, or 3 s of silence |
| Turn sent | `Conversation.startTurn`, at `brain.send` | After any earlier reply is cut and the brain's interrupt is done |
| First word | First `BrainEvent.words` | Claude's first text delta |
| First audio | `SpeakQueue.Event.firstAudio` | The voice has made and queued the first chunk |
| First action | `SosiaToolHost.perform`, at `willAct` | After the pointer and any confirm |
| Done | `BrainEvent.done` | |

Listener times are in milliseconds of audio heard. The others are wall-clock. The listener runs close to real
time, so the wall-clock time of speech end is the arrival of `turnEnded` minus
(`turnEnded.atMs` − `speechStopped.atMs` + 200 ms).

**Recording.** Apple's `OSSignposter` gives intervals that Instruments shows, at almost no cost. For the owner,
who will not run Instruments, a line per turn in a local file is more useful: numbers only, never words, in
`~/Library/Logs/Sosia/` next to the action log. A small script reads it and prints medians and p90s per stage.
CLAUDE.md's rule on logs holds: never committed.

## 2. Early start and provisional turns

**What Spark and plan 05 already do.** The listener ends the turn when Smart Turn first says finished (above
0.5), so the turn is sent early. If the user speaks again before the reply is heard, the reply is held: words
are kept back, and a new turn drops them; speech that comes to nothing lets them go.

**The gap.** Holding covers words, not tools. A tool call that arrives while the reply is held runs.

**SPEC §9 asks:** "Until the turn is confirmed, only read-only tools run."

**When is a turn confirmed?** Two conditions, both cheap:

| Condition | Why |
|---|---|
| 500 ms have passed since the turn ended | The listener reports speech 0.2 s after it starts, so a user who carries on within about 0.3 s is caught. Claude's first tool call takes about 1 s (measurements §2), so this rarely delays anything |
| The user is not speaking again (the reply isn't held) | If they are, wait: a new turn supersedes this one; speech that comes to nothing confirms it |

**Read-only tools** (`ui_snapshot`, `screenshot`, `point`, `highlight`, `clear_marks`) run at once. Acting tools
and `ask_confirm` wait for the turn to be confirmed. A superseded turn's waiting tools end with
`superseded: the user kept talking`, and the brain is interrupted as it already is.

**Wasted starts.** A turn superseded before any of its audio played was a wasted start: it cost plan usage. Count
them per session in the timing file.

## 3. One tool at a time

**Facts.** In the measurements, three `get_time` calls in one response ran within 150 ms, so the CLI does send
calls without waiting. `ClaudeCodeBrain.handleRequest` starts a detached task per request.

**Fix.** Chain each call's task behind the previous call's. Calls then run in the order the CLI sent them. The
step label changes as each starts, not when it arrives.

**A failed step ends the batch.** If a step fails, is declined, blocked or halted, any calls already queued
behind it are not run. Each returns `skipped: an earlier step in this batch didn't go through, so this one
wasn't run; look again before going on`. Without
this, a batch of "type the reply, click Send" would click Send after the typing failed. Send would still ask
first, but the user would be asked about the wrong thing.

## 4. Batching (tactic 2)

The prompt asks the model to send whole sequences when it knows them, such as filling a form's fields, then
stopping before the irreversible step. With §3 in place this is safe. How many steps a real task takes can only
be measured with Accessibility granted (an owner check).

## 5. Prepare while you talk (tactic 6)

- **The brain process** is already started at wake (`Talk.warm`), with `initialize` answered in about 250 ms.
- **The app's tree.** The first snapshot of an Electron or Chrome app is slow: Sosia has to switch on its
  accessibility tree (`TreeEnabler`). From the user's words so far (`ListenEvent.words`), Sosia can spot a
  running app's name and switch the tree on, and take a snapshot it throws away. Only read-only work: it never
  launches an app or acts.

## 6. Benchmarks (Phase 0 spike 3)

`scripts/measure/brain/drive.py` already measures the first word. For the comparison:
- about 10 runs per case;
- Opus 5.5 (effort low), Sonnet 5.5 and Haiku 5.5 (effort low);
- with a real screenshot and snapshot attached;
- report medians and p95s.

It uses the owner's plan, so it waits for their OK.

## 7. Open questions

1. Is 500 ms the right confirmation wait? It only matters if Claude answers faster than that. Check with the
   timing file.
2. Should `point` and `highlight` count as read-only? They show things on screen but change nothing. Yes for
   now.
3. The confirmation wait applies to `ask_confirm` too: a question shouldn't appear while the user is still
   talking.
