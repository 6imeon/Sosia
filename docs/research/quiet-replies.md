# Quiet replies, and why music sounds worse while Sosia listens

**Date:** 2026-12-18
**Asked by:** the owner, 18 December 2026: "when I tell it simple commands it should just do them and not say
anything, maybe a little sound like a low thump to confirm. Also, when Sosia isn't listening or I press Esc, the
sound quality of Spotify improves. What causes the lower quality while I'm speaking to Sosia?"

## 1. Quiet replies

### 1.1 What happens now

Plan 12 told the model to say nothing between steps and to finish with a few words, such as "Done." For a simple
command ("open Notes", "pause the music", "draw a clock") even "Done." is too much. It also costs time: the words
go through the voice, so the user waits for speech that tells them what they can already see.

### 1.2 What we want

| The user… | Sosia… |
|---|---|
| gives a command, and it works | does it, then plays a soft knock. No words. |
| asks a question | answers in one or two short sentences, as now. |
| asks for details | gives them. |
| is needed (a choice, a missing detail) | asks, in words. |
| gives a command that fails | says what went wrong, in words. |
| gives a command that needs approval | shows the confirm row as now; after Return the step runs and the knock plays. |

### 1.3 When to knock

The model decides whether to talk; Sosia decides whether to knock. The knock plays when all three hold:

1. the turn **completed** (not stopped, not failed, not cut off by the user);
2. the turn's **last step was done**: it finished, and was not declined, blocked or halted;
3. **nothing speakable** was said in the whole turn by the model: no letter or digit reached the voice. Sosia's
   own progress lines ("Still opening Mail.") don't count.

Rule 2 keeps the knock off a turn that did nothing, and off one whose real step was declined: a look at the
screen comes first in most turns, so "any step done" would knock after a Send the user cancelled. It goes by
the last step, so a failed click that the model then retries successfully still ends with the knock. Rule 3
means a spoken answer never gets a knock on top. If the model falls back into old habits and
says "Done.", there are words and no knock, so the user never gets both.

The knock is queued on the reply's own speaking queue, after any held words. So it plays in order, and it is
cut by Stop, by the user's voice and by a new turn, exactly as speech is. It is not counted as the reply's
first audio, so latency numbers still measure the voice. While it plays, Sosia is "speaking", so speech that
starts in those 180 ms must pass the interrupt rule (SPEC §6.1: 0.4 s and two words), as it would over speech.

### 1.4 The prompt

The prompt now says: "When it is done, write nothing at all: Sosia plays a soft knock to show it is done. Speak
only when the user asked a question, asked for details, when you need something from them, or when something
went wrong." After a mark: "the mark speaks for itself: write nothing."

## 2. The knock's sound

There is no file to ship. The knock is made in code once, at `Playback`'s 24 kHz, and played through Sosia's
own output, so the echo canceller hears it as Sosia's voice and the listener does not mistake it for the user.

| Property | Value | Why |
|---|---|---|
| Length | 180 ms | Long enough to notice, short enough not to wait for. |
| Pitch | glides from 150 Hz down to 75 Hz | A falling pitch reads as "finished". |
| Octave | added at 0.45 of the fundamental | Laptop speakers barely play below 100 Hz; the octave carries the knock there, the fundamental adds weight on headphones. |
| Attack | 4 ms rise | Soft, without a click. |
| Decay | exponential, 45 ms | A thump, not a tone. |
| Tail | last 10 ms fade to zero | Ends without a click. |
| Peak | 0.25 of full scale, scaled to it exactly | Well under the voice. |

## 3. Why music sounds worse while Sosia is awake

### 3.1 The cause

When Sosia wakes, `AudioEngine` turns on Apple's **voice processing** on the microphone
(`setVoiceProcessingEnabled(true)` on the input node, `Sources/AudioIO/AudioEngine.swift`). Voice processing is
the echo canceller that lets the user talk over Sosia without Sosia hearing itself.

Voice processing is built for calls. While it runs, macOS:

- **ducks other apps' audio**: Spotify is turned down and processed so it doesn't drown the call. We already ask
  for the least ducking it allows (`duckingLevel: .min`, advanced ducking off), but "least" is not "none";
- **switches the built-in microphone to its call mode**: with Sosia awake, the MacBook Pro microphone shows three
  input channels (the beam-forming array); asleep, it shows one.

Spotify then sounds quieter and thinner. When Sosia sleeps (Esc, or 30 seconds with nothing said), the engine
stops, voice processing goes off, and the music comes back to full quality. That matches what the owner hears.

### 3.2 Evidence

| Check | Awake | Asleep |
|---|---|---|
| Built-in microphone channels (`system_profiler SPAudioDataType`) | 3 | 1 |
| Voice processing on the input node | on | engine stopped |
| Music quality (owner's report) | worse | normal |

The output device was the built-in speakers at 44.1 kHz in both states, so the change is not a switch of
output device or sample rate. The iPhone's Continuity microphone is listed but not used.

### 3.3 Why we can't just turn it off

Without voice processing, Sosia's microphone hears Sosia's own voice and the music. The listener would take
its own words, or a song's lyrics, for the user speaking: it would interrupt itself and act on lyrics. That is
the reason voice processing is on (SPEC §6.3).

### 3.4 Options

| Option | What changes | Good | Bad |
|---|---|---|---|
| **A. Sleep sooner** (recommended) | After a finished exchange, sleep after about 8–10 s instead of 30 s | Music is back to full quality almost at once; small change | A follow-up after the gap needs the wake key again. The same 30 s also runs from waking, so A needs its own "after a reply" time, not a smaller `idleAfter` |
| **B. Voice processing only while Sosia speaks** | Plain microphone while listening; turn voice processing on only for Sosia's voice | Full quality while the user talks | Turning it on and off restarts the audio engine (a gap of up to a few hundred ms each time, and the first words can be lost); song lyrics reach the plain microphone and can be heard as the user |
| **C. Lower or pause the music while awake** | Sosia turns music down, or pauses it, while it listens, and restores it after | Clean hearing; no lyrics in the microphone | The music stops or drops each time; touches the user's player without being asked |

Option A keeps everything that works now and shortens the time the music suffers. Option B has a real risk:
lyrics heard as commands. Option C is reliable but intrusive.

### 3.5 Decision (18 December 2026): leave it for now

The owner chose to leave the music as it is for now and look at it again later. Until then:

| Listening on | What to expect |
|---|---|
| Laptop speakers | Music quieter and thinner while Sosia is awake (the problem above). |
| Wired or USB headphones | Probably better. Voice processing still runs, so some ducking is likely; not yet measured. |
| AirPods or other Bluetooth headphones | Can be worse. If macOS takes the headphones' microphone, Bluetooth drops to call quality for all sound. Set the input to the MacBook microphone (System Settings › Sound › Input) and keep the headphones as output only. |

**For the later look:**

1. Measure the ducking: play a fixed tone in another app and record the output with Sosia awake and asleep, on
   speakers and on wired headphones.
2. Check whether voice processing takes a Bluetooth headset's microphone when it is the default input, and
   whether Sosia should always prefer the built-in microphone.
3. Try option A first (sleep sooner), with its own "after a reply" time so the time to start talking after
   waking stays 30 s.
4. Look at whether a newer macOS lets voice processing leave other audio alone entirely.
