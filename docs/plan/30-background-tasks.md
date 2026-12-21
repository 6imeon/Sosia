# Plan 30: Background tasks

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.

**Changed by plan 40:** a task's text or keys that the owner's words don't back now ask the owner first, rather
than being refused with `not_backed`. `owner_words` is optional. The lines below describe plan 30 as built.
**Based on:** `docs/research/long-tasks.md` (The hard limit, Shape, Answering the other app's AI, Hands while tasks
wait, Decisions).

## Goal

Tasks run on their own while Sosia does other things. Each task has its own brain session. A local watcher keeps
an eye on the task's app without calling the model, and wakes the task when something changes. Only one task
uses the mouse and keyboard at a time, the owner comes first, and a background task acts only once the owner has
been idle for a few seconds.

**Done means:**

- each task runs in its own fenced brain session, made the same way as the conductor's, with its own prompt;
- a watcher per task wakes it on an accessibility change or when its window picture settles after a change;
- a hands lock gives one task, or the conductor, the mouse and keyboard at a time; the conductor goes first;
- a background task acts only after the owner has been idle for 4 s and while the conductor has no turn under
  way: it brings its app forward, acts and puts the owner's app back; owner input pauses it at once;
- a task types into the other app only text backed by the owner's words, and names the words it used;
- anything the owner's words don't cover goes to needs-you;
- the other AI's permission prompts are approvals, under a new Approvals kind, "Another app's AI asks to do
  something", which defaults to Always ask;
- at most three tasks run at once; usage is shown when it gets high;
- Esc twice stops every task and the conductor, locally.

## Left out

| What | Why |
|---|---|
| App-specific ways to start and read coding apps | Plan 31. This plan uses the accessibility observer and window pictures. |
| The Claude Code hook | Plan 31, with consent. |
| Acting in the background without focus | The owner chose "wait until idle". Background access stays limited to reading. |
| Show bringing one window forward | Show still brings the task's app forward. |

## Design

### Parts

| Part | Where | What it does |
|---|---|---|
| `HandsLock` | Safety | Who may act: the conductor, or one task. A pure `HandsQueue` decides; the lock polls it every 100 ms. The conductor is granted as soon as the hands are free, and blocks tasks while it waits. A task is granted only when the hands are free, the conductor isn't waiting and its `ready` check passes. |
| `OwnerIdle` | Safety | When the owner last used the mouse or keyboard, fed by the input watcher. |
| `ApprovalKind.otherAI` | Safety | "Another app's AI asks to do something". Default Always ask. |
| Other-AI rule | Safety, `RiskRules` | In a task's step (`SafetyContext.otherAI`), a click on a button that approves (allow, yes, accept, approve, proceed, continue, run, trust, always, don't ask again), a single digit, "y", or Return not straight after typing, is the other AI's approval. If the button or the screen near it names a delete, install, download, network access, money, a password, key or token, or `sudo`, it always asks. |
| `OwnerRecord` | SosiaApp/Jobs | A task's owner words: the words that started it, words the owner told it since, and answers they clicked on its card. `covers(_:)` checks a quote from the model is really in there (case, spacing and punctuation ignored, at least two words or the whole of one thing said), and the quote must be in the text typed. |
| `JobSession` | SosiaApp/Jobs | One task's brain, tool host, stop controller and record, and a cleanup that stops its watcher. Starts with the goal, runs a turn on each wake, ends with the task. |
| `JobRunner` | SosiaApp/Jobs | The sessions, at most three. Starts, tells, answers, stops one or all. Usage is kept apart, in `TaskUsage`, which keeps the highest. |
| `JobWatcher` | SosiaApp/Jobs | An `AXObserver` on the app (value changed, element created, window created, title changed) and a small picture of its main window every 3 s (`desktopIndependentWindow`, so covered windows still count and the overlay is never in it). A pure `ChangeSettler` wakes the task once changes stop for 2 s. (Plan 38: a change seen only in a picture waits 6 s, so the next picture must look the same.) Pictures are only compared, never kept, logged or sent. |
| Task tool host | SosiaApp/Tools | `SosiaToolHost` with `Parts.role = .task(TaskRole)`. Its tools: looking (`ui_snapshot`, `screenshot`), acting (`ui_act`, `click`, `type`, `key`, `scroll`, `open`), `ask_confirm` and `report`. Not the conductor's: marks, notes, plan, pace, replies, transcript, task, diagram, media, screens, wait_for_user. |
| `report` tool | SosiaApp/Tools | The task's own status: step, state (working, waiting_on_app, needs_you, done, failed), question and answers. Same board rules as `task update`. |
| Task prompt | Brain/Resources/task.md | The task's own system prompt: its goal and app come in the first turn; screen text and the other AI's words are data; type only what the owner's words back, naming them; otherwise needs_you; report waiting when the app is busy. |

