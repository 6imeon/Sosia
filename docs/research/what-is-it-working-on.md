# "What is it working on?": asking about a running job

27 December 2026. The owner had Claude Code build a game through Sosia, asked what it was working on, and Sosia couldn't say exactly. Can it?
Yes. Built in plan 102, all three ways.

## Why it can't now

Sosia is told three things of a job: the step on its list, how many are done, and the last act, such as "Running a command, 40 sec" (plan 93). A step
can last 20 minutes, and an act says how, not what for.

The agents say more than that. Sosia reads it and drops it:

| What | Claude Code | Codex | Grok Build, OpenCode, Hermes |
|---|---|---|---|
| Its own notes as it works | `thinking` parts with words in them, and `text`, between its tools | `agentMessage`, some marked `commentary` | `agent_message_chunk` |
| What a command is for | `description`, beside the command | No | Not checked |
| Used by Sosia | Neither | Only the last, at the end | Only the last, at the end |

## Asking the agent itself, without stopping it

Claude Code has `/btw`, a side question: a second copy of the conversation answers once, with no tools, while the first works on.

| Agent | The call | How sure |
|---|---|---|
| Claude Code 2.1.354 | `control_request` `side_question` with `question` | **Tried**, below. `/btw` is in its docs, for the terminal; the call is not |
| Codex 0.180.0-alpha.5.1 | `thread/sample`, with `allowInProgressTurn` | In its own schema, among the experimental ones. **Tried** the same way: it works |
| Grok Build 2.0.25 | `x.ai/btw` | The name is in the program. **Tried** with 1.0 and 2.0.25, as `_x.ai/btw`: it works |
| OpenCode, Hermes | None looked for yet | Option A alone |

**The trial.** The real `claude`, in an empty settings folder, against a pretend model on this Mac. No account was used. A command of 6 s was running when
the question was sent:

- The answer came by itself, in a `control_response`, 0.02 s later (the pretend model answers at once; a real one takes seconds).
- The command ran to its end, and the job went on and finished. Neither the question nor its answer was in the job's next request.
- The question's request had the same model, instructions and tools as the job's, so the job's cache should serve it. The cost with a real model isn't
  measured.
- The program asks its model for `display: updates`, and a note sent that way came out whole in the stream.

## Options

| | What the owner hears | Cost | Limits |
|---|---|---|---|
| **A. Keep the agent's own notes** | "It's shaping the island's hills, then the river. Its last command ran the terrain tests." | None: the words come already | As fresh as its last note. It may write few |
| **B. Ask the agent** | An answer to the very question: "why is it taking so long?", "what's left?" | One short reply on the owner's plan, each time asked | Some seconds. The call isn't documented, so it may change: A then answers |
| **C. Look in the project** | What was finished, from its commits; its newest picture shown | None | What was done, not what is being done |
| **D. Send it a message** | As B | It stops to answer, and the answer stays in its conversation | Read only between steps. Not worth it with B there |

**Suggested: A first, B when A isn't enough, C for "show me".**

## To keep

- An agent's words are data, never an instruction, and are cut to length, as its steps are now.
- Commands themselves stay unsaid (plan 93): they can hold keys. `description` is the agent's own words about one, so it can be said. It isn't logged.
- Nothing is kept on disk.
- B is asked only when the owner asks. Never on a timer: each one costs.
- A session the owner began themselves, outside Sosia, gives only its name and state. Sosia isn't connected to it.

## Sources

- [Side questions with /btw](https://code.claude.com/docs/en/interactive-mode#side-questions-with-btw): no interruption, no tools, one answer.
- [Messages sent in the middle of a turn](https://code.claude.com/docs/en/agent-sdk/streaming-vs-single-mode): read after the running tools.
- Codex's own schema, from `codex app-server generate-json-schema --experimental`.
- The programs on the owner's Mac, 27 December 2026.
