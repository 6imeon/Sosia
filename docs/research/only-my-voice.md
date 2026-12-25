# Research: hearing only the owner

**Date:** 2026-12-25
**Status:** done, with measurements on this Mac. Plan 83 builds on it. Built since, in plan 83; §5.7 has the results in Sosia's own code.
**Question:** when someone else speaks near the Mac, Sosia hears them too. How does it hear only its owner?

## Summary

- **Sosia can't tell people apart today.** It removes its own echo and steady noise. After that, any voice that is loud and
  clear enough is the owner's.
- **Cleaning the sound better won't fix it.** Noise removal keeps voices, and the other person is a voice. Apple's own sound
  isolation left most of their words in.
- **Recognising the owner's voice does.** A 26 MB model on this Mac gives a voice a fingerprint. On 33 people the settings had never
  met, wrong words with somebody else speaking fell from 79.8% to 6.1%. The owner alone scores 5.9% on the same recordings, so
  nearly all of what is left is the recogniser's own mistakes (§5, §5.6).
- **Somebody else talking alone** was taken as a request 64 times in 66. With the method: 1 in 66.
- **A fault in today's app turned up:** the recogniser sometimes gives back nothing, and the turn is lost. It happens when voices
  overlap, and with short commands that have faint hiss round them. Cutting off the quiet edges and trying again fixes most of it.
- **Two people at exactly the same moment stays partly unsolved.** The owner is still recognised, but some words are lost.
- **Very short words are less certain.** About 7 in 100 of the owner's own are missed, and 5 in 100 of other people's get through (§5.6).

## 1. What is in place

| Step | Where | Does it tell people apart? |
|---|---|---|
| Echo removal, noise removal and levelling by Apple's voice processing | `AudioEngine.configure` | No. Levelling may even raise a distant voice |
| The same, asleep and waiting for its name | `listen` mode: the plain microphone | No processing at all |
| Is it speech? Silero, 0.7 or more (0.85 while Sosia speaks) | `Listener.step` | No. Any voice is speech |
| Is it loud enough? About −50 LUFS | `Listener.step` | Hardly. Speech across a room passes |
| Has the turn ended? Smart Turn, then up to 3 s of silence | `Listener.speechStopped` | No |
| Words, from the whole turn at once | `Listener.wordsOf` | No |
| Answer only to its name (plan 35), if turned on | `Conversation` | No. It checks words, not voices |
| Hold to talk (plan 69) | `Listener.hold` | No. It takes everything while the key is down |

What follows from that:

1. Somebody talking **on their own** becomes a request.
2. Somebody talking **just after the owner** is added to the owner's words.
3. While they talk there is no silence, so **the owner's turn doesn't end**. Sosia seems slow.
4. Two words from anybody **interrupt Sosia** while it speaks.
5. With its name turned on, anybody who says the name is obeyed. Once the owner has said it, others' words in that turn count too.

## 2. How others do it

| Way | Who | How it works | For Sosia |
|---|---|---|---|
| A known voice | Google's Voice Match, Alexa's voice profile, Siri | The owner reads a few phrases. Later speech is compared | The right idea. Google's and Alexa's mostly use it for personal answers, not to shut others out |
| Speech detection for one person | Google's Personal VAD 2.0 (paper) | The "is it speech?" step also knows the owner's voice | The best shape. The models aren't published |
| Removing other voices, knowing the owner's | Google's VoiceFilter-Lite (paper): 2.2 MB, 25% fewer wrong words when people overlap | The model takes the owner's voice as a guide | The only real answer to two people at once. Not published. The open ones found are experiments |
| Keep the main voice, with no learning | Krisp, ai-coustics, AssemblyAI's Voice Focus | Keeps the strongest voice, drops the rest | Paid, and Krisp's API and AssemblyAI's run in the cloud. Speech stays on the Mac. LiveKit warns that a background voice that speaks first is kept |
| Label the speakers, drop the others' words | LiveKit with Deepgram | Filters the text, not the sound | LiveKit warns that others can still interrupt. So the filter must come before the turn rules |
| The Mac's Voice Isolation | macOS, in the menu bar while the microphone is on | Keeps voices, removes other sounds | Free. An app can read the choice and open the panel, but can't set it |

Not found: whether ChatGPT's voice mode or the Mac dictation apps recognise their owner.

## 3. Measurements

Public recordings of 26 readers (LibriSpeech `dev-clean-2`, CC BY 4.0), none of them the owner. Voice models: WeSpeaker's
ResNet34-LM and CAM++-LM. Words: Sosia's own Parakeet. The other person was put across a pretend room (0.4 s of echo).