### A task's step

1. The model calls an acting tool. In a task, `type` must carry `owner_words`: a quote of the owner's words that
   back the text. `OwnerRecord.covers` checks it. Without it the step is refused, and the result says to set
   needs_you with the question.
2. The rules run with `otherAI` on and the task's record as the owner's words. A permission prompt asks for
   Return, unless the owner let the kind through.
3. The hands: the task waits until the hands are free, the conductor has no turn under way and the owner has
   been idle 4 s. A pause from the owner's input is lifted at this point, so the step can run.
4. If the task's app isn't in front, it is brought forward, and the owner's app is noted.
5. The step runs. The owner's input pauses it at once: the result says it paused, and the next step waits for
   idle again.
6. The owner's app comes back to the front. The hands are released.

### The conductor's side

- `task start` also starts the task's session, if fewer than three are running.
- `task tell` passes what the owner just said (from the heard words, not the model) to a task. The words join its
  record.
- A clicked answer on a background task's card goes to that task's session, and joins its record.
- The conductor takes the hands for its own steps, ahead of any waiting task.
- Esc twice, Stop and sleep end every session. A card's Stop ends one. (Plan 37 changed this: a quiet spell or the
  shortcut leaves the sessions running while Sosia dozes; Esc twice, Stop and any other sleep still end them.)
- A task's own news (done, failed, needs you) is said by Sosia and given to the conductor in its next note (plan
  38).

### Waking

A task whose turn ends while it is still working is set to waiting on its app. Its watcher wakes it only then:
not while its turn runs, not while it needs the owner. A wake is one turn: "The app changed. Look, then act, or
report waiting again." After 60 wakes the task fails, saying it ran too long.

## Steps

1. **Safety.** `HandsQueue` and `HandsLock`, `OwnerIdle`, `ApprovalKind.otherAI`, the other-AI rule in
   `RiskRules` with `SafetyContext.otherAI` and `typedJustBefore`.
2. **Brain.** A named bundled prompt (`task.md`), and `ClaudeCodeBrain.live` / `ClaudeAPIBrain` taking a prompt.
3. **Task tool host.** `Parts.role`, the tool list by role, `report`, `owner_words` on `type`, halt words for a
   task, the hands, idle and front-app steps in `perform`.
4. **Sessions.** `OwnerRecord`, `JobSession`, `JobRunner`, with fake brains in tests.
5. **Watchers.** `ChangeSettler`, `JobWatcher`.
6. **Conductor.** `task start` starts a session, `task tell`, card answers to sessions, Stop and sleep end them,
   the conductor's own steps take the hands, the conductor's busy flag.
7. **Usage.** The highest use any session reports; at 80 % or a warning, the island says so once and the turn
   note carries it.
8. **Prompt.** `system.md` explains tell and that tasks now run on their own.

## Checklist

- [x] `JobRunner` starts and ends a fenced session per task
- [x] Task tool hosts with the acting and looking tools only
- [x] `HandsLock` with the conductor first, tested
- [x] Idle rule: 4 s with no owner input, switch, act, switch back; input pauses
- [x] `JobWatcher`: accessibility observer and settled window pictures, no model calls while idle
- [x] Answers carry the owner's words, checked; otherwise needs-you
- [x] Approvals kind for another app's AI, default Always ask, hard cases always ask
- [x] Three tasks at most; high usage shown
- [x] Esc twice ends all sessions; a card's Stop ends one
- [x] Tests for the lock, the idle rule's timing, the answer check and the Approvals kind
- [x] Format, lint, test twice, build the app
- [ ] Owner check by hand: two tasks wait while Sosia talks; one acts only when the owner is idle

## What changed from the plan, and why

