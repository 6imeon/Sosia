# Plan 84: show me the front door

**Date:** 2026-12-25
**Goal:** "Show me the camera at the front door", and the live picture is there on a card.
**Based on:** `docs/research/cameras.md`; plan 82 (the home) and plan 57 (cards).

## Design

| Decision | Choice | Why |
|---|---|---|
| Which cameras | Any in the owner's Home Assistant: Ring, and the others it knows | Nothing to sign in to in Sosia |
| How it is asked for | The `home` tool: `show` with a name or a room, `hide` to take it away | Names are chosen as for lamps |
| Live | WebRTC in a small WebKit view, set up over the line that is already open | Ring has no other way; no new package |
| Not live | A camera without WebRTC shows a still, a new one every 2 seconds, and says so | |
| When live fails | The card says why, with "Show again". Never a still in its place | Ring's still is from the last recording: it would look like now |
| Who sees it | The owner. The picture isn't sent to the model, saved or logged, and Sosia's own pictures of the screen leave the card out. Another app that shares the screen may show it: newer macOS doesn't always keep windows out | The model is told it can't see it, so it doesn't make things up |
| Sound | None. The owner chose to leave it for now | Sosia would hear the street as the owner's voice. If it comes: off at first, and no requests taken while it is on unless the talk key is held |
| The card | Wider than others (480 points). It can be dragged. The picture keeps its shape, up to 440 points high | A doorbell's is square or tall |
| How long | Until closed, "close the camera", or Stop: Esc twice works while Sosia sleeps too. Ten minutes at most, then "Show again" | The owner may walk off, and some screens never sleep |
| Battery | It ends when the screen locks or the Mac sleeps, or the line to the home drops. Nothing starts behind a locked screen. Then "Show again" | Nobody is looking |
| A picture that stands still | With nothing coming it ends within about 8 seconds, though the line is up. Sosia looks, not the page: WebKit slows the clocks of a page that isn't in view | It must not pass for live |
| Several | One card each | |
| Two of one camera | "Live view" is chosen over "Last recording" unless that is named, also when the live one is out of reach: then Sosia says so | An old picture must not pass for now |
| Left out | A camera under Settings → Left out isn't shown or named; one already showing ends | |
| What is kept of a camera | Its name, room, state, whether it can stream, and the short-lived mark for its still. Ring's address of the last video is dropped as it arrives | It opens the video for whoever has it |
| Orders to a camera | None: Sosia can't turn one off | |
| Dependencies | None: `WebKit` | |

**The live check** is the owner's own home, asked through their own Sosia. A pretend camera in the test home was tried first: the
real line, player and card gave a live picture at the first go, in 5.6 s. But its library opens ports that others on the network
can reach, and the Mac's firewall asked the owner about it. It is gone. The player is tested against a second WebKit view that
plays the camera.

## Checklist

- [x] Cameras among the things of the home; what isn't needed of them dropped
- [x] The line: ways, set-up, offer, candidates, hanging up, a still
- [x] The player
- [x] The card, its picture and its buttons
- [x] `show` and `hide`; the prompt; what the model is told
- [x] It ends at a lock, sleep, Stop, × and a dropped line
- [x] Tests, and the player seen to play against another WebKit view
- [x] SPEC, README, roadmap
- [x] Review and fixes
- [x] The owner tries it with a Ring camera: "seems to work fine", 25 December 2026

## Code review — 25 December 2026, uncommitted work on 2e5ffdf

Three reviewers: Correctness 8 findings, Spec 9, Standards 9; several were the same.

### Fixes

- [x] [Correctness] A live picture had no end when the owner walked off — ten minutes, then "Show again"
- [x] [Correctness] Asleep, Esc twice didn't end it — the stop keys stay on while a camera's card is up
- [x] [Correctness, Spec] `hide` looked among all cameras, not those showing — it looks at the cards
- [x] [Correctness] One asked for behind a locked screen never ended — it doesn't start
- [x] [Correctness, Spec] Leaving a camera out didn't end its card — checked every second
- [x] [Correctness] A frozen picture kept its "Live" mark — it ends when nothing comes
- [x] [Correctness, Standards] A show that failed was recorded as done — only those shown are
- [x] [Spec] With the live view out of reach, the last recording took its place — it says it can't reach it
- [x] [Spec] Stills stayed about 10 s after the line dropped — two misses end them
- [x] [Spec] "Only you see it", and "never an address", said too much — reworded
- [x] [Standards] Checklist not ticked; a comment over the wrong test; the connected check written three times; an unnamed
  feature mark; a state that couldn't be; no words for `hide`
- [x] Found by a test: one camera out of reach stopped "show me all the cameras"

### Not fixing

- [Correctness] Hanging up as the Mac falls asleep may be too late — Home Assistant drops the dead line by itself
- [Spec] `when` can wait for a camera's state — harmless, and it comes with every kind of thing
- [Standards] A small type for `id, turn, camera`; an enum for the tool's actions; the empty case in `WidgetHost.clicked` —
  each is used in one or two places, and the tools all spell their actions this way
