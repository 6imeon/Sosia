# Plan 74: connectors

**Date:** 2026-12-24
**Goal:** "Add this to my Notion." Sosia uses the service itself, instead of clicking through its app.
**Based on:** `docs/research/next-level.md`, idea 6, step 5. A connector is a program that speaks the Model Context
Protocol, the way most services now offer their tools to an assistant.

## Design

| Decision | Choice | Why |
|---|---|---|
| Which | Programs the owner adds in Settings → Working → Connectors: a name and the command its page gives. Off at first | The owner's decision, 24 December |
| Adding one | A click runs it once and says how many things it can do. One that doesn't answer isn't kept | |
| How it runs | On this Mac, without a shell, from Sosia's own small list of settings. It starts when first wanted and ends when Sosia sleeps | It isn't told anything about Sosia or its keys |
| Its secret | One `NAME=value`, in the Keychain, given to that program alone | |
| One tool, for every model | `connector`: `tools` lists what one can do, `call` does one thing | A hundred tools in the model's list would slow every turn. It works the same with Claude and ChatGPT |
| Approval | Every call asks, with the connector, the tool and all that is sent, up to 1,200 characters. Settings → Approvals can't loosen it | Its own word on what is harmless can't be trusted |
| What it says | Fenced, and counted as screen text, its descriptions too | Data, never an instruction |
| What it asks for | Refused, but for "are you there?" | It could otherwise use the owner's plan or read files |
| Passwords and card numbers | Refused, as when typing | SPEC §11 |
| Stop | Ends the wait and tells the program. What it has already done stays done | |
| Background tasks | None | They have their own app to work in |
| Not built | Connectors over the web, with a sign-in | Most have a program too; a browser sign-in needs a plan of its own |
| Dependencies | None. The protocol part is small | |

**What the owner takes on:** a connector runs with the owner's own permissions. Sosia can't see what else it does.
Settings says so.

## Checklist

- [x] The client: hello, tools, calls, Stop, time limits
- [x] The `connector` tool, offered only when on
- [x] Settings → Working → Connectors
- [x] Tests, SPEC, README, prompt
- [x] Review, tests twice

## Check by hand

1. Add a connector you use. Does "Check and add" say how many things it can do?
2. Ask for something from it by name. Can you read all that is sent before Return?
3. How long does the first use take, and the second?
4. Press Esc twice while it works.

## Code review — 2026-12-24, against b3201b8

One reviewer read this plan and the fixes from plan 73's review.

### Fixes

- [x] A password in a call wasn't refused. It is now, by its name or in a text
- [x] Plan 73: a script could still press a button (`perform`) or fill a field through System Events. Both refused
- [x] A connector ran on after it was removed or turned off, and could outlive Sosia. It now ends at once, and at quit
- [x] A secret with a space in it couldn't be kept
- [x] A connector's own tool name could put words in the question. Only plain names are taken
- [x] A call that failed was recorded as done. One that was stopped or timed out now says it may have been done, so that
  it isn't done twice
- [x] A secret put at the front of the command showed in the message. It isn't repeated, and a connector's secret is taken
  out of whatever it says
- [x] Very long numbers would have been rounded on their way. They are refused, to be sent as text
- [x] The island's row no longer offers Return on a question it cuts short
- [x] The question says why, when an address on the screen or a "never" line is in it

### Not fixing

- A key inside the command itself shows in Settings and to other programs on this Mac. Settings says to keep keys out of it
- A command a script started that ignores being asked to end runs on: forcing it could leave a file half written