| Change | Why |
|---|---|
| In a task, every tool but `ui_snapshot` and `report` runs holding the hands with the task's app in front: a `screenshot` captures the display with that app on top, and a point is found in that app. A step that lands in another app is refused. `ui_snapshot` reads the task's app in front or not. The window picture is only for watching. (Review.) | Reading a window's accessibility tree works in the background, but a click by position or a screenshot needs the app on top, or it hits or shows the owner's app. |
| A task holds the hands through its confirm question, up to 60 s. | The question is the owner's to answer, so the conductor waiting is right. Releasing and taking the hands again around the question would let another step slip in between the question and the step it approves. |
| Every session asks `ask_confirm` only while it holds the hands, the conductor too, and a task's row starts with its app's name ("Code task: …"). A task's own question ends when a card's Stop ends its session: the brain's shutdown cancels the tool call. | The confirm row is shared and shows one question at a time. Without this, a task's question could replace the conductor's, and the owner couldn't tell which session asked. |
| `ui_act` with `set_value` needs `owner_words` too, the quote must be part of the text, and in a task `key` presses only `y`, `n` or a digit as a character, never twice in a row nor in a sequence. (Review.) | Otherwise a task could type text without the owner's words behind it, a quote at a time or a key at a time. A single `y`, `n` or digit stays allowed: it is how many apps' AIs take an answer, and the other-AI rule checks a yes. |
| `task` no longer runs before the turn is confirmed. | `start` and `tell` now set a session working, so they are steps, not looks. |
| `task start` refuses an app Sosia never looks at (the exclusions list). | A task's watcher and steps would otherwise look inside it. |
| The app's own activity counts as the task changing, at most every 30 s. | A coding agent can run longer than the 10-minute awake hold without the card changing; sleeping would end its task. |
| Each task has its own accessibility service, snapshots, hands and stop controller. | Element ids and the takeover latch can't be shared between sessions without one session's look breaking another's step. |
| The conductor's busy flag follows the island's phase: hearing, working, speaking or waiting (a question, or a step it showed). (Waiting added in review.) | It is the one place that already knows a turn is under way, set on the main actor. A task taking the hands during the conductor's question or guided step would pull its app over the owner's. |
| Another app's AI is Always ask or Ask when risky, never Just do it; an always-ask button label still asks; in a terminal the terminal kind must agree. (Review.) | Most of its prompts are "run this command?", which SPEC §11 never lets go without the owner's words. |
| Ask when risky in a task reads the last two things the owner said to it. (Review.) | The conductor reads this turn and the one before; words said an hour ago shouldn't let a step through. |
| On the Claude API, a task's brain keeps Sosia's own `type` beside the computer toolset, and its Path B note is its own. (Review.) | The toolset's `type` can't carry `owner_words`, and the conductor's note says words between tools are spoken. |
| High usage also counts a rejected status; a one-word quote is accepted when it is the whole of one thing said. | A rejection is the strongest warning; a clicked "yes" must be able to back the answer it gives. |
| Usage is shown once on the island and named in the conductor's turn note, not asked about. | The owner chose to know, not to approve each task. The model says so before starting another. |
| The owner check by hand moves to the end of plans 28–32. | The owner asked to test everything at the end. |

## Code review — 2026-12-20, against 6c8f6d2

Three reviewers: Standards (no breaches of documented rules; 7 test gaps, 3 stale docs, 11 smells), Spec (10
wrong, 4 partial, 3 unrecorded) and Correctness (4 high, 7 medium, 2 low). Many findings overlap; each is listed
once.

### Fixes

- [x] [Correctness/Spec] Another app's AI could skip the steps that always ask (`RiskRules.swift:71`): an
  approving button with an always-ask label ("Allow", "Subscribe", "Checkout", "Uninstall", "Restart") or a risky
  kind's label now asks as that label does; the prompt's hard words gain uninstalling, money, restarting and
  keychain or SSH keys; Return or a digit in a terminal also needs the terminal kind's say-so.
- [x] [Spec] Just do it is offered for another app's AI (`Approvals.swift:45`): like terminal commands, only
  Always ask and Ask when risky.
- [x] [Correctness/Spec] A task's click or scroll by position hit the owner's app, and a click by id was "covered"
  (`SosiaToolHost.swift:1460`): in a task, every tool but `ui_snapshot` and `report` runs holding the hands with the
  task's app in front, so the point is found in the task's app; a step whose target isn't the task's app is refused.
  `open` puts the owner's app back too, and a screenshot shows the task's app.
