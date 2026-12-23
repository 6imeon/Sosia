# Plan 49: OpenAI with an API key

**Date:** 2026-12-23
**Status:** built, 2026-12-23. **Not tried with a real key:** the owner has none
**Based on:** `docs/research/openai-and-any-model.md` §6

## Goal

"OpenAI, with an API key" does what "Claude, with an API key" does.

| On the Claude API today | On OpenAI's |
|---|---|
| Claude's computer actions, in batches | Sosia's own tools (changed, see below) |
| Web search and reading pages in research | `web_search` |
| Fast mode, twice the price | `service_tier: "fast"`, twice the price |
| The key's own models | `GET /v1/models`, judged by name |
| The key in the Keychain | The same, its own entry |

## Design

| Question | Choice | Why |
|---|---|---|
| The client (changed, see below) | One `ResponsesBrain`, with a **profile**: address, how the key is sent, features, model list | Plan 51 gives it other addresses. |
| History | Kept by Sosia, `store: false`, every item sent back as it came | Nothing is left on their servers to look up later. |
| Old screenshots | Never edited out of a running conversation. When it grows too long, Sosia starts a fresh one with the recap | Editing drops the model's reasoning. |
| Computer actions (changed, see below) | Turned into Sosia's own, one at a time, each through the gate | SPEC §11. A batch stops at the first that doesn't go through. |
| Moving or holding the owner's pointer | Refused, as with Claude's | — |
| OpenAI's safety checks (changed, see below) | The confirm row. Never by voice, never by a setting | — |
| Pictures | Sized to about 1440 × 900 and mapped back | What OpenAI reports works best. |
| `ultrafast` | Left out | Three to six times the price. |
| Unknown events in the stream | Ignored | The list grows. |
| Default model | GPT-6.2 Sol | Their everyday model, half the price of Opus 5.5. |

### Changes while building

| Planned | Built | Why |
|---|---|---|
| OpenAI's `computer` tool, turned into Sosia's actions | Sosia's own screenshot, click, type, key and scroll tools | A `computer` call can be answered only with a picture, so "you declined that" would need a message of its own. Its actions don't say that an idea came from the screen, which the safety rules use. GPT-6 Luna hit 10 of 10 targets with Sosia's tools (plan 48). |
| Safety checks through the confirm row | None | They come only with the `computer` tool. |
| Prompt additions by feature | None needed | The additions explain a maker's own computer and web tools. Without those, the shared prompts are enough, as in plan 48. |
| A table of known models | Judged by name: every GPT from 5.4 on, but not dated copies, or ones for sound, pictures, code, chat, one trade (cyber, healthcare), or slow answers (pro) | A new model shows without an update to Sosia. |
| A typed model name | Moved to plan 51 | Every model that fits is listed. |
| One `ResponsesBrain`, with a profile | One turn loop for every API, `APIBrain`. Each maker adds an `APIFormat`: its request, its reply and its errors | Stopping, steering, batches and retries were already right for Claude. Plan 51 adds a format, not a brain. |
| Pictures sized to about 1440 × 900 | Sosia's usual size, 1,456 × 910 or near | Every model in OpenAI's table of sizes keeps it, so its pixels are Sosia's coordinates. GPT-6.2 Sol and 6.3 Astra aren't in the table yet: the live test must check their aim. |
| — | A part the API refuses by name (fast mode, effort) is left out from then on | The list of models doesn't say which take them. |
| — | Claude's connection too now obeys `x-should-retry` and `retry-after-ms`, and follows no redirect | It shares the transport. |

No new dependency: `URLSession`, as for Claude.

### What was checked without a key

- Sosia's requests, with a picture, thinking, tool calls and their answers, are valid by OpenAI's published API description.
- The address and the shape of its errors: asked with a made-up key, it answered `401`, `invalid_api_key`.
- Everything else is tested against a pretend server. **How well a model does, how fast, and what it costs are unknown.**

## Checklist

- [x] Request, stream reader and history, tested with recorded shapes from the API description.
- [x] ~~Computer actions, key names and scroll sizes mapped to Sosia's.~~ Sosia's own tools instead.
- [x] ~~Prompt additions by feature, not by provider (moved here from plan 47).~~ None needed.
- [x] ~~Safety checks through the confirm row.~~ They come only with the `computer` tool.
- [x] Web search in research; its sources go in the guide.
- [x] Errors and retries, in plain words.
- [x] The key's list, judged by name. (A typed name: plan 51.)
- [x] `OpenAIConnection` in the list.
- [x] Claude's API tests pass on the shared turn loop, and OpenAI's format has its own.
- [ ] Live test with a key (`SOSIA_LIVE_OPENAI_KEY`), **written, not run: needs the owner's key and spends their money: ask first**.
- [x] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Add a key, choose the row, and ask Sosia to do something in an app.
2. Turn on fast mode and ask again.
3. Put in a wrong key: Sosia says what is wrong.
4. Ask it to click small buttons with GPT-6.2 Sol, and see that it aims well.

## Code review — 2026-12-23, against 5211d97

### Fixes

- [x] [Correctness, Spec] What OpenAI blocked stayed in the conversation, so it could block every later turn. The next
  turn now starts another conversation, with the recap. The same for a request OpenAI can't take.
- [x] [Spec] `invalid_prompt` was called a refusal. It can be a plain fault, so Sosia now says OpenAI couldn't take it.
- [x] [Spec] With fast mode off, the tier was left out, and an OpenAI project can make that the dearer one. Sosia now
  sends `default`.
- [x] [Correctness] One refused effort stopped every effort for that model. Now only that value is left out.
- [x] [Correctness, Spec] A reply that ran out of room while thinking ended in silence. Sosia says so, for Claude too,
  and OpenAI's limit is 32,000 tokens.
- [x] [Correctness] Thinking with nothing after it is never kept, and words said from an unfinished message are.
- [x] [Correctness] A redirect could have taken the key and the screen to another address. None is followed.
- [x] [Spec] Models for one trade (cyber, healthcare) are left out. Cache writes are logged.
- [x] [Standards] Clearer names (`MessagesWords`, `APIGet`, `FakeAPI`), limits in one place, no unused type, comments
  that name their research, and a test that checks the type of brain again.
- [x] [Standards, Spec] README, SPEC, the research and plan 47 say what was built.

### Not fixing

- A refused fast tier is remembered until Sosia quits, even with a new key. Rare, and a restart clears it.
- Sources reach the guide only if the model writes them there. The research prompt tells it to, as for Claude.
- After a conversation gets too long, the owner has to say the last thing again, and old pictures are never dropped.
  The same as for Claude; sleep starts a fresh one.
- `ResponseReader.Response` is close to `APIReply`, and both readers join words with a space. Each follows its own
  maker's events, and Claude's is well tested as it is.
