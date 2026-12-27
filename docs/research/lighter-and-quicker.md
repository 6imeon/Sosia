# Research: lighter and quicker, the whole app

**Date:** 27 December 2026. **Asked for:** "make the app more efficient, faster, snappier … use benchmarks to test new ideas, try get a 20x
faster, simpler, more token efficient, all without degrading quality".

Five reviewers read the app, one area each: tokens, talking, acting, the machine, and simplicity. They used the owner's timing logs (numbers
only) and small benchmarks of their own. No model was called. Gains marked "estimate" have no before and after yet.

## Is 20x there?

No. The model's own start is about 0.9 s of a first word that comes at 1.1 s when no tool runs. Steps, with the waits after them, are 16% of
turn time. These are what can be had:

| What | Now | Can be | Known how |
|---|---|---|---|
| Memory | 1.0–1.17 GB | 0.2–0.35 GB | Estimate; its biggest part measured alone, 988 to 140 MB |
| Tokens read | 110k a round (median) | about half | Estimate, by replaying the log |
| Long freezes | 20–29 s, 13 in 522 turns | none | Seen in the log; the cause is inferred |
| Typing 3,663 characters | 25.8 s | about 0.6 s | Estimate |
| A diagram of about 20 parts | 18 s | 12–13 s | Estimate |
| Last word to sent, on every spoken turn | about 340 ms | about 245 ms | Part measured, part simulated |
| App on disk | 113 MB | 87 MB | Measured |
| A build while working on Sosia | 83 s | about 40 s | Estimate |

## Where the tokens go

Input was 149.8M tokens in 1,120 rounds: 142.1M from the cache, 7.76M new. By cost, new ones are 49%, cached 45%, answers 6%.

| Part | Size |
|---|---|
| The fixed start: 46 tools and the prompt | 34.7k tokens |
| Each turn's start, mostly the window in front | 5.5k (median) |
| A step's result | 5.6k with a picture, 3.3k without |

1. **A reply with several steps gets a whole look after each.** The model only reads them at the end. 216 such rounds added 2.57M tokens.
2. **"Same screen as before" can never be said.** The elements' numbers always go up and the header has the time taken, so no two looks match.
3. **Long talks freeze.** At 306–366k tokens the history is shrunk while the owner waits.
4. **Turns the owner talks over leave their look behind.** 136 of 500.
5. **`doing` is described 46 times and `because` 21**: about 2k tokens. `routine` has a second copy of `do`'s steps: 430.

## Where the time goes

| What | Why |
|---|---|
| Smart Turn, 44–55 ms | One thread. With four, 12–28 ms, and the same answers (two reviewers) |
| The turn's look, 47 ms | Begins after Smart Turn, though it could begin as speech stops |
| The microphone | May come in pieces of 100 ms. Not checked |
| The words after a tool come all at once | 216 of 219 rounds with Claude Code. Cause unknown |
| Typing, 7 ms a character | A 6 ms sleep each |
| A box in a diagram, 0.9 s | 0.5 s is the clipboard being held |
| A sketch by itself, 0.9 s | The same hold, waited for |
| A long scroll, 466 ms | Twice as many events as it needs |

## Where the memory goes

Parakeet's encoder is 960–990 MB: its weights are packed again on the heap at each launch. ONNX Runtime can save them packed, and map the
file. The screen's edge strips keep 29 MB while Sosia sleeps. Idle, Sosia uses no processor.

## Left alone, and why

- **The waits in SPEC §6**, and the time a screen takes to go still (60 and 150 ms): they are the quality.
- **The window in the turn's note.** It saves a look of 1.1–1.4 s.
- **Old looks in the history.** Dropping them each turn breaks the cache, and costs more.
- **The picture with a look.** 250 of 254 clicks were by coordinate.
- **Unloading speech while asleep.** A slower first word, for less than mapping it saves.
- **Splitting the long files.** They hardly repeat themselves: exact copies come to 306 lines of 81,600.
