# Plan 51: Add another model

**Date:** 2026-12-23
**Status:** built. No live test: there is no provider's key, and neither Ollama nor LM Studio is on this Mac
**Based on:** `docs/research/openai-and-any-model.md` §8

## Goal

"Add another model" in Settings takes a provider from a short list, or an address, and the new row works like the others.

## Design

| Question | Choice | Why |
|---|---|---|
| How | Plan 49's client with another profile | Six of the seven providers looked at speak the same format. |
| Offered by name | OpenRouter, xAI, Mistral, DeepSeek, Gemini, Ollama, LM Studio | The address is filled in. |
| Anything else | An address, a key if it needs one, and a model name | — |
| Gemini and older servers | A small adapter for Chat Completions | They have no other. |
| Before a row can be chosen | A test: call a tool, and say the colour of a picture | Sosia is no use with a model that can't. The row says which part failed. |
| Addresses | `https` only, but plain `http` for this Mac itself | A key and pictures of the screen go there. |
| Before adding | "Pictures of your screen will go to <address>" | The owner should know. On this Mac: "Everything stays on this Mac". |
| Features | Computer actions, web search and fast mode off unless the profile has them | Sosia's own tools do the work. |
| Research with no web search | Uses another ready connection that has it, and says which; if there is none, says so | Most don't have it. |
| Removing | The row goes, and its key from the Keychain | — |

## Changes while building

| Planned | Built | Why |
|---|---|---|
| Plan 49's client for six providers, and an adapter for the rest | One format for all of them: Chat Completions | All seven take it. Two formats would need a choice the owner can't make, and twice the cases to test. |
| Pictures after the results | After them, or inside them | Some servers take no user's message after a result. The check tries both and keeps the one that works. |
| "Everything stays on this Mac" | "…go to the program at localhost:11434, on this Mac" | Sosia can't promise what another program does. Ollama also lists models that run on its maker's servers: for those, it says so. |
| — | Choosing another model on an added row marks it "Not checked yet", with a Check button | The check was of the first model. |
| — | An effort is sent only to a model whose list says it takes one | An unknown field can fail the request. |
| — | A field that finds a model as you type | OpenRouter lists hundreds. |
| The profile turns features on | None of the added models has fast mode, computer actions or web search | No format-wide way to ask for them. |

A built app may already use plain `http` to this Mac: tried on 2026-12-23 with a small app and Sosia's `Info.plist`.

## Checklist

- [x] Profiles, saved with the settings; keys only in the Keychain.
- [x] The Chat Completions adapter: streamed calls in parts or whole, pictures after results, unknown fields kept.
- [x] Model lists for each provider, and a typed name.
- [x] The test before a row can be chosen.
- [x] The add and remove screens.
- [x] Research borrowing a connection.
- [x] The turn loop's tests cover every format, since it is shared (plan 49); the new format has its own beside them.
- [x] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Add OpenRouter with a key, pick a model, and ask Sosia what is on the screen.
2. Add a model running in Ollama, with the Wi-Fi off.
3. Add an address that isn't a model: the row says what went wrong.
4. With an added model chosen, ask Sosia to research an app: it says which connection reads for it.
5. Change an added row's model to one that can't see pictures, and press Check.
6. Remove the row. Its key is gone from Keychain Access.

## Code review — 2026-12-23, against `497de97`

### Fixes

- [x] [Correctness, Spec] A model that can't see passed the check by luck 44% of the time, or by listing every colour. The
  picture now has three stripes out of five colours, and the answer must name those three in order and no other.
- [x] [Correctness] With pictures in the results, the owner's words went in there too, where screen text could pass for
  them. They are now a message of their own, and several are sent together.
- [x] [Correctness] A removed model kept getting words and pictures until sleep. It now gets nothing more, at once.
- [x] [Correctness] A check that ended late took over from a choice made meanwhile, and closing the window didn't stop it.
- [x] [Correctness] One saved model that couldn't be read lost all of them.
- [x] [Correctness] A busy server that named the key was taken for a refused key.
- [x] [Correctness] Calls that share a place and have no id are told apart; a huge number no longer crashes Sosia; blank
  lines no longer count as speech; a closing thinking mark is never spoken.
- [x] [Correctness] A server that refuses the model's reasoning when it goes back is asked again without it.
- [x] [Correctness, Spec] A model on this Mac has 300 s to load and answer, not 120. A timeout is called one.
- [x] [Spec] A server that refuses the tool or the picture is said to have done so. A failed check stays on the row.
- [x] [Spec] An added row's key can be replaced.
- [x] [Correctness, Spec] The research card says which connection was borrowed, whoever asked. Settings says so before a
  model is added.
- [x] [Spec] SPEC §11, the README and the roadmap were out of date about where words go and what is built.
- [x] [Standards] Only a short name from a server's error is logged. Clearer names and comments, one way to label a key,
  no width that depends on a label.

### Not fixing

- A model whose template opens its thinking for it, and whose server doesn't take it out, has its thinking spoken. It
  can't be told from words until the closing mark comes.
- A model that failed its check, or wasn't checked, can still be used on a row that is already there. The row says so, and
  the choice is the owner's.
- A model on an address added without a key can't be given one later: remove it and add it again.
- When a reply comes in parts, only its words go back, not its thinking.
- "Is this connection ready?" is worked out in three places: each asks something slightly different.