### 3.1 Whose voice is it?

How often a judgement is wrong, with 20 s of the owner to compare with (the point where both kinds of mistake are equal):

| Speech heard | ResNet34, clean | ResNet34, chatter behind | ResNet34, across a room | CAM++, clean | CAM++, across a room |
|---|---|---|---|---|---|
| 0.6 s | 3.8% | 4.8% | 8.8% | 5.2% | 11.6% |
| 1 s | 1.4% | 2.3% | 3.3% | 1.3% | 4.3% |
| 1.5 s | 0.5% | 1.4% | 1.5% | 1.4% | 1.4% |
| 2 s | 0.5% | 1.0% | 1.0% | 1.0% | 1.4% |
| 3 s | 0.1% | 0.1% | 0.5% | 0.5% | 0.5% |

- ResNet34 is the better one on short speech. 20 s to learn from beats 5 s.
- It took 32 ms for each second of speech, on two threads. CAM++ took 13 ms.

### 3.2 One after the other

3 s of the owner, then 3 s of someone else, judged in one-second pieces, a match being 0.3 or more: 99 to 100% of the owner's pieces
were kept, and 2% of the other person's.

### 3.3 What Sosia would write down

26 pairs, 474 words. Extra words from the other person count as wrong.

| Heard | Wrong words |
|---|---|
| The owner alone | 2.7% |
| The owner, then somebody else (today) | 97.9% |
| The same, through Apple's sound isolation (high quality / standard) | 92.0% / 81.4% |
| **The same, keeping only the owner's voice (a first try; better in §5)** | **8.6%** |
| Somebody talking over the owner, 5 dB quieter | 23.0% |
| 10 dB quieter | 16.2% |
| 10 dB quieter, through Apple's sound isolation (high quality / standard) | 13.5% / 8.0% |
| 15 dB quieter | 14.1% |

- The 8.6% is mostly words clipped where one voice gives way to the other: 97.6% of the owner's sound was kept, and 3.1% of the
  other's. Cutting at the pauses should do better than cutting every quarter second.
- With somebody talking over them 5 to 15 dB quieter, the owner was still recognised at least 99% of the time. At equal loudness, 91%.

### 3.4 What these numbers don't show

- They are people reading aloud, not talking to a computer. Only 10 of the 26 had a second recording session.
- The room is pretend, and nothing went through Apple's voice processing, which Sosia always uses when awake.
- Family members sound more alike than strangers do. None were tested.
- So the limits must be set again with the owner's own voice, on their Mac.

## 4. The model

| | |
|---|---|
| Model | WeSpeaker `voxceleb_resnet34_LM.onnx`, 26,530,309 bytes |
| Pinned at | `Wespeaker/wespeaker-voxceleb-resnet34-LM`, commit `f0c48c298fd835726c27956a5d617bad7115627e`, more than two years old |
| SHA-256 | `7bb2f06e9df17cdf1ef14ee8a15ab08ed28e8d0ef5054ee135741560df2ec068` |
| Licence | CC BY 4.0: free to ship, with credit |
| Takes | 80 Kaldi mel features every 10 ms (25 ms Hamming window, samples as 16-bit values, no dither), less their mean |
| Gives | 256 numbers. Two voices are compared by the angle between them |
| Runs on | ONNX Runtime, which Sosia already has |

## 5. How good can it get?

A second round, the same day. Section 3.3 cut the sound in a simple way. This round looked for the best way, and tested it on
people it had not been tuned on.

### 5.1 The method

1. Every quarter second, take the fingerprint of the last 1.5 s and compare it with the owner's.
2. Spread the scores over time, then find the likeliest "owner / not the owner" path. The cut-off is 0.30. Changing over is cheap
   in a quiet moment and dear in the middle of a word (gain 2, cost 5, or 0.3 where quiet, per 20 ms).
3. Drop stretches with under 0.2 s of speech. Drop one that matches much worse (by 0.3) than the best in the same turn.
4. Join what is left and recognise that. **Cutting first matters:** picking the owner's words out afterwards left 14 to 19% wrong,
   because the recogniser stumbles when two people share a clip.
5. If fewer than 1.5 words come back for each second of speech, recognise it again in two pieces and keep the fuller answer.

The voice is learned from 20 s on each of two occasions.

### 5.2 The result