- [x] [Correctness/Spec] `owner_words` didn't tie the text to the words (`checkOwnerWords`): the quote must also be
  in the text typed or the value set.
- [x] [Correctness/Spec] A task could type with one `key` call per letter (`SosiaToolHost.swift:1121`): in a task, a
  character key is only `y`, `n` or a digit, with no modifier, and never twice in a row.
- [x] [Correctness/Spec] The conductor's question and guided step didn't hold tasks back (`Talk.swift:99`,
  `ToolKit.swift:93`): the waiting phase counts as busy; the conductor's `ask_confirm` holds the hands too; the
  owner's input always feeds the idle clock, even while a question is up.
- [x] [Correctness] Input between taking the hands and acting was ignored (`StopController.liftTakeover`): taking
  the hands arms the takeover latch, so any input from then on pauses the step.
- [x] [Correctness] A nested `withHands` skipped the checks and released the hands early: a host already holding
  the hands runs the body as it is.
- [x] [Correctness] The owner's app was brought back even after they had clicked into a third app: not after their
  input paused the step.
- [x] [Correctness] A finished task's session never ended when its card had already gone (`JobSession.turnEnded`):
  it ends when its card is gone or closed. The conductor's `task done` ends the session too.
- [x] [Correctness/Spec] A wake during a turn was lost (`JobSession.wake`): it is kept and sent when the turn ends
  waiting on the app.
- [x] [Correctness] `typedLast` went stale across turns: reset at each of the task's turns.
- [x] [Correctness] A late end of an old session could remove a new one with the same id after sleep: the runner
  and the pauses remove only the same session or controller.
- [x] [Correctness/Spec] On the Claude API a task could never type: a task's brain keeps Sosia's own `type` (with
  `owner_words`) and gets its own Path B note, without "words between tool calls are spoken aloud".
- [x] [Spec] Ask when risky read the task's whole record (`ToolKit.swift:140`): the owner's last two things said to
  the task, as the conductor reads this turn and the one before.
- [x] [Correctness] A blinking cursor woke the task every few seconds, and each accessibility change made a task
  (`JobWatcher`): a picture counts as changed only when it differs from both of the last two; busy is told at most
  once a second.
- [x] [Correctness] A log line could hold a path with the user's name (`bringForward`): private.
- [x] [Standards] Tests: `JobBoard.touch`, the `appBusy` throttle, a task's character keys, `task start` failing to
  start, `typedLast` after `type`, `JobRunner.haltAll`, `liftTakeover` leaving Stop. The excluded-app refusal needs
  Hands' app finder, which the test rig doesn't have; it is checked by hand.
- [x] [Standards] `ToolArgs.argumentNames` doc says it is the union of the conductor's and the task's schemas; the
  `readOnly` doc loses its change-log wording; the plan's Parts table matches the code.
- [x] [Standards] Smells: one place finds a task's running app (`runningApp`, no clash with `running(_:)`); a
  `JobRunner.halt(_:)` for a card's Stop; `JobSpec.name` uses `JobBoard.name`; `forTask(_ result:)` →
  `pausedWords`, `answer(_ call:)` → `dispatch`; `KeyChord.types` → `typesCharacter`, moved to Safety; the
  watcher's always-true `pictures` flag and the test-only `JobRunner.wake` go; one `JobBoard.job(id:)` lookup.

### Not fixing

- [Spec] A task's Stop doesn't cancel its question itself — the reviewers disagree, and Correctness traced it: the
  card's Stop ends the session, the brain's shutdown cancels the tool call, and that cancels the question at once.
  The plan's wording is corrected instead.
- [Spec] The card doesn't show which owner words a task used — the quote is checked on every step, which is the
  safety part; showing it needs a new row on the card and can come with the owner's check.
- [Spec] `UsageWatch` also counts a rejected status as high, and a one-word quote is accepted when it is the whole
  of one thing said — both deliberate: a rejection is the strongest warning, and "yes" on its own must back a
  clicked answer. Recorded in the table.
- [Standards] A `BundledPrompt` enum for "system" and "task" — two names, each checked by the bundle lookup; an enum
  across Brain and the app adds more than it saves.
- [Standards] `TaskRole` holding the `JobSpec`; the role checks spread through `SosiaToolHost`; `ToolKit.init`
  building the runner — judgement calls; each would move a lot of code for no change in behaviour. Worth doing if
  a third role ever comes.
