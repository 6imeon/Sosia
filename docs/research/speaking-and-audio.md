# Research: speaking and audio

**Date:** 2026-12-17
**For:** plan 04 (`docs/plan/04-speaking-and-audio.md`), SPEC §6.2–§6.4, §9 and §12.
**Sources:** Spark's reply side (`backend/src/Spark.App/Voice/`, its tests, and the browser player in
`frontend/src/lib/voice/`), speechy's `docker-compose.yml`, the macOS 26 SDK headers for AVFAudio, a short
probe of Apple's speech synthesiser on this Mac (no audio played, no microphone used), Gradium's `xn-ptts`
repository and releases, and the JOSIE app installed on this Mac (its bundle inspected, nothing copied).

**Not done here:** building Phonon from source. Gradium publishes Phonon ready to run in a Mac app (§4), so that
step, which waited on the owner's approval, has been dropped.

## 1. What Spark's reply side is

| File | Lines | What it does | Port? |
|---|---|---|---|
| `ReplyChunker.cs` | 278 | Cuts streamed reply text into spoken chunks: first clause at 4 words, then sentences up to 300 characters, code blocks and tables whole, "The rest is on screen." after 1,500 characters, `Flush()` at a message's end | Yes, exactly |
| `MarkdownBlocks.cs` | 71 | Finds fenced code and tables line by line, for the chunker and `Speakable` | Yes, exactly |
| `Speakable.cs` | 583 | Text as a British voice says it: clock times, day-first dates, money, phone numbers, abbreviations, Markdown stripped, emoji dropped. About 70 regexes, each with a 250 ms timeout | Yes, with the differences in §2 |
| `NumberWords.cs` | 97 | British cardinals ("and", no commas), ordinals, years, digits | Yes, exactly |
| `SpeechTrim.cs` | 121 | Trims silence around a PCM16 stream: −50 dBFS over 10 ms frames, 50 ms lead-in on a reply's first request, 150 ms tail, gives up after 1 s with no sound | Yes, exactly |
| `ApprovalWords.cs` | 37 | Fixed words for a Spark tool's approval outcome ("Approved, and that's sent.") | **No**: see below |
| `VoiceCall.cs` | 623 | Server-side call orchestration: sockets, turns, hand-offs, and the speaking loop | Only the speaking loop, as `SpeakQueue` |
| `play.ts` (browser) | 166 | Back-to-back playback, a playing flag, "has played" marks, 150 ms fade on interrupt | Its behaviour, in AudioIO |

**`ApprovalWords` is not what plan 04 assumed.** It does not recognise "yes"; it names the outcome of Spark's
mail and calendar tools after a tap. Sosia's tools are different, and its confirm gate is plan 06's. The idea
(fixed words chosen by the app, never by the model, after the gate decides) moves to plan 06.

**The speaking loop in `VoiceCall`** (what `SpeakQueue` keeps):

1. Every chunk carries the generation it was queued under. An interrupt, or a new turn, bumps the generation
   and cancels the chunk being made. Chunks of an older generation are skipped, even ones queued late.
2. One chunk at a time: `Speakable.From(chunk)`; skip it if empty; synthesise; trim; play as it streams.
3. Only the first chunk of each reply (generation) has its lead-in trimmed; later pauses are the voice's own.
4. A chunk with no text marks the reply's end.
5. Synthesis runs far faster than real time, so the next chunk is ready before the last one finishes playing.

Sosia keeps rule 3 exactly: a reply counts as started once its first chunk goes to the voice, even if that chunk
fails or gives no audio. `SpeakQueue` adds one thing Spark's loop didn't need: a `firstAudio` event, sent only
for audio that was really queued (not for audio an interrupt cut off).

**The browser player** keeps a schedule of what is queued. It reports "playing" when the first audio is queued
and "not playing" when the queue runs dry or is stopped. A mark runs once everything queued before it has
played. Stop ramps the gain to 0 over 150 ms and drops the queue; new audio plays at full volume. On stop it
reports "not playing" and runs every waiting mark at once, before the fade ends. Sosia's `Playback` does the
same, so the listener's "assistant speaking" threshold drops as soon as the person interrupts.

## 2. Porting `Speakable` to Swift

Swift's own `Regex` has no lookbehind, and `Speakable` relies on it. `NSRegularExpression` (ICU) has it, with
one limit: a lookbehind must have a bounded length. Working on UTF-16 (`NSString`) keeps every index the same
as .NET's `char` indices.