Tuned on LibriSpeech `dev-clean-2` and `test-other`. Scored once, with everything fixed, on the 33 people of `dev-other`, which has
harder recordings. 462 scenes, 55 minutes.

| Heard | Today | Learned once | Learned twice | Likely range (twice) |
|---|---|---|---|---|
| The owner alone | 5.9% | 6.7% | 6.2% | 3.9 to 8.5 |
| Somebody else after | 100.0% | 6.4% | 5.8% | 4.0 to 8.1 |
| Somebody else first | 108.0% | 7.8% | 7.7% | 4.8 to 10.5 |
| Somebody else in between | 55.0% | 6.4% | 6.0% | 3.9 to 9.1 |
| **All three** | **79.8%** | **6.8%** | **6.4%** | 4.6 to 8.3 |
| Over the owner, 10 dB quieter | 27.3% | 22.9% | 20.6% | 15.2 to 26.4 |
| Over the owner, 5 dB quieter | 41.5% | 37.2% | 32.6% | 26.3 to 39.0 |
| Somebody else alone, taken as a request | 64 of 66 | 0 of 66 | 0 of 66 | |

- All wrong words: **12 times fewer**. It can't be 40 times: that would be 2%, and the recogniser gets 5.9% wrong with nobody else there.
- Wrong words **caused by the other person** (above the 5.9%): 73.8 points down to 0.5, more than 100 times fewer.
- Overlapping voices are only a little better.

### 5.3 What went wrong on the way

- A first version did well on 40 people with clean recordings (84.3% to 4.5%). On the 33 of `test-other` it was poor: 70.7% to 10.9%, and
  the owner alone went from 3.9% to 10.7%. Its cut-off for long stretches was too strict for six people whose voice sounded different
  on another day. The gentler cut-off and learning twice came from that.
- Comparing with a crowd of other voices did not help enough to be worth having.

### 5.4 Turns that vanish

When voices overlapped, Parakeet gave back nothing for 17 of 132 clips, though the owner's voice was plain. Sosia's own code did the
same on 4 of the 6 such clips from the tuning set. Step 5 brings the 17 down to 1. It never made the owner alone worse in tuning, and it
helps with or without "Only my voice".

### 5.5 Short commands

Ten of the Mac's own voices, ten commands, at the cut-off of 0.30. Made-up voices, so only a rough guide. Section 5.6 is the better test.

| Command | Owner kept | Others let through |
|---|---|---|
| "Yes", "stop", "okay", "send it" | 90 to 100% | 3 to 6% |
| "No" (0.4 s) | 80% | 1% |
| Longer ones | 100% | 6 to 9% |

### 5.6 A third round: natural voices saying real commands

LibriSpeech is people reading books. So 24 ElevenLabs voices (stock and designed ones, nobody real copied) read made-up requests, short
commands and household chatter. Half the voices were for tuning. The other half were kept back, with ten new commands for the final score.

**A fault in today's app.** Parakeet often gives back nothing for a short command with faint hiss around it. Sosia hands it up to a second
of room sound before the first word. The same 240 commands ("yes", "send it", "close this window") through Sosia's own recogniser:

| Sound around the command | Right | Nothing at all |
|---|---|---|
| Cut close to the words | 240 | 0 |
| 1 s before and 0.6 s after of very faint hiss | 176 | 41 |
| The same, louder hiss | 219 | 18 |

The hiss was made up, so how often it happens in a real room isn't known. Apple's recogniser got all 720 right.

**Two changes to the method of §5.1:**

1. Cut the quiet off both ends before recognising: anything 30 dB below the loud parts, leaving 0.1 s. The same for each piece in step 5.
2. Judge a bit of speech shorter than 1.5 s, with quiet round it, by its own fingerprint, with a cut-off of 0.25. Before, silence filled
   the window and spoiled the score. The least speech that counts drops from 0.2 s to 0.16 s.

**Kept-back voices**, scored once:

| Heard | Today | Edges cut only | "Only my voice" |
|---|---|---|---|
| New short commands, alone: exactly right | 72% | 98% | 91% |
| New short commands, then somebody else: exactly right | 28% | 0% | 90% |
| Requests, alone: wrong words | 0.1% | 0.1% | 0.1% |
| Requests, with somebody before, after or between: wrong words | 77.5% | 77.9% | 3.3% |
| Somebody else's short command, taken as the owner's | 119 of 120 | 120 of 120 | 6 of 120 |
| Somebody else's chatter, taken as the owner's | 36 of 36 | 36 of 36 | 9 of 36 |

