# Plan 04: speaking and audio — AudioIO, Spark's reply side, the voice

**Date:** 2026-12-17
**Status:** done, apart from two owner checks (microphone, headphones). Updated from
`docs/research/speaking-and-audio.md` on 2026-12-17 (see "Changed by the research" below).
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

## Changed by the research

| Was | Now | Why |
|---|---|---|
| Port `ApprovalWords` for a "voice yes doesn't count" warning | Not ported; the idea moves to plan 06 | It names the outcomes of Spark's mail and calendar tools; it never recognised "yes" |
| `AVAudioPlayerNode` with scheduled buffers | `AVAudioSourceNode` reading a lock-free ring | A sample-exact fade, and dropping old audio is moving an index (research §3) |
| Ducking off | Ducking at `.min` | Voice processing cannot turn it off fully |
| Phonon by a native build, a bundled helper or a container | In process, through Gradium's `ptts` Swift package 0.8.4 (released 2026-12-09) and its Core ML model | No Docker (the owner's ask); first audio in 16–21 ms (research §4, §6) |
| The level goes to an overlay-side `VoiceLevels` (edge-look research §3.5) | AudioIO owns `VoiceLevels` (`input`, `output`, clamped to [0, 1]); the overlay reads it | The audio side writes it, so it lives there; plan 07 reads `input` and `output` for its mic and playback levels |
| Voice processing always on | Also a playback-only mode, `AudioEngine(voiceProcessing: false)`, for development | `sosia-say` can play without the microphone; the app always uses voice processing |
| Research could clone and build Phonon | Dropped | Not needed, so it no longer waits on approval |

## Design

### AudioIO

- One `AVAudioEngine`, with voice processing enabled on the input node. Playback goes through the same engine,
  so the echo canceller has the true reference signal.
- **Input:** a tap on the input. Convert to 16 kHz mono `Float` with `AVAudioConverter`, off the audio thread
  via a lock-free ring. Frames are published to an `AsyncStream`. The level is published to `VoiceLevels`
  atomics, which the overlay reads.
- **Output:** an `AVAudioSourceNode` at 24 kHz mono reading a lock-free ring. An interrupt marks where the
  queued audio ends; the render block fades it out over 150 ms, then skips the rest. Playing, "has played"
  marks and the output level come from atomics.
- Ducking of other audio set to `.min`, the least voice processing allows.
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

### Voice (`TextToSpeech` protocol)