| .NET | Swift port | Effect |
|---|---|---|
| `(?<!\p{Lu}\p{Ll}*\s)` in `Weekday` (unbounded) | `\p{Ll}{0,40}` | None for real text: a capitalised word longer than 41 letters before a day name |
| `RegexOptions` timeout of 250 ms, falling back to "The reply is on screen." | No timeout in ICU | Inputs are chunks of at most 300 characters, or a whole code block or table, which `Lines` replaces before any regex runs on it. Every pattern is linear in practice, as Spark's comment says |
| `int.Parse` on a `\d` match (throws on non-ASCII digits) | Parse failure leaves the match as written | Spark would throw on "٣:٣٠"; Sosia says it as written |
| `WebUtility.HtmlDecode` (all HTML named entities) | Numeric entities plus the common named ones | An unusual named entity is read as written. Claude Code replies rarely contain entities |
| `char.IsWhiteSpace`, `IsLetterOrDigit`, `IsUpper` on UTF-16 units | Unicode scalar properties on the same units; surrogate halves count as none | Same results for every character in the Basic Multilingual Plane |
| `NumberWords.Year(int)` takes any `int` | A negative year is read as 0 | None: `Speakable` only passes years it matched as digits |
| `long` numbers, negative allowed | `UInt64`; `Speakable` says "minus" before the digits | The negative-number test is covered by the "minus" rule |

Spark's tests name its own clients and its company. The port uses neutral words with the same rule coverage,
as plan 03 did for the listener: for example "Blue Harbour" for a client, "Rising Sun" where the test needs a
capitalised word ending in a day name, and "NHS" as the acronym left alone.

## 3. AudioIO on macOS (AVAudioEngine)

From the macOS 26 SDK headers (`AVAudioIONode.h`, `AVAudioEngine.h`):

| Need | API | Notes |
|---|---|---|
| Echo cancellation | `inputNode.setVoiceProcessingEnabled(true)` | Turns on Apple's voice-processing I/O for both I/O nodes. Only while the engine is stopped. It removes what the device plays from what it hears, so playback must go through the same engine |
| Don't duck other audio | `inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)` | macOS 14+. The default ducks other audio as for a voice call; `.min` is the least it allows. It cannot be turned off fully |
| Gain control | `voiceProcessingAGCEnabled` | On by default; Spark's browser capture also had auto gain on |
| Mute | `voiceProcessingInputMuted` | Not needed: the Listener's own `mute` is enough |
| Route changes | `AVAudioEngineConfigurationChange` notification | The engine stops itself; we rebuild the tap and converter for the new format, then restart |

**Order matters.** Voice processing must be turned on **after** the graph is built. Turned on first, then
a source node connected to the main mixer, the engine fails to start with -10875 (`kAUInitialize` on the
output node) whenever the microphone and speakers run at different rates. A MacBook Pro does: 48 kHz in,
44.1 kHz out. Found by the owner's first microphone check, then by probes in fresh processes (2026-12-17):

| Set-up | Result (3 runs each) |
|---|---|
| Voice processing on, then source node → main mixer | Fails, -10875 |
| The same, plus mixer → output in the output's own format | Fails, -10875 |
| Source node → main mixer, then voice processing on | Starts |
| Voice processing on, input tap only, no source node | Starts |
| Graph first, then voice processing and ducking; stop and start again | Starts both times |
| The same, with voice processing turned off and on before the restart | Starts both times |

With voice processing on, the I/O runs at 48 kHz both ways and the input bus reports 9 channels; channel 0
is the processed voice. Restarts after a route change keep the graph and leave voice processing on, which
the probes show is fine.

**Input.** A tap on the input node delivers buffers on an AVFoundation thread, not the I/O thread. With voice
processing on, the input format can have more than one channel on some Macs; channel 0 is the processed
voice. The tap only copies channel 0 into a lock-free ring and updates an atomic level. A separate thread
drains the ring, converts to 16 kHz mono with `AVAudioConverter`, and publishes frames on an `AsyncStream`.

**Output.** Two choices:

| Choice | For | Against |
|---|---|---|
| `AVAudioPlayerNode` with scheduled buffers | Simple | The fade must ramp `volume` from a timer (steps, possible clicks); "playing" and marks come from completion handlers on another thread; dropping queued buffers needs `stop()`, which also cuts the fade |
| `AVAudioSourceNode` reading a lock-free ring | A sample-exact 150 ms fade in the render block; dropping old audio is moving an index; playing, marks and output level come from atomics with no callbacks | We write the render block, which must not allocate, lock or log |

We take **`AVAudioSourceNode`**. The render logic is a plain type that works on buffers, so it is tested
without a sound card. Audio is 24 kHz mono Float32; the engine's mixer resamples to the device.

The SDK's real-time-safe initialiser (`init(format:realtimeSafeRenderBlock:)`) is not available in Swift, so
Sosia uses `init(format:renderBlock:)`. The block keeps to the same rules by hand: it only reads atomics and
copies from the ring, and it is made in a nonisolated static function so it carries no actor isolation onto
the render thread.

New audio queued during a fade plays once the fade ends (at most 150 ms later). Spark's browser could play
it at once through a second gain stage, but after an interrupt the next reply needs the model first, so this
costs nothing in practice.

## 4. The voice

### Apple's synthesiser (first)

`AVSpeechSynthesizer.write(_:toBufferCallback:)` returns `AVAudioPCMBuffer`s without playing them; a buffer
with zero frames marks the end. A probe on this Mac (release build, nothing played):

