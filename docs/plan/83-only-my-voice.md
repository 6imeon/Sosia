# Plan 83: only my voice

**Date:** 2026-12-25
**Status:** built; the owner still to try it. Not committed.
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
| Quiet before and after the words | Cut off before recognising: 30 dB below the loud parts, leaving 0.1 s before and 0.3 s after. On for everybody, with or without this switch | Faint hiss round a short command makes Parakeet give back nothing. Commands exactly right in Sosia's code: 176 to 237 of 240 |
| Turns that come back empty or thin | Under 1.5 words for each second of speech: recognised again in two pieces. On for everybody, with or without this switch | It loses turns today when voices overlap |
| Letting go of the owner | Once it is the owner, it stays so until below 0.10 | Somebody talking over them pulls the score under 0.30 for a moment, and their words were lost |
| Others alone | No turn, no words. The orb doesn't show hearing | As with call by name |
| Others after the owner | Their part is cut out, at a pause where there is one. The turn ends as if they were silent | Today it waits for them to finish |
| Others over Sosia's voice | They don't interrupt it | |
| Asleep, waiting for its name | Only the owner's voice wakes it | |
| Short words ("yes", "ok") | Counted at 0.25 or above; just below, "Was that you?" | About 7 in 100 of the owner's are missed, and 5 in 100 of other people's get through |
| Stop | A plain "stop" or "cancel", up to 2 s long, counts from anyone while Sosia is working or speaking; over its voice it takes two words, as SPEC §6.1. It only stops: it is no turn. Not "wait" or "one second", which people say to each other. Esc twice is unchanged | Stopping by mistake costs little |
| Hold to talk | Everything counts while the key is down | The key says who is talking, and it is the way in with a cold |
| Getting it wrong | A near miss shows "Was that you?". A click takes the words. It doesn't teach the voice: a word or two adds nothing useful, and "Read again" does it properly. Nothing is asked while Sosia sleeps | A hoarse owner must not be locked out |
| If the model fails | Sosia hears everyone, as today, and says so once | Better than hearing nobody |
| Two people at the same moment | Not solved: no better than today, and a little worse when the other is loud (research §5.7). Settings offers a button to the Mac's own Mic Mode panel, where Voice Isolation helps a little | No open model was good enough to ship |
| Safety | It is a filter, not a lock: a recording may pass. No approval changes. Voice still approves nothing that can't be undone | SPEC §11 |
| Dependencies | None new. One model file, WeSpeaker `voxceleb_resnet34_LM.onnx` of 2024-05-06, pinned by hash | |

**Off, only the cut edges and the second try at thin turns are new.** The ported settings of SPEC §6.1 stay exactly as they are. Both
change what Parakeet is handed, so SPEC §6 gets a line saying so.

## Checklist

- [x] First, and on its own: cut the quiet edges, and the second try at turns that come back empty or thin. Repeat the 240 short commands
  through Sosia's recogniser
- [x] The model in `manifest.json`, fetched by `scripts/fetch-models.sh`, credited in the README
- [x] `KaldiFeatures`: the 80 features, tested against a reference
- [x] `VoicePrint`: a stretch of sound to 256 numbers, tested against the reference; its time measured
- [x] `Listener`: judge while speaking; drop others; cut them out of a turn; end the turn on time; no interruptions
- [x] Short words, "stop", hold to talk, and the model failing
- [x] Asleep: the name in the owner's voice only
- [x] Learning the voice: the passage, a check that there was enough clear speech, the file, "Forget my voice"
- [x] Settings: the switch and the Mic Mode button, counting at once without a restart
- [x] "Was that you?"
- [x] Tests with made-up models for every row above, and with real ones on public voices
- [x] Repeat the research's table (§5.2) through the real `Listener`, hearing it live: within 1 point of the owner alone with somebody else
  before, after or between, and nobody else's talk taken as a request. **Nearly:** 8.6% against 7.3% alone, 1.3 points; 1 in 66 of other people's talk got through
- [x] Measure the delay added at the end of a turn: under 50 ms. About 30 ms; 160 ms for one voice whose words needed the second try
- [x] The owner tries it: alone, with someone else in the room, with the television, and with a quiet voice. Set the limits from that
  Tried 25 December 2026: "seems to work too". The limits stay as they are.
- [x] Review (`sosia-code-review`) and fix

## Found while building

- The reading is learned from what Silero calls speech. By loudness alone, the steady hiss of an empty room counted as a voice.
- A reading with two people in it is refused below 0.65, not the 0.5 first guessed (research §5.7).
- Two of the ported listener tests now use another clip. Theirs, "Can you draft a reply to", loses its "to" as soon as the sound round it
  changes, and is then a whole sentence. The rules they test are unchanged, but that sentence broken off there
  may now end the turn early, for everybody. Over 124 real broken-off sentences it happens as often as before (64 against 62).
- No more than four readings are kept, and one that isn't at all like the others is refused: two by one person scored 0.63 or more, and
  no two of 66 people more than 0.51.
- A second day is asked for in Settings, where the owner reads; nothing pops up for it.

## Code review: 2026-12-25, against 2e5ffdf

### Fixes

- [x] [Correctness] A quiet spell of 30 s put Sosia to sleep and ended a reading. It doesn't count while the owner reads.
- [x] [Correctness] The owner's quick "stop it" over Sosia's voice was dropped when their voice took a moment to know. That time counts now;
  tested at nine lengths against the switch being off.
- [x] [Correctness] "Was that you?" could be clicked as it appeared, or its words change under the click. It takes a click after 0.4 s, as a confirm
  does, and only for the words on the card.
- [x] [Correctness] "One second" on the phone would have stopped a task, and a stranger's stop lifted the pause the owner made with the mouse.
- [x] [Correctness] Somebody else's stop now also stops task news being said.
- [x] [Correctness] Closing Settings always ends a reading. A reading started straight after a cancelled one isn't heard as talk.
- [x] [Correctness] The question and a notice no longer wipe each other. A voice file that can't be read is said, not passed over.
- [x] [Correctness] Pressing hold-to-talk in the middle of a turn no longer brings back what others said before it.
- [x] [Spec] The owner's fragment that Parakeet makes nothing of waits for the rest, as with the switch off.
- [x] [Spec] Tests added: two real voices through the real models, letting go, a stop over Sosia's voice, and asleep.
- [x] [Spec] SPEC §11 says what the feature does and keeps. README and Settings no longer promise more than was measured.
- [x] [Spec] Two readings on one day still ask for another day.
- [x] [Standards] The model's date, the listener's header, the release check for the new model, names that read two ways, repeated code.

### Not fixing

- `KaldiFeatures` trims its filters as the ported `MelFilterbank` does: the filters differ, and the ported file stays as Spark's.
- The live test needs public recordings that no script fetches: it is a tool for measuring, and the two-voice test covers it from day to day.
