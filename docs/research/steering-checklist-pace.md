# Changing course mid-task: a live checklist, and "go faster"

**Date:** 2026-12-19
**Asked by:** the owner, 19 December 2026:
- "I'm not sure how you are handling multistep things. Does it create a checklist in the back so it knows what
  to do? That checklist needs to be changeable, so if the speaker changes their mind halfway through, the AI
  amends the checklist live."
- "In Skydive, if it's drawing or playing 2048, they can tell it to go faster and it speeds up. Can we look into
  this too?"

## 1. What happens now

| Question | Answer from the code |
|---|---|
| Is there a checklist? | No. A multi-step task lives only in the model's head, over its tool calls. |
| What if the user speaks mid-task? | Any finished utterance supersedes the turn: `Conversation.startTurn` calls `cutReply(.superseded)`, the brain is **interrupted**, and a new turn starts with the new words. |
| Does the model know what it was doing? | Partly. Claude Code keeps the cut-off turn in its history (measured in `claude-code-measurements.md`: it knew where it was cut). The new turn carries only a note about what the user heard. |
| Can the user change speed? | No. Pointer moves take 240–720 ms (`Tokens.Pointer.duration`), and the waits after events are fixed. |

So "actually, make it blue" or "go faster" **kills the task**, and the model has to work out from history how to
pick it up again. That is slow and easy to get wrong.

## 2. How others do it

### 2.1 Skydive

From openai.com/index/meet-skydive, the help article (help.openai.com/en/articles/20001745) and hands-on reports:

- "Keep talking to change course during any action." User input always wins over the agent's own.
- No visible plan or checklist is documented.
- Testers found that talking to it while it works can make it "confused and sluggish"; a single command left to
  run is faster (mindstudio.ai hands-on).
- Speed has two separate settings:

| Setting | Options | What it changes |
|---|---|---|
| Model speed | Default, Fastest | How quickly the model answers |
| Action speed | Deliberate, Balanced (default), Fast | How quickly it clicks and types |

- In the 2048 demo it "sped up when asked to go faster". How a spoken "faster" maps to the settings is not
  documented.

### 2.2 Claude Code: messages during a turn

From the Agent SDK reference (`SDKUserMessage`, code.claude.com/docs/en/agent-sdk/typescript) and the streaming
input docs. The CLI installed here is 2.1.286, and its stdin schema has the field.

| `priority` | What happens to a user message written while a turn runs |
|---|---|
| `next` (the default) | Claude reads it **in the same turn**, as soon as the tool calls it is running finish. If the turn ends first, the message starts the next turn. |
| `later` | Held until the turn ends. |
| `now` | Interrupts the turn. From 2.1.286, with `uuid` and `origin: {kind: "human"}`, running MCP calls move to the background instead, and Claude reads it in the same turn. |

- The `result` frame lists `user_message_uuids`: the queued messages folded into the turn. So Sosia can tell
  whether a message it sent was read in this turn or will start the next one.
- `--replay-user-messages` echoes stdin user messages on stdout as they are taken.

This is exactly the "steer" the owner asks for. A correction goes in as an ordinary user message with
`priority: "next"`, and the model reads it between two tool calls **without losing its place**. `interrupt` stays
for Stop.

**Read in the CLI's own code (19 December 2026, plan 17).** The 2.1.286 bundle was searched for the fields, which
spends no usage:

- its stdin schema for user messages has `priority: "now" | "next" | "later"`, and the message queue sets
  `priority ?? "next"`;
- queued messages are folded in "mid-turn" as `queued_command` attachments between tool calls;
- `result.user_message_uuids` is described as "client uuids of every user message whose prompt this turn has
  consumed … then any user message folded into the turn", at most 64, present whenever `user_message_uuid` is.

Sosia's design works whether or not a steer is folded in: one that isn't read starts the CLI's next turn, and the
brain keeps the stream open for it. So a live run is only a check of timing, and the by-hand test in plan 17 is
that check.

**Before this reading:** the docs describe these fields through the SDK. That the CLI takes them on raw stdin, and
how `user_message_uuids` looks, must be measured once on the owner's plan before the build relies on it, as plan
02 did with the tool channel.

### 2.3 The Claude API brain (Path B)

Sosia runs that loop itself. A correction is added as a `text` block after the `tool_result` blocks of the next
user message: the same "read at the next tool boundary".

### 2.4 Claude Code's own checklist

`TodoWrite` and the newer `TaskCreate`/`TaskUpdate` are built-in tools. Since 2.1.268 they are off by default on
the newest models ("newer models track multi-step work without a written todo list"), and Sosia runs the CLI with
`--tools ""`, which removes all built-ins. They also don't reach the Claude API path. **Sosia needs its own
checklist tool**, which works the same on both paths and can be shown on the overlay.

