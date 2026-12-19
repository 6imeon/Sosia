# Seeing the screen in time, and playing games

**Date:** 2026-12-19
**Asked by:** the owner, 19 December 2026: "if I get it to ask Claude to create a game and then ask it to play it,
it's not able to, as it doesn't see the screen in time. Investigate how Skydive does it or how others do it. We
need it to be able to play the game."

## 1. What happens now

A game made by Claude is usually one HTML file open in a browser: 2048, snake, tic-tac-toe. To play, the model
presses a key (`key`), and Sosia answers with a line, a fresh accessibility snapshot and, when the snapshot is
thin, a screenshot.

Reading the code (`SosiaToolHost.perform`, `ScreenCapture.frame(of:)`):

| Step | What it does | Problem |
|---|---|---|
| 1 | The key is sent as a synthetic event. | — |
| 2 | Sosia sleeps a fixed 150 ms. | 2048 needs about 300 ms to settle (§3.1). |
| 3 | The snapshot is read. If fewer than 5 controls can be acted on, a frame is added. | A game page with a few links and buttons counts as "not thin", so **no frame is attached at all**. |
| 4 | The frame comes from the stream, which runs at **3 frames a second**, and any frame up to **1.5 s** old is trusted. | The frame is often from **before the key press**. The model sees the old board and plays blind. |
| 5 | The encoded frame is stamped `takenAt: .now` when it is encoded, not when it was captured. | Its age can't be checked. |

So the model either sees no picture, or an out-of-date one. This is a bug, not a limit of the model.

## 2. How Skydive does it

Sources: OpenAI's announcement (openai.com/index/meet-skydive), the help article
(help.openai.com/en/articles/20001745), MacStories and TechCrunch coverage of the 14 December 2026 launch.

- The model reads a **live video feed** of the desktop, not screenshots, and sees the screen while an action runs.
  The frame rate is not published. One unverified blind test put it at about 3–5 fps.
- In the launch video it opened 2048 in Chrome. It first made the moves the presenter called out, then played on
  its own, and sped up when asked to go faster.
- How many moves it plans at once is not documented.

We can't copy continuous perception: our model sees the screen once per step, and a step takes 1–3 s. The speed
has to come from seeing the **right** frame each time and doing **more per step**.

## 3. How others do it

### 3.1 Waiting for the screen to settle

| Harness | How it waits after an action |
|---|---|
| Anthropic computer-use reference (`computer-use-demo/tools/computer.py`) | fixed 2 s, then a screenshot |
| Anthropic computer-use docs | `click_and_wait(wait_time=0.5)`, a `wait` action, and batch actions with one screenshot after the last |
| OpenAI CUA guides | fixed sleep, about 1–2 s |
| Gemini computer-use samples | page load state, then 1 s |
| browser-use (older versions) | at least 0.5 s, network idle 1 s, at most 5 s |
| Microsoft UFO | 1 s between steps |
| Testing tools (TestDriver, Silk Test) | wait for the screen to change, then until frames stop changing, with a timeout |

None of the agent harnesses checks pixels. They all wait a fixed time, which is either too slow or, as for us, too
short. Testing tools wait for frames to stop changing, which is both quick and right.

**2048's timing** (its original CSS): tiles slide in 100 ms. New and merged tiles appear after a 100 ms delay over
200 ms. The board is still about **300 ms** after the key.

### 3.2 Game-playing harnesses

| Harness | What the model sees | Moves per call | Result |
|---|---|---|---|
| Claude Plays Pokémon (latent.space write-up) | 2 screenshots after a button sequence, plus state read from game memory | a sequence | Text state stopped Claude inventing places |
| Gemini Plays Pokémon | screenshot with grid, game memory as text, a map | a sequence | — |
| lmgame-Bench, 2048 (arXiv 2505.15146) | the board as a text table | 1 | Screenshot-only play is "close to random"; text plus memory raised Claude 3.5 Sonnet from 57.8 to 108.2 |
| BALROG (arXiv 2411.13543) | text or images | 1 | Models do **worse** with images than with text |
| VideoGameBench (arXiv 2505.18134) | 5 frames, 0.1 s apart | 1 | Real-time games fail: the game moves on while the model thinks |
| Merge and Conquer, 2048 (arXiv 2510.20205) | text board | 1, or a model-written evaluation function | Move by move topped out at 512. A Claude-written evaluation function driving a search reached 1024 in 28% of games |

What the evidence says:

1. **Text state beats pixels.** Every harness that plays well reads the game's state as text.
2. **Several moves per model call.** Anthropic's batch actions, the Pokémon button sequences and OSWorld-Human
   (arXiv 2506.16042: model calls are 75–94% of task time; grouping steps halved them) all point the same way.
