# Plan 51: Add another model

**Date:** 2026-12-23
**Status:** planned, after plan 49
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

## Checklist

- [ ] Profiles, saved with the settings; keys only in the Keychain.
- [ ] The Chat Completions adapter: streamed calls in parts or whole, pictures after results, unknown fields kept.
- [ ] Model lists for each provider, and a typed name.
- [ ] The test before a row can be chosen.
- [ ] The add and remove screens.
- [ ] Research borrowing a connection.
- [ ] The `Brain` tests shared by every brain, on both formats.
- [ ] README, SPEC §7, roadmap.

## Hand tests (at the end)

1. Add OpenRouter with a key, pick a model, and ask Sosia what is on the screen.
2. Add a model running in Ollama, with the Wi-Fi off.
3. Add an address that isn't a model: the row says what went wrong.