### 2.5 Other agents

- Codex CLI: Enter while it works steers the current turn; Tab queues a message (community write-ups).
- ChatGPT agent could be "guided or interrupted mid-task" (help.openai.com article 11752874), before it was retired.

## 3. Design for Sosia

### 3.1 The checklist: a `plan` tool

- **`plan`** sets the whole list, or changes items by number: add, rewrite, mark done, skip, remove. Each item is a
  short line, at most 12 items. It returns the list as it is now.
- Sosia keeps the list for the turn, and **for the turns after it until it is finished or cleared**. A task cut
  off by Stop or a new request then still has its list.
- The prompt: for a task of three or more steps, write the plan first. Tick items as you go. When the user changes
  their mind, change the plan first, then carry on from the first item not done.
- The island shows the current item as its step line (it already shows one step line), with "2 of 5" beside it.
  The whole list shows in the transcript box when the transcript is open. Nothing new pops up uninvited.
- A plan is the model's own text, so it is spoken nowhere and logged nowhere. It is never an instruction to
  Sosia: it only drives what is shown.
- Every acting tool's result ends with the plan's current item, `plan: 2/5 "Type the subject"`. The model can't
  lose its place in a long task, and the line is cheap.

### 3.2 Steering: talk without cancelling

When the user finishes an utterance while a task is running (the brain is mid-turn and acting):

| The utterance is… | Sosia… |
|---|---|
| "stop", "cancel", "never mind", "wait", "hold on" (alone) | cuts the reply and interrupts, as now. A plain stop word must stop at once. |
| a pace phrase ("faster", "slow down", §3.3) | changes the pace locally and steers a short note to the model. Nothing is cut. |
| anything else | **steers**: the words go to the brain as a message read at the next tool boundary, with a note that they came during the task. Sosia's speech still stops when the user talks over it (barge-in), and the cut-off note goes with the steer. |

- The rules that hold now still hold.
  - While the user is speaking, acting tools wait (`TurnGate.speechStarted`), so a step can't land under their
    words.
  - While a step waits for Return, speech is ignored.
  - Esc twice is the hard Stop.
- If the brain finished its turn before it read the steer, the steer starts the next turn. On Path A the CLI does
  that itself. Sosia keeps the same reply open until the CLI's next `result`, so the conversation sees one reply.
- When nothing is running, an utterance starts a turn, as now.
- A steer is also a question the model can answer in passing ("what's that button?"). It answers in a few words
  and carries on.

### 3.3 Pace

Three action paces, like Skydive's action speed. The model's speed stays the existing model and effort settings.

| Pace | Pointer move | Gap between keys | Settle cap | Note to the model |
|---|---|---|---|---|
| Steady (default) | 240–720 ms, as now | 120 ms | 1,500 ms | — |
| Quick | half: 120–360 ms | 60 ms | 1,000 ms | "Go faster: send longer batches, look only when you need to." |
| Fastest | no travel: the pointer jumps and shows its ripple | 30 ms | 700 ms | "As fast as you can: longest batches, look only after each batch." |

- **Spoken pace phrases** are recognised in Sosia, not by the model, so the change is immediate: "faster", "go
  faster", "speed up", "quicker", "hurry up" step up one pace; "fastest", "full speed" jump to Fastest; "slow
  down", "slower" step down; "normal speed" goes back to Steady. The match is exact on the whole utterance, after
  dropping "please" and filler. "Can you go faster on the second part?" is not a pace phrase: it is steered to the
  model, which can call `pace` itself.
- **A `pace` tool** lets the model change pace when the user asks in other words.
- The pace lasts until Sosia sleeps, then returns to the setting (Steady by default). The settings window gets a
  "Pace" choice.
- **What pace never changes:** the confirm gate, the user's input pausing Sosia, Stop, the risk rules, and the
  settle rule's minimum wait (a step must still be seen).
- The island shows the pace when it isn't Steady, as a small "Quick" or "Fastest" tag.

### 3.4 What the model is told about pace

At Quick and Fastest, the note above goes in with the steer, or in the next acting tool's result if the pace was
set when no turn was running. In 2048 it means "send eight moves, not four". In a form it means "fill the fields
in one batch and don't look again in between".

## 4. Risks

| Risk | Mitigation |
|---|---|
| The CLI doesn't take `priority` on raw stdin | Measure first (§2.2). Fallback: the current supersede path, with the checklist carried over so the new turn resumes. |
| A steer lands after an irreversible step was approved | Every irreversible step still needs Return. A steer can't approve anything. |
| Background chatter becomes a steer | Same risk as starting a turn now. The model is told the words came mid-task, and the prompt says to ignore words not meant for it. |
| A pace phrase is misheard | Pace changes only what is shown and the waits, never what is allowed. Saying "slow down" undoes it. |