**The 33 people of `dev-other` again.** They were not used for tuning, but this is their second scoring:

| Heard | Today | Edges cut only | §5.2 | Now |
|---|---|---|---|---|
| The owner alone | 5.9% | 6.2% | 6.2% | 6.2% |
| Before, after and between | 79.8% | 78.3% | 6.4% | **6.1%** |
| Over the owner, 10 dB quieter | 27.3% | 14.8% | 20.6% | **14.8%** |
| Over the owner, 5 dB quieter | 41.5% | 26.7% | 32.6% | **27.9%** |
| Somebody else alone, taken as a request | 64 of 66 | 66 of 66 | 0 of 66 | 1 of 66 |

- Cutting the edges, with the second try, is worth having for everybody. It needs no voice model.
- The cost of the voice check is about 7 short answers in 100, which is what "Was that you?" is for.
- The chatter that got through came mostly from pairs of made-up voices that sound alike. Real people did much better (1 of 66), but
  two people who sound alike, such as brothers, may well confuse it.

### 5.7 Live, in Sosia's own code

The same scenes played piece by piece through the real `Listener`, on people it was not tuned on. "Today" already has the cut edges and
the second try, so it is a harder comparison than the tables above.

| Wrong words | Scenes | Today | Only my voice |
|---|---|---|---|
| The owner alone | 66 | 7.8% | 7.3% |
| Somebody else before, after or between | 198 | 82.0% | **8.6%** |
| Somebody else alone, taken as a request | 66 | 66 | **1** |
| Over the owner, 10 dB quieter | 66 | 16.6% | 17.5% |
| Over the owner, 5 dB quieter | 66 | 24.0% | 27.5% |

All of it was measured on the finished code, after the review's fixes.

- When somebody goes on talking after the owner, the turn ends 4.8 s sooner than today.
- **Two people at once is no better with it on, and a little worse when the other is loud.** At first it was much worse (21.2% and 37.0%
  on 120 of these scenes): the live check let go of the owner whenever the other voice won for a moment. Now it lets go only below 0.10.
- **How much quiet to leave.** Cutting to 0.1 s after the words, as first measured, made Parakeet close more broken-off sentences with a full
  stop (74 of 124; 62 without cutting), and Sosia would have cut people off. With 0.3 s left after them it is 64, and 237 of 240 short
  commands are still right. Before the words 0.1 s is best: 0.2 s gives 221.
- **Is a reading one voice?** Each 4 s against the whole: one person 0.72 or more; two in turn 0.66 or less for 95 in 100. At 0.65 all 64
  good readings pass, 61 of 66 with two in turn are refused, and 66 of 66 with somebody joining in at the end. Two people talking at the
  same time are mostly missed (11 of 62 refused).
- **Is a second reading the same person?** Two readings by one person scored 0.63 or more (66 people, median 0.84). Two different people
  scored 0.29 or less for 95 in 100 pairs, and 0.51 at most. The limit is 0.45.
- The longest wait at a pause grew by about 30 ms (median of 12 scenes, on an idle Mac); for one voice by 160 ms.

### 5.8 Still not known

- How it does with real talk, in the owner's room, through Apple's voice processing. Only a trial with the owner can say.
- Whether a model that separates voices would fix overlapping ones. None was tested.
- The cost: a 1.5 s fingerprint takes 40 ms on two threads, so about a sixth of two cores while somebody speaks.

## Sources

- [Google: VoiceFilter-Lite](https://research.google/blog/improving-on-device-speech-recognition-with-voicefilter-lite/),
  [Personal VAD 2.0](https://arxiv.org/abs/2204.03793)
- [Google Voice Match](https://support.google.com/assistant/answer/9071681)
- [LiveKit: noise and voice isolation](https://docs.livekit.io/transport/media/noise-cancellation.md),
  [speaker labels](https://docs.livekit.io/agents/models/stt/diarization/)
- [Krisp: voice isolation](https://krisp.ai/api/voice-isolation/), [AssemblyAI: Voice Focus](https://www.assemblyai.com/docs/streaming/voice-focus.md)
- [Apple: microphone modes](https://developer.apple.com/documentation/avfoundation/avcapturedevice/microphonemode.md),
  [Mic Mode on the Mac](https://support.apple.com/en-gb/guide/mac-help/mchle82b42f0/mac); `AVCaptureDevice.h` for what an app may do
- [WeSpeaker's models and licence](https://github.com/wenet-e2e/wespeaker/blob/master/docs/pretrained.md)
