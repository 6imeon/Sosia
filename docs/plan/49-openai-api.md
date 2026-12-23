# Plan 49: OpenAI with an API key

**Date:** 2026-12-23
**Status:** planned, after plan 47. Can be built without a key; can't be proved without one
**Based on:** `docs/research/openai-and-any-model.md` §6

## Goal

"OpenAI, with an API key" does what "Claude, with an API key" does.

| On the Claude API today | On OpenAI's |
|---|---|
| Claude's computer actions, in batches | `computer` |
| Web search and reading pages in research | `web_search` |
| Fast mode, twice the price | `service_tier: "fast"`, twice the price |
| The key's own models | `GET /v1/models`, against a table of known ones |
| The key in the Keychain | The same, its own entry |

## Design

| Question | Choice | Why |
|---|---|---|
| The client | One `ResponsesBrain`, with a **profile**: address, how the key is sent, features, model list | Plan 51 gives it other addresses. |
| History | Kept by Sosia, `store: false`, every item sent back as it came | Nothing is left on their servers to look up later. |
| Old screenshots | Never edited out of a running conversation. When it grows too long, Sosia starts a fresh one with the recap | Editing drops the model's reasoning. |
| Computer actions | Turned into Sosia's own, one at a time, each through the gate | SPEC §11. A batch stops at the first that doesn't go through. |
| Moving or holding the owner's pointer | Refused, as with Claude's | — |
| OpenAI's safety checks | The confirm row. Never by voice, never by a setting | — |
| Pictures | Sized to about 1440 × 900 and mapped back | What OpenAI reports works best. |
| `ultrafast` | Left out | Three to six times the price. |
| Unknown events in the stream | Ignored | The list grows. |
| Default model | GPT-6.2 Sol | Their everyday model, half the price of Opus 5.5. |

No new dependency: `URLSession`, as for Claude.

## Checklist

- [ ] Request, stream reader and history, tested with recorded shapes from the API description.
- [ ] Computer actions, key names and scroll sizes mapped to Sosia's.
- [ ] Prompt additions by feature, not by provider (moved here from plan 47).
- [ ] Safety checks through the confirm row.
- [ ] Web search in research; its sources go in the guide.
- [ ] Errors and retries, in plain words.
- [ ] Known models, the key's list, and a typed name.
- [ ] `OpenAIConnection` in the list.
- [ ] The `Brain` tests shared by every brain.
- [ ] Live test with a key (`SOSIA_LIVE=1`), **needs the owner's key and spends their money: ask first**.
- [ ] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Add a key, choose the row, and ask Sosia to do something in an app.
2. Turn on fast mode and ask again.
3. Put in a wrong key: Sosia says what is wrong.
