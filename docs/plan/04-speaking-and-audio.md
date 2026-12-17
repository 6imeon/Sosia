# Plan 04: speaking and audio — AudioIO, Spark's reply side, the voice

**Date:** 2026-12-17
**Status:** planned, **provisional**. The speaking research (`docs/research/speaking-and-audio.md`) has not run
yet; it waits on the owner's approval. This plan follows SPEC §6.2–§6.3 and will be updated from that research.
Work starts with the parts the research cannot change: the AudioIO shape and the ported text rules.
**Based on:** SPEC §6.2, §6.3, §6.4, §9 and §12. Source: Spark's `Spark.App/Voice/`, which the owner wrote,
so we may port it directly.

## Goal

Sosia can speak. Reply text streams in; it is chunked, made speakable, turned into audio, trimmed, and played
through an echo-cancelled audio engine. Any chunk can be cut off at once by an interrupt, and the microphone
side gets clean 16 kHz audio and a level meter.

**Done means:**

- The ported reply-side tests pass.
- `swift run sosia-say "text"` speaks through AudioIO with the chosen voice.
- An interrupt fades out within 150 ms.
- The microphone frames reach a test consumer at 16 kHz mono, with voice processing on.

## Design

### AudioIO

- One `AVAudioEngine`, with voice processing enabled on the input node. Playback goes through the same engine,
  so the echo canceller has the true reference signal.
- **Input:** a tap on the input. Convert to 16 kHz mono `Float` with `AVAudioConverter`, off the audio thread
  via a lock-free ring. Frames are published to an `AsyncStream`. The level is published to the overlay's
  `VoiceLevels` atomics.
- **Output:** an `AVAudioPlayerNode` fed at 24 kHz. Buffers are scheduled in order, and a generation number
  tags every buffer so an interrupt drops all queued audio. Interrupt fades out over 150 ms, then stops.
- Don't duck other audio, if the API allows (to be confirmed by the research).
- A `FileAudioIO` reads a WAV in and records the output, for the scenario harness in plan 05.
- No allocation, locks or logging on the audio thread (CLAUDE.md).

### Speaker (ported from Spark)

- **`ReplyChunker`:**
  - speak the first clause at 4 words and one of `, ; : — –` plus a space;
  - then whole sentences up to 300 characters;
  - flush at the end of each message, so words before a tool call are spoken;
  - after 1,500 characters, say "The rest is on screen."
- **`Speakable`, `NumberWords`, `MarkdownBlocks`:** speakable British English.
- **`SpeechTrim`:** cut audio below −50 dBFS; keep 50 ms of lead-in on the first chunk and a 150 ms tail.
- **`SpeakQueue`:** chunks are spoken in order and tagged with a generation; `interrupt()` bumps it.
- **`ApprovalWords`:** port it, but approvals are never taken by voice (SPEC §6.4). It is used only to
  recognise "yes" and warn that a voice yes doesn't count.

### Voice (`TextToSpeech` protocol)

- **`AppleVoice` (first):** `AVSpeechSynthesizer.write(_:toBufferCallback:)`, using the best British voice
  installed. Its buffers go through `SpeechTrim` into AudioIO. It needs nothing installed, and speech stays on
  the Mac.
- **`PhononVoice` (second):** an HTTP client for `ptts-openai-server` on `127.0.0.1` (POST
  `/v1/audio/speech`, PCM at 24 kHz, streamed, voice Maeve). How it runs on macOS comes from the research: a
  native build, a bundled helper, or a container.
- The voice is a setting, falling back to Apple's when Phonon isn't running.

## Checklist

### Research gate
- [ ] Owner approves the speaking and audio research; run it into `docs/research/speaking-and-audio.md`
- [ ] Update this plan from it (Phonon route, ducking flag, anything that changes the design), noting what changed

### AudioIO
- [ ] `AudioEngine`: voice processing on, input tap → ring → converter → 16 kHz mono frames stream
- [ ] Input level meter → `VoiceLevels`
- [ ] Player node at 24 kHz: ordered scheduling, generation tags, 150 ms fade on interrupt
- [ ] Ducking of other audio off (or the closest the API allows), recorded
- [ ] Route changes (headphones in and out) restart the engine cleanly
- [ ] `FileAudioIO` (WAV in, recorded out) for tests and the harness
- [ ] Tests: ring buffer, converter maths, generation drop, fade envelope

### Speaker
- [ ] Port `ReplyChunker` with its tests
- [ ] Port `Speakable`, `NumberWords` and `MarkdownBlocks` with their tests
- [ ] Port `SpeechTrim` with its tests
- [ ] `SpeakQueue` (order, generations, interrupt), with tests
- [ ] `ApprovalWords` ported, for the "voice yes doesn't count" warning only

### Voice
- [ ] `TextToSpeech` protocol, plus `AppleVoice` with the best installed British voice → buffers → trim → AudioIO
- [ ] `PhononVoice` client and the helper's launch and lifecycle, per the research
- [ ] Voice setting and fallback
- [ ] `sosia-say` tool to hear it end to end (development only)
- [ ] Time from text to first audio, recorded for each voice

### Close
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no secrets, models or recordings staged)
