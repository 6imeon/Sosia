# Plan 47: Any model

**Date:** 2026-12-23
**Status:** built, 2026-12-23. The owner chose **One list** on 2026-12-23
**Based on:** `docs/research/openai-and-any-model.md` §5, `docs/design/models.html`. From the owner: "whatever we can
do with Claude we should be able to do with OpenAI", and "it should be model agnostic, we can plug and play any model
in future".

## Goal

Sosia stops knowing which company its model comes from. A way to reach a model is one **connection**, and adding one
means writing one new piece and adding it to one list.

This plan adds no new provider. Claude works exactly as before, through the new shape.

**Done means:**

- nothing outside a connection's own folder names a provider, except coding apps and their notices (plan 50);
- both Claude connections pass every test they pass today;
- saved settings carry over: the same connection, model, effort, fast mode and key;
- Settings → Model shows the connections as a list, and each remembers its own model and effort;
- a pretend connection in the tests can be added, chosen and talked to without touching any other file.

## The plans that follow

| Plan | What |
|---|---|
| 48 | ChatGPT on the owner's plan, through Codex |
| 49 | OpenAI's API with a key: computer use, web search, a faster tier |
| 50 | Codex's notices in coding apps, as Claude Code has |
| 51 | Any other model, by address and key |

## Design