3. **Real-time games are out of reach** at 1–3 s a step. Turn-based games (2048, tic-tac-toe, chess, Wordle,
   Minesweeper, Sudoku) are fine.
4. **The best 2048 play** comes from the model writing a small policy that runs locally. That is a larger,
   separate feature (§5).

### 3.3 Reading a browser game's state

| Route | Needs | Verdict |
|---|---|---|
| The accessibility tree | Nothing new. Safari exposes web content. Sosia's `TreeEnabler` already turns Chrome's tree on. | **Use it.** 2048's tiles are `div`s with the number as text, so they appear as static text with frames. Sosia's snapshot already keeps static text. |
| JavaScript through AppleScript | Safari: Develop › "Allow JavaScript from Apple Events". Chrome: View › Developer › the same. Plus Automation permission. | **No.** The switch is browser-wide, so any app with Automation access could run script in the owner's signed-in tabs. |
| A local JavaScript sandbox running a model-written policy | `JavaScriptCore` with no network or files | Later (§5). |

### 3.4 Pictures

- Claude counts an image as about ⌈w/28⌉ × ⌈h/28⌉ tokens: 1280×800 is about 1,330 tokens.
  (platform.claude.com/docs/en/build-with-claude/vision)
- Anthropic's computer-use guidance suggests 1280×800 to 1366×768 and keeping only the last few screenshots.
  Sosia already sends frames at model size (long edge up to 1,568).
- Several frames in one result are fine for "did the animation finish?". They don't make real-time games
  playable.

## 4. What Sosia should do

### 4.1 Never send an out-of-date frame (the bug)

- Stamp each streamed frame with the time it **arrived**, not the time it was encoded.
- After an action, accept only a frame that arrived **after** the action.
- Wait until the screen **settles**. ScreenCaptureKit sends a complete frame only when something changed, and
  "idle" frames otherwise. So "no complete frame for a quiet period" means the screen is still. Wait for the first
  change after the action, then for a quiet gap.
  - If nothing changes within a short wait, the action changed nothing visible. Use the newest frame.
  - Cap the wait. A video or a blinking caret never settles fully. A caret blinks about every 0.5 s, so a quiet gap
    of 150 ms still fits between blinks.
- Raise the stream from 3 to **15 frames a second** while Sosia is awake. ScreenCaptureKit sends nothing when
  nothing changes, so a still screen costs nothing more. JPEG encoding happens only when a frame is sent.

| Setting | Value | Why |
|---|---|---|
| Stream rate | 15 fps (66 ms) | Settling to within a frame or two |
| Minimum wait after an event | 60 ms | The app must see the event before it can draw |
| Wait for the first change | 250 ms | A key a game ignores (a move into a wall) changes nothing |
| Quiet gap | 150 ms | Longer than 2048's steps, shorter than a caret blink |
| Cap | 1,500 ms | Then use the newest frame and say "the screen was still changing" |

### 4.2 Always show a picture after a key or a click that wasn't on a control

After a `key`, a `click` at a point, or `scroll`, the model needs to see what happened. The accessibility tree
can't show a canvas or the result of a game move. Attach the settled frame after any step made with synthetic
events, not only when the snapshot is thin. This costs about 1,300 tokens per step, which is worth it: a wrong move
costs more.

### 4.3 Several moves in one step

`key` gets a `sequence` of up to 20 keys:

- they are pressed in order with a short gap (§4.4);
- each is checked by Safety like a single key;
- the user's own input or Stop ends the sequence at once;
- one settled frame comes back at the end.

The prompt tells the model: for a game, look, then send several moves (for 2048 four to eight) in one `key` call,
look at the result, and plan again.

### 4.4 The gap between moves

A game must see one key before the next. 2048 accepts a new move once the slide starts. A gap of 120 ms is safe at
steady pace. Plan 18 (pace) shortens it.

### 4.5 Tell the model what it can and can't play

The prompt says: turn-based games, yes. Games that need reflexes (snake, Flappy Bird), say plainly that Sosia
can't react fast enough. If the user asks Claude to make a game for Sosia to play, the game should wait for each
move. A game with its state as text also helps. That is advice for the user, not something Sosia does to the game.

## 5. Later, not now

- **A local policy.** The model writes a small JavaScript evaluation function. Sosia runs it in a sandboxed
  `JSContext`, reads the board from the accessibility tree, and presses arrow keys at native speed, with Stop and
  the user's input still in charge. This gives the best 2048 play in the research (§3.2), but it is a new kind of
  power: code written by the model running in a loop. It needs its own safety design.
- **JavaScript through AppleScript.** Not worth the browser-wide risk (§3.3).