| Voice | Quality | First buffer | Format |
|---|---|---|---|
| Daniel (`com.apple.voice.compact.en-GB.Daniel`) | Default (1) | 271 ms cold, 14–16 ms warm | Float32, 22,050 Hz, mono |

Whole sentences took 28–38 ms to make. The installed en-GB voices are compact Daniel and the Eloquence set
(Eddy, Flo, Reed and others, which sound robotic). Sosia picks the en-GB voice with the highest quality,
preferring Apple's own voices over Eloquence ones, and the owner can download an Enhanced or Premium British
voice in System Settings → Accessibility → Spoken Content → System Voice. A setting can name a voice
identifier.

Apple's buffers are converted to 24 kHz PCM16, so every voice gives the same format and `SpeechTrim` runs
unchanged.

### Phonon (second)

Spark and speechy run Gradium's `ptts-openai-server` 0.4.0 as a Docker container on `127.0.0.1:8880`, with
model `gradium/phonon-31m-en` and voice Maeve, streaming 24 kHz PCM16. Sosia first copied that, as an HTTP
client. The owner asked for no Docker, so Sosia now runs the same model **inside the app**.

**How JOSIE does it.** JOSIE (installed on this Mac) is a SwiftUI app that runs its voices in process with MLX
Swift. Its binary carries its own MLX port of Phonon and downloads `gradium/phonon-31m-en` from Hugging Face,
pinned to a commit. Its default voice is Qwen3-TTS, also on MLX. JOSIE's source is private, so there is nothing
to reuse; it shows only that in-process Phonon works.

**What Sosia uses.** Gradium's own Swift package, `ptts` (module `PhononTTS`) from
`github.com/gradium-ai/xn-ptts`:

| | |
|---|---|
| Version | **0.8.4**, released 2026-12-09 (the newest at least 7 days old; 0.8.5 and 0.9.0 are newer) |
| Code | Swift wrapper over a prebuilt `PhononCore.xcframework` (Rust core, arm64), fetched by SwiftPM from the release by URL and exact checksum |
| Runs on | Core ML, with the transformer on the Neural Engine. macOS 15+, Apple silicon only |
| Model | `phonon-31m-en-coreml.zip` from the same release (94 MB, SHA-256 `843f9b39…`), fetched by `scripts/fetch-phonon.sh` into `~/Library/Application Support/Sosia/Models/`. Never committed |
| Voices | 39, including Maeve (Spark's) |
| Audio | Mono Float32 at 24 kHz, in 80 ms chunks as it is made; Sosia converts to PCM16 for `SpeechTrim` |
| Licences | Code MIT or Apache 2.0; Phonon 31m weights Apache 2.0, not gated |

SPEC §6.2 says Spark read the server's PCM "in 0.1 s pieces". In process there is no stream to read: Phonon hands
over each 80 ms chunk as it is made, which is sooner. `SpeechTrim` works on any piece size, so nothing else
changes.

Loading takes about 0.6 s; the very first load after install takes about 4.5 s while Core ML compiles the model
for this Mac. `prepare()` does this before the first reply. If the model is not installed or fails, Sosia falls
back to Apple's voice and tries Phonon again after 30 s.

**One build fix.** SwiftPM copies every binary target's headers into one folder. PhononCore's loose
`module.modulemap` collided with the ONNX Runtime wrapper's, so `scripts/fetch-onnxruntime.sh` now puts its
headers in `Headers/onnxruntime/`.

## 5. What changes in plan 04

- `ApprovalWords` is not ported; its idea moves to plan 06.
- Playback is an `AVAudioSourceNode` reading a ring, not an `AVAudioPlayerNode`.
- Ducking is set to `.min`: other audio is ducked a little during a conversation, and this cannot be avoided
  with voice processing on.
- Phonon runs inside Sosia through Gradium's Swift package, with no container and no server.
- Every voice gives 24 kHz PCM16; Apple's voice is converted.
- An interrupt stops "playing" and releases marks at once, as Spark's browser player did.

## 6. Measured: text to first audio

`sosia-say --silent --runs 5` on this Mac (debug build), timed from the reply's text to its first audio queued
to play. This is the whole path: chunk, speakable text, voice, 24 kHz, trim, queue.

| Voice | First run | Later runs |
|---|---|---|
| Apple, Daniel (compact), not readied | 232–438 ms | 7–12 ms |
| Phonon 31m (Maeve), in process, readied first | 20–21 ms | 16–18 ms |
| Phonon 31m, not readied | 601 ms (loading) | 17–18 ms |

Readying Phonon took 4.4 s the first time (Core ML compiling) and 0.58–0.59 s after that. Readying Apple's voice
says one word into nothing. Plan 05 readies the voice at launch, so a reply never pays for loading it. Apple's
voice keeps one synthesiser warm between requests: a new one per request added about 90 ms to every chunk.