| Question | Choice | Why |
|---|---|---|
| The unit | `Connection`: maker, how it is paid for, state, models, features, and `makeBrain` | Everything that differs is in one place. `Brain` itself stays as it is. |
| The list | `Connections.all`, one array | One line to add a provider. |
| Its id | A string. `claude-code` and `claude-api` stay | Saved settings keep working, and an unknown id falls back to the first connection. |
| Features | A set: computer actions, web search, fast mode, plan usage | The app asks "can it?", never "is it Claude?". |
| State | Ready (with the plan's name), signed out, not installed, too old, needs a key | One set of rows in Settings, one set of spoken words. |
| Model and effort | `ModelInfo` and `Effort` in `Brain`, neutral. Each connection checks its own ids | Claude's id rule must not refuse a GPT name. |
| Efforts a model has and Sosia doesn't know | Kept in the provider's order, not offered | Settings offers low, medium and high, as now. |
| Choices | Model, effort and fast mode saved per connection | Trying ChatGPT and coming back must not lose the Claude choice. |
| Usage | A window has a length, a share used and a reset time | Go has one window of 30 days; Claude has 5 hours and 7 days. |
| Computer actions | Each API brain turns its provider's actions into Sosia's own | `ComputerToolset` and the gate see one shape. |
| Prompt additions | One per feature, not per provider | The same words serve both APIs. |
| Words | The connection's name goes in: "ChatGPT is slow to answer" | — |
| Tasks and research | Use the chosen connection, as now | One thing to choose. |
| Safety | Unchanged. The gate is in the tool host, behind every brain | A new model can't go round it (SPEC §11). |
| A plan's login | Stays in its maker's own unmodified program, whoever the maker is | Today's rule for Claude, said for all. |

No new dependency.

### Changes while building

| Planned | Built | Why |
|---|---|---|
| A set of features | `hasFastMode` and `startsOverAtSleep` | They are the only two the app asks about. Computer actions, web search and usage already show themselves: a brain has them or it doesn't. |
| One state for every connection | `PlanState` for a plan; a key is there or it isn't | A key has no program to be missing or too old. |
| Prompt additions by feature | The three API additions no longer name Claude, but keep its action names | The words can only be shared once a second API exists; plan 49 decides. |
| A neutral shape for computer actions | The shape Claude's toolset has already | It is plain (an action, a coordinate, some text). OpenAI's connection uses Sosia's own tools instead (plan 49). |
| An unknown connection falls back to the first | It does, and the saved choice is kept | Going back to a build that has it brings it back. |
| Efforts Sosia doesn't know are kept, not offered | They are left out as the list is read | Nothing used them. A model with none that Sosia knows is sent no effort, and its maker's own default applies. |
| A Sign in button | "Copy command", with the command to type in Terminal | Claude Code signs in only there. Plan 48 adds a real button for ChatGPT. |
| — | A connection that isn't ready hides its model and effort | As in the design. They come back when it is ready. |
| — | A key is removed only from the row in use | A row that isn't in use stays one line. Choose it, then remove. |
| — | Removing the key in use moves to the first ready connection, and saving a key chooses its own | A connection without its key can't answer. |
| — | A plan's state is asked for when the window comes forward | It notices a sign-in made in Terminal. |

## Settings → Model

From `docs/design/models.html`, the owner chose **One list**. It is also the one that grows without changing shape.

- The Claude tab becomes **Model**, with a chip for its icon.
- Each connection is a row: its name, and "Max plan, through Claude Code" or what it still needs.
- A row that isn't ready has a button, Sign in or Add key, and no circle to choose.
- The chosen row opens to show its model, effort, usage, and fast mode or key where it has them.
- The preview joins the orb to the model and says how it is reached.
- Coding app notices come last, as their own group.
- No company logos: names only.

Until plan 48 lands the list holds the two Claude rows, and "Add another model" waits for plan 51.

## Checklist

- [x] `Brain`: `Effort`, `ModelInfo`, `UsageWindow`, `Connection`, `PlanState`.
- [x] `ClaudeCodeConnection` and `ClaudeAPIConnection`, with everything Claude-only moved behind them.
- [x] `Connections.all`; `BrainChoice` goes.
- [x] Settings saved per connection; the old form still reads, tested with a real old value.
- [x] `ModelCatalog` holds a list per connection; the old saved lists still read.
- [x] `APIKeyStore` per connection; the saved Claude key stays where it is.
- [x] Usage by window length: Settings, the warning, background tasks' warning.
- [x] ~~Prompt additions by feature.~~ None needed (plan 49); here they only stopped naming Claude.
- [x] Spoken and shown words take the connection's name.
- [x] Computer actions: the shape Claude's toolset has is the neutral one. OpenAI's connection uses Sosia's own tools instead (plan 49).
- [x] Settings → Model, day and night. By keyboard and VoiceOver: hand test 4.
- [x] `sosia-chat --connection <id>`.
- [x] A pretend connection in the tests: added, chosen, talked to.
- [x] A test that no provider is named outside its own folder and the coding apps.
- [x] SPEC §7 and §11, CLAUDE.md's login rule, README, roadmap.

## Hand tests (at the end)

1. After the update, Settings → Model shows the connection, model and effort you had.
2. Talk to Sosia on Claude: nothing has changed.
3. Change the effort on one connection, switch to the other and back: it is remembered.
4. In Settings → Model, use Tab, Space and VoiceOver: each row says its name, how it stands and whether it is chosen.

## Code review — 2026-12-23, against c9d136a

Three axes: Standards, Spec and Correctness. No break of a safety rule.

### Fixes

- [x] [Correctness, Spec] Settings could show an effort that wasn't sent, after a switch or once a list came — the window now works out the one that is sent.
- [x] [Correctness] Each check of the plan left a temporary folder — one folder for a run.
- [x] [Correctness] A `claude` that was slow to answer showed as not installed — no answer now changes nothing.
- [x] [Correctness] A fetch begun with a removed key could bring its list back — it is dropped.
- [x] [Correctness] A plan check asked for during another was lost — it runs after.
- [x] [Correctness] A part added to a saved choice later would have lost all choices — a missing part takes its default.
- [x] [Correctness] Tasks on two plans would repeat the usage warning — one count per maker.
- [x] [Correctness] `sosia-chat` cut a long key short — it reads up to 1,023 characters.
- [x] [Spec] The debug window named Claude's models, which the test for names catches — sample names.
- [x] [Spec] SPEC §11 lacked the rule on logins — added.
- [x] [Spec] The preview didn't say how the model is reached, or dim when it can't be — it does both.
- [x] [Spec] A program that is too old had no way on — it gives the command to update.
- [x] [Standards] The checks for the brain and for Settings were written twice — once.
- [x] [Standards] A brain could forget to say its maker — it must say.
- [x] [Standards] Ids as plain strings in saved tables, `Connections` as a struct, `UsageWords` in the wrong file, a file named for a type it no longer held, and comments that still said Claude or Path B.

### Not fixing

- `ModelPick.effort` as text — it is saved as text, and a value from a newer build must not lose the model beside it.
- A shared `Claude` type for the API and CLI folders — three small facts, all in one file already.
- A key reader inside `ModelCatalog` — two callers, one line each.
- `quietTools` and `terminalTools` — the first is Sosia's idea, the second is Claude Code's name for it.
- The switch on plan or key in several places — two cases. A third would move the details into `Payment`.
- A sign-in button, a note by a row, connections added while running, models with no key, and a flag for web search — plans 48 and 51 add them when they need them.
