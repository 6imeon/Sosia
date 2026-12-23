# Plan 47: Any model

**Date:** 2026-12-23
**Status:** in progress. The owner chose **One list** on 2026-12-23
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

- [ ] `Brain`: `Effort`, `ModelInfo`, `UsageWindow`, `Connection`, `ConnectionState`, `ConnectionFeature`.
- [ ] `ClaudeCodeConnection` and `ClaudeAPIConnection`, with everything Claude-only moved behind them.
- [ ] `Connections.all`; `BrainChoice` goes.
- [ ] Settings saved per connection; the old form still reads, tested with a real old value.
- [ ] `ModelCatalog` holds a list per connection; the old saved lists still read.
- [ ] `APIKeyStore` per connection; the saved Claude key stays where it is.
- [ ] Usage by window length: Settings, the warning, background tasks' warning.
- [ ] Prompt additions by feature.
- [ ] Spoken and shown words take the connection's name.
- [ ] Computer actions in one neutral shape; Claude's mapped to it.
- [ ] Settings → Model, day and night, by keyboard and VoiceOver.
- [ ] `sosia-chat --connection <id>`.
- [ ] A pretend connection in the tests: added, chosen, talked to.
- [ ] A test that no provider is named outside its own folder and the coding apps.
- [ ] SPEC §7 and §11, CLAUDE.md's login rule, README, roadmap.

## Hand tests (at the end)

1. After the update, Settings → Model shows the connection, model and effort you had.
2. Talk to Sosia on Claude: nothing has changed.
3. Change the effort on one connection, switch to the other and back: it is remembered.
