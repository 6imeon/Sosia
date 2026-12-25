# Plan 83: only my voice

**Date:** 2026-12-25
**Status:** proposed. Not started.
**Goal:** someone else speaks near the Mac, and Sosia takes no notice. The owner speaks, and it hears them alone.
**Based on:** `docs/research/only-my-voice.md`

## Design

| Decision | Choice | Why |
|---|---|---|
| How | Sosia learns the owner's voice once, then compares what it hears | Noise removal keeps other voices; this is what worked when measured |
| Turned on | Settings: "Only my voice", off until the owner turns it on and reads a short passage, about 20 s. On another day it asks for a second | Sosia keeps more on disk only when asked. A voice sounds different on another day: learning twice did better |
| What is kept | 256 numbers for each reading, in one file in Sosia's folder. The reading is never saved. "Forget my voice" deletes the file | It describes a person's body, so it stays on this Mac and is never sent or logged |
| The model | WeSpeaker ResNet34-LM, inside the app: 26 MB more to download | The better of the two on short speech |
| Where | In the `Listener`, before the turn rules | Filtering the words afterwards would still let others interrupt, and hold a turn open |
| How it judges | The method of the research, §5.1, with the changes in §5.6: 1.5 s at a time, every quarter second, cut-off 0.30. Shorter bits of speech are judged by themselves, cut-off 0.25 | Scored on people it was not tuned on. Only the last piece is left to do at the pause |
| Cut first, then recognise | The owner's stretches are joined and recognised on their own | Picking out words afterwards was three times worse |
| Quiet before and after the words | Cut off before recognising: 30 dB below the loud parts, leaving 0.1 s. On for everybody, with or without this switch | Faint hiss round a short command makes Parakeet give back nothing. Commands exactly right: 72% to 98% |
| Turns that come back empty or thin | Under 1.5 words for each second of speech: recognised again in two pieces. On for everybody, with or without this switch | It loses turns today when voices overlap |
| Others alone | No turn, no words. The orb doesn't show hearing | As with call by name |
| Others after the owner | Their part is cut out, at a pause where there is one. The turn ends as if they were silent | Today it waits for them to finish |
| Others over Sosia's voice | They don't interrupt it | |
| Asleep, waiting for its name | Only the owner's voice wakes it | |
| Short words ("yes", "ok") | Counted at 0.25 or above; just below, "Was that you?" | About 7 in 100 of the owner's are missed, and 5 in 100 of other people's get through |
| Stop | "Stop" counts from anyone. Esc twice is unchanged | Stopping by mistake costs little |
| Hold to talk | Everything counts while the key is down | The key says who is talking, and it is the way in with a cold |
| Getting it wrong | A near miss shows "Was that you?". A click takes the words, and can teach that sound of the voice too | A hoarse owner must not be locked out |
| If the model fails | Sosia hears everyone, as today, and says so once | Better than hearing nobody |
| Two people at the same moment | Not solved. Settings offers a button to the Mac's own Mic Mode panel, where Voice Isolation helps a little | No open model was good enough to ship |
| Safety | It is a filter, not a lock: a recording may pass. No approval changes. Voice still approves nothing that can't be undone | SPEC §11 |
| Dependencies | None new. One model file, more than two years old, pinned by hash | |

**Off, only the cut edges and the second try at thin turns are new.** The ported settings of SPEC §6.1 stay exactly as they are. Both
change what Parakeet is handed, so SPEC §6 gets a line saying so.

## Checklist

- [ ] First, and on its own: cut the quiet edges, and the second try at turns that come back empty or thin. Repeat the 240 short commands
  through Sosia's recogniser
- [ ] The model in `manifest.json`, fetched by `scripts/fetch-models.sh`, credited in the README
- [ ] `KaldiFeatures`: the 80 features, tested against a reference
- [ ] `VoicePrint`: a stretch of sound to 256 numbers, tested against the reference; its time measured
- [ ] `Listener`: judge while speaking; drop others; cut them out of a turn; end the turn on time; no interruptions
- [ ] Short words, "stop", hold to talk, and the model failing
- [ ] Asleep: the name in the owner's voice only
- [ ] Learning the voice: the passage, a check that there was enough clear speech, the file, "Forget my voice"
- [ ] Settings: the switch and the Mic Mode button, counting at once without a restart
- [ ] "Was that you?"
- [ ] Tests with made-up models for every row above, and with real ones on public voices
- [ ] Repeat the research's table (§5.2) through the real `Listener`, hearing it live: within 1 point of the owner alone with somebody else
  before, after or between, and nobody else's talk taken as a request
- [ ] Measure the delay added at the end of a turn: under 50 ms
- [ ] The owner tries it: alone, with someone else in the room, with the television, and with a quiet voice. Set the limits from that
- [ ] Review (`sosia-code-review`) and fix