- Every voice gives 24 kHz PCM16, so `SpeechTrim` runs unchanged.
- **`AppleVoice` (first):** `AVSpeechSynthesizer.write(_:toBufferCallback:)`, using the best British voice
  installed (highest quality, Apple's own over Eloquence), converted to 24 kHz. It needs nothing installed,
  and speech stays on the Mac.
- **`PhononVoice` (second):** Phonon 31m with voice Maeve, in process on the Neural Engine, through Gradium's
  `ptts` Swift package.
  - **Dependency:** `github.com/gradium-ai/xn-ptts` **0.8.4, released 2026-12-09**, pinned exactly in
    `Package.swift` and `Package.resolved`. It fetches `PhononCore.xcframework` from that release by checksum.
  - **Model:** `phonon-31m-en-coreml.zip` from the same release, fetched and checked by `scripts/fetch-phonon.sh`
    into `~/Library/Application Support/Sosia/Models/`. Never committed.
- The voice is a setting (`VoiceChoice`: `apple` or `phonon`), falling back to Apple's when Phonon's model
  isn't installed or fails. Plan 05 reads it from `SosiaSettings.voice` and readies the voice at launch.

## Checklist

### Research
- [x] Research into `docs/research/speaking-and-audio.md` (the Phonon source build was dropped as unneeded)
- [x] Update this plan from it, noting what changed

### AudioIO
- [x] `AudioEngine`: voice processing on, input tap → ring → converter → 16 kHz mono frames stream (output
  played live with `sosia-say`; the tap-to-frames path is tested with `CaptureTests`; the live microphone is
  the owner check below)
- [x] Input level meter → `VoiceLevels`
- [x] Source node at 24 kHz reading a ring: in order, interrupt drops queued audio after a 150 ms fade
- [x] Playing flag, "has played" marks and output level, from atomics
- [x] Ducking of other audio at `.min`
- [x] Route changes (headphones in and out) restart the engine cleanly (written; plugging headphones in is
  the owner's check)
- [x] `FileAudioIO` (WAV in, recorded out) for tests and the harness
- [x] Tests: ring buffer, converter, interrupt drop, fade envelope, marks

### Speaker
- [x] Port `ReplyChunker` with its tests
- [x] Port `Speakable`, `NumberWords` and `MarkdownBlocks` with their tests
- [x] Port `SpeechTrim` with its tests
- [x] `SpeakQueue` (order, generations, interrupt), with tests

### Voice
- [x] `TextToSpeech` protocol, plus `AppleVoice` with the best installed British voice → buffers → trim → AudioIO
- [x] `PhononVoice` in process through Gradium's `ptts` 0.8.4, with `scripts/fetch-phonon.sh` for the model;
  tested for a missing model, and live with the installed model (the Docker client is gone: research §4)
- [x] Voice setting and fallback (`VoiceChoice.phonon` falls back to Apple's voice for 30 s after a failure)
- [x] `sosia-say` tool to hear it end to end (development only)
- [x] Time from text to first audio, recorded for each voice in the research, §6: Apple 232–438 ms cold, 7–12 ms
  warm; Phonon 16–21 ms once readied (0.6 s to ready; 4.4 s the first time)
- [ ] Owner check: `swift run sosia-say --voice-processing --voice phonon "Hello there."` — it speaks, and the
  last line reports about as many seconds of 16 kHz microphone audio as the run took (needs the microphone).
  The owner's first run failed with -10875: voice processing was turned on before the graph was built, which
  fails when the microphone and speakers run at different rates. `AudioEngine.configure()` now builds the graph
  first (research §3). Rerun on 2026-12-17: Phonon reported 5.1 s of microphone audio in 6.0 s, Apple's voice
  4.0 s in 4.8 s. Still open until the owner has heard it
- [x] Owner check: plug headphones in and out during
  `swift run sosia-say --runs 20 "The quick brown fox jumps over the lazy dog, then runs back again."`; speech
  carries on. (Text with no words, such as "…", now reports "nothing was spoken" instead of exiting silently.)
  Passed on 2026-12-17 with Apple's voice, then `sosia-say`'s default. Phonon is now the default for
  `sosia-say` and the `voice` setting, as SPEC §6.2 asks; Apple's voice covers it until the model is fetched

### Close
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no secrets, models or recordings staged)

## Code review — 2026-12-17, against 6797540

Three reviewers (Standards, Spec, Correctness). The Phonon change (Docker client to in-process) came in with
the fixes, at the owner's question, and is covered by the research, §4.

### Fixes
- [x] [Correctness] A failed `engine.start()` left the input tap installed, so the next start would crash
  (`AudioEngine.swift`) — every failure path now stops the engine and removes the tap
- [x] [Correctness] A failed restart after a device change left audio dead for good, silently — it now tries
  again at the next device change and reports `false`/`true` on a new `running` stream
- [x] [Correctness] `AppleVoice`'s stream only ended on a zero-length buffer, and a stop on the shared
  synthesiser could hit the next request — a 10 s stall watchdog ends a stuck request, and a stopped
  synthesiser is never reused (one stays warm between requests: a new one per request cost 90 ms)
- [x] [Correctness] `beginReply()` let the previous reply's queued audio play on — it now fades it out
- [x] [Correctness] `firstAudio` could fire for audio an interrupt had cut off — `Playback.play` now returns nil
  when interrupted, and that audio doesn't count
- [x] [Correctness] `AudioEngine` never finished `frames`, and leaked its observer if released unstopped —
  `stop()` finishes its streams, and an isolated `deinit` removes the observer
- [x] [Correctness] `Resampler` returned partial audio on failure — it throws; `Capture` logs once and drops
  the audio, `AppleVoice` fails the chunk
- [x] [Spec] Nothing checked microphone frames with voice processing on — `CaptureTests` covers tap to 16 kHz
  frames, and `sosia-say --voice-processing` reports the frames heard (owner check above)
- [x] [Spec] Two `VoiceLevels` designs — AudioIO's is the one, clamped to [0, 1]; recorded in this plan's
  changes table
- [x] [Spec] Lead-in trim differed from Spark's rule — back to Spark's exactly; `firstAudio` is tracked apart
- [x] [Spec] `Playback` stayed "playing" through the fade and held marks — it now matches `play.ts`: an
  interrupt stops "playing" and releases marks at once
- [x] [Spec] Unrecorded differences (Phonon piece size, negative years, the playback-only mode, the voice
  setting's wiring) — recorded in the research (§1, §2, §4) and this plan
- [x] [Standards] `@preconcurrency import AVFAudio` in four AudioIO files — removed; nothing needed it
- [x] [Standards] `AppleVoice`'s conversion was untested — moved into `BufferConverter`, tested with made-up
  Float32 and Int16 buffers
- [x] [Standards] The plan gave no release date for the dependency — `ptts` 0.8.4, 2026-12-09, recorded above
- [x] [Standards] Two `@unchecked Sendable` comments claimed one thread where the rule is one caller at a time
  (`SampleRing`, `Playback.Renderer`) — reworded
- [x] [Standards] `Playback`'s source note wasn't in the usual form — now a comment line at the top
- [x] [Standards] Smells: `Playback.fade` unused (now the fade's source), the voice choice as a string (now
  `VoiceChoice`), the `Voices` factory in `FallbackVoice.swift` (own file), two identical time closures in
  `Speakable` (one function), 16 kHz written twice (`Listener` uses `listeningSampleRate`), names in
  `sosia-say`

### Not fixing
- [Correctness] `SpeakQueue` lives until `close()` — its worker must hold it while text can arrive; the
  type's doc says to call `close()`, and the app keeps one for its whole life
- [Correctness] Phonon answering with no audio, or failing on one text, moves to Apple's voice for 30 s — the
  HTTP cases are gone with the client; an in-process failure is about the model, not the text
- [Standards] `try!` in `Pattern.init` — every pattern is a literal, or built from literal tables, and the
  tests run every one, so a bad pattern fails the tests, not the app; the reason is on the one initialiser
- [Standards] Smells kept because the port follows Spark's shape (CLAUDE.md: ported code keeps the original's
  behaviour): PCM16 decoding inside `SpeechTrim`, its 10 ms frame worked out twice, the currency tuple, -1 and
  0 sentinels in `MarkdownBlocks` and `ReplyChunker`
- [Standards] Bare `Int` reply numbers and marks, the `Unit` alias, `Match.took` — small and local; no other
  code confuses them
- [Standards] Buffer handling in `Resampler` and `FileAudioIO`, and `PCM16` beside the protocol — short, and
  each belongs where it is

