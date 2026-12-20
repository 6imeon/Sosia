# Plan 03: listening — speech models and Spark's listener in Swift

**Date:** 2026-12-17
**Status:** done: reviewed, committed.
**Based on:** `docs/research/listening.md` (all, especially the "Recommendations for the plan" section, §1 on
the traps to avoid, and §3 on the ONNX spike). SPEC §6.1 and §12. Source: Spark's `Spark.Speech`, which the
owner wrote, so we may port it directly.

## Goal

The listening side, ported exactly. 16 kHz mono audio goes in, and listen events come out: speech start, early
words, turn end with text, and interrupt. Spark's three models run on ONNX Runtime from Swift, and Spark's tests
prove the port equal.

**Done means:**

- `swift test` runs `AudioTests`, `TextRuleTests` and `ListenerTests` with no models, and they pass.
- With `SOSIA_TEST_MODELS` set, `ModelTests` and `FixtureSpeechTests` pass on the real models within Spark's
  tolerances.
- The Parakeet vs SpeechAnalyzer benchmark is recorded.

## Dependency

**ONNX Runtime 1.32.0**:
- GitHub release `v1.32.0`, published 2026-11-13, more than 7 days ago.
- Asset `onnxruntime-osx-arm64-1.32.0.tgz`, SHA-256
  `8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043`.
- `scripts/fetch-onnxruntime.sh` downloads it, checks the hash, and wraps the dylib and headers as
  `Vendor/onnxruntime.xcframework` (git-ignored). It is used as a SwiftPM `binaryTarget` (`OnnxRuntime`).
  The script writes the xcframework's folder and `Info.plist` itself, laid out as
  `xcodebuild -create-xcframework` writes them. `xcodebuild` comes only with Xcode, and a Mac with just the
  Command Line Tools couldn't run the script. The output is the same, byte for byte, so speed is unchanged
  (2026-12-20).
- Fallback: 1.31.1, published 2026-10-26.
- The app bundle gets the dylib in `Contents/Frameworks`, signed inside out. Library validation is off
  (plan 01).

## Models

| Model | File | Where |
|---|---|---|
| Silero VAD v6.1 | `silero_vad.onnx` | SwiftPM resource (`.copy("Models")`), fetched, git-ignored |
| Smart Turn v3.2 | `smart-turn-v3.2-cpu.onnx` | SwiftPM resource, fetched, git-ignored |
| Parakeet TDT 0.6B v3 int8 | encoder, decoder_joint, `vocab.txt` | `~/Library/Application Support/Sosia/Models/parakeet-tdt-0.6b-v3-int8/` |

- `scripts/fetch-models.sh` copies the files from the local Spark folder when present. Otherwise it downloads
  them. Parakeet is pinned to commit `96a516af41686ac16739edcdf3f3292d8cab5789`; Spark's old pin returns 404.
- Every file is checked against `Sources/SpeechModels/Models/manifest.json` (path, size, SHA-256, URL).

## Layout

```
Sources/SpeechModels/
  ORT/            Environment, Session, Tensor, errors (Swift over the C API)
  Audio/          Fft, MelFilterbank, NemoFeatures, WhisperFeatures, Loudness
  SileroVad.swift  SmartTurn.swift  Parakeet.swift
  ListeningModels.swift   protocols (VoiceDetector, TurnDetector, Recogniser): the seam fakes plug into
  SpeechModelSet.swift    load + warm-up (0.5 to 8 s inputs)
  ModelStore.swift        paths, manifest, verification
Sources/Listener/
  Listener.swift  SentenceEnd.swift  Vocabulary.swift  AudioHistory.swift  ListenEvent.swift
  ListeningLoop.swift     actor: AsyncStream<ListenerInput> in (audio, speaking, mute) → AsyncStream<ListenEvent> out
Sources/SpeechBench/      executable: Parakeet vs SpeechAnalyzer on clips
Tests/SpeechModelsTests/  AudioTests, ModelTests
Tests/ListenerTests/      TextRuleTests, ListenerTests, FixtureSpeechTests, FakeModels
tools/sim/                score.py, suite.py copied from speechy (for plan 05's harness)
```

## Port rules

- Every file carries a header naming its Spark source file. The settings are SPEC §6.1's values exactly, and
  `listening.md` §1 confirms they match `Listener.cs`.
- Time is counted in samples, as Spark does. No wall clock in `Listener`.
- Watch the traps listed in `listening.md` §1:
  - when the detector resets;
  - gating fixed when a turn is created;
  - interrupts decided only at a pause;
  - word-boundary differences between .NET and Swift regex (use `NSRegularExpression` with explicit
    boundaries).
- Fixtures:
  - Spark's test audio and expected outputs are copied locally by `scripts/fetch-fixtures.sh` into
    `Tests/Fixtures/local/` (git-ignored).
  - Tests that need them are skipped when they are absent.
  - Vocabulary tests that use names from Spark's domain are rewritten with neutral words that keep the same
    rule coverage.

## Checklist

### Dependency and files
- [x] `scripts/fetch-onnxruntime.sh`: download, check the hash, build the xcframework in `Vendor/` (git-ignored)
- [x] `onnxruntime` `binaryTarget` and the `SpeechModels` dependency; `swift build` and `swift test` link it
- [x] `Sources/SpeechModels/Models/manifest.json` with sizes, hashes and pinned URLs for all five files
- [x] `scripts/fetch-models.sh`: copy from Spark when present, otherwise download; verify every hash
- [x] `scripts/fetch-fixtures.sh`: copy Spark's fixtures into `Tests/Fixtures/local/` (git-ignored)
- [x] `build-app.sh` copies the dylib into `Contents/Frameworks` and signs it first
- [x] Add `com.apple.security.cs.disable-library-validation` to `Sosia.entitlements` (moved here from plan 01 by its review)
- [x] Add an `@executable_path/../Frameworks` rpath to the app binary (`install_name_tool -add_rpath`) before signing

### SpeechModels
- [x] `ORT` wrapper (environment, session options with 4 threads, tensors, run, errors), with a test that loads all three models
- [x] `Audio/` port: Fft (or vDSP where it gives the same numbers), MelFilterbank, NemoFeatures, WhisperFeatures, Loudness (BS.1770)
- [x] `AudioTests` ported and passing
- [x] `SileroVad` (state carried, reset), `SmartTurn` (last 8 s with 0.7 s lead-in), `Parakeet` (TDT decode loop, vocabulary restore)
- [x] `SpeechModelSet` load and warm-up; `ModelStore` paths and verification
- [x] `ModelTests` ported, gated on `SOSIA_TEST_MODELS`, within Spark's tolerances

### Listener
- [x] `SentenceEnd` (trail-off words, ellipsis rule), `Vocabulary` (restore, full-stop fix), `AudioHistory`, `ListenEvent`
- [x] `TextRuleTests` ported (neutral words where the originals name things from Spark's domain)
- [x] `Listener`, line by line from `Listener.cs`: thresholds 0.7 and 0.85, loudness gate, 6/6 windows, reset every 5 s, Smart Turn > 0.5, 0.3 s and 3 s waits, 1.0 s pre-roll, early recognition, interrupt rule (0.4 s and 2 words)
- [x] `ListenerTests` ported with `FakeModels`; every timing assertion holds to the window
- [x] `ListeningLoop` actor and streams; `FixtureSpeechTests` with the real models (skipped without fixtures or models)

### Benchmark (Phase 0 spike 2)
- [x] `SpeechBench`: Parakeet against SpeechAnalyzer on speechy's clean clips: latency, rough WER, and the failure cases noted in research §4
- [x] Results in `docs/research/listening.md` (an added section), with the decision restated: Parakeet now, SpeechAnalyzer only if the scenario suite says so later

### Changed while building

| Planned | Built | Why |
|---|---|---|
| Manifest in `Resources/models/` | `Sources/SpeechModels/Models/manifest.json` | It ships in the `SpeechModels` resource bundle with the two small models, so `ModelStore` reads it with `Bundle.module`. |
| Parakeet in `…/Models/parakeet/` | `…/Models/parakeet-tdt-0.6b-v3-int8/` | The folder says which export and quantisation it holds. |
| Binary target `OnnxRuntime` | `onnxruntime` | It matches the module name in the xcframework's modulemap. |
| `ORT/` as several files | One file, `ORT/Ort.swift` | About 200 lines: a runtime, an owned input tensor, an output, names and a session. |
| Model calls cannot fail (C# exceptions) | `ListeningModels` methods `throw`, and `Listener.hear` rethrows | ONNX Runtime returns errors. `ListeningLoop` logs the error (no audio or words) and goes on with the next frame. |
| Listener takes PCM16 only | PCM16 or 16 kHz floats | The microphone side (plan 04) gives floats. A test shows both give the same events. |
| `SparkSpeaking` | `assistantSpeaking` | The name is Sosia's. |
| `SOSIA_TEST_MODELS=<path>` | `SOSIA_TEST_MODELS=1` | Tests load from the standard places (`ModelStore.standard()`), as the app does. |
| Fixtures copied into each test target | One `SpeechTestSupport` target | It is shared by both test targets, and also holds the real models behind a lock. |
| .NET `Random(seed)` | SplitMix64 with the same seeds | Swift has no seeded generator. Spark's tests don't depend on the exact values. |
| Fixture tests quote the words | They compare with `reference.json` | The clips stay on this Mac (some hold names), so no names are written into the repo. "Names come back…" became "a whole utterance with names comes back as Parakeet writes it". |
| `ListeningLoop` on the actor's default executor | On its own `DispatchSerialQueue` | Model calls take tens of milliseconds and would otherwise hold one of Swift's shared threads. |
| `tools/sim/` (speechy's scorer) | Moved to plan 05 | It is only needed by the scenario harness, which needs `AudioIO` and the Speaker. |
| Model calls can't fail (C# ends the call) | A failed model call drops the turn (`speechIgnored`), and the rest of the frame is still heard | No turn is left open with its audio growing, and time stays exact. The loop counts failures and logs them privately. |
| Size check at start-up | `ModelStore.verifyOnce()`: sizes always, SHA-256 once, remembered in `verified.json` by size and date | As research §7.2 asked: a file that changes is hashed again. |
| Benchmark on clean and noisy clips, and Spark's fixtures | speechy's 27 clean clips only | Mixing noise needs the scenario mixer, which comes with plan 05's harness. Spark's fixtures were timed in research §4.2. |
| — | `Resources/app/ThirdPartyNotices.md` and ONNX Runtime's licence files in `Contents/Resources/Licences/` | The licences need the notices to travel with the app. Parakeet is credited (CC-BY-4.0). |
| — | `SpeechBench` also times Smart Turn and Silero | These are release numbers: debug builds are about 25 times slower in the Swift feature code. |

### Results

- `swift test`: `AudioTests` (7), `TextRuleTests`, `ListenerTests` and `ListeningLoopTests` pass without models.
- `SOSIA_TEST_MODELS=1 swift test`: `ModelTests` and `FixtureSpeechTests` pass on the real models, within Spark's tolerances. Parakeet matches onnx-asr word for word on all five whole utterances.
- The app bundle carries `libonnxruntime.dylib` in `Contents/Frameworks`, and it loads at launch under the hardened runtime.
- Benchmark (release, `docs/research/listening.md` §8):
  - Parakeet: median 59 ms per pass, 5.2% word errors (1.4% without one empty fragment and one joined name).
  - SpeechAnalyzer: median 77 ms, 2.8% word errors.
  - Smart Turn: 51 ms. Silero: 0.08 ms.
  - Decision: Parakeet now.

### Close
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [x] Commit and push (no models, fixtures with names, or secrets staged)

## Code review — 2026-12-17, against c66e983

Three reviewers (Standards, Spec, Correctness). The port matches Spark's `Listener.cs` and the model code line by line,
and every SPEC §6.1 value matches. The findings were about the new error path, scripts, the bundle and tests.

### Fixes
- [x] [Correctness] A model error inside `speechStopped` left the turn open with no `stoppedAt`. It never ended, and its audio was never let go (`Listener.swift`, `ListeningLoop.swift`). Now the turn is dropped with `speechIgnored`, the rest of the frame is still heard, and the first error is thrown when the frame is done. Tests: `aModelThatFailsAtThePauseDropsTheTurnAndListeningGoesOn`, `aFailingModelIsCountedAndListeningGoesOn`.
- [x] [Correctness] An interrupted download left `*.part` in `Sources/SpeechModels/Models/`, where git and the app bundle would pick it up (`fetch-models.sh`). Now files are staged in a `mktemp` folder, hashed, then moved into place. `*.part` is git-ignored too.
- [x] [Correctness] A model that doesn't match its code trapped instead of throwing: an empty output, a joint output shorter than the vocabulary, or a batch that isn't 1 (`Parakeet.swift`, `SileroVad.swift`, `SmartTurn.swift`). `OrtOutput.withData` now checks the element type. New `first(_:)` and `copy(into:)` check counts and throw `OrtError`.
- [x] [Correctness] `vocab.txt` with Windows line endings was refused (`Parakeet.swift`). It now splits on any newline.
- [x] [Correctness] Library validation is off, and `@loader_path` was searched first (`build-app.sh`). `@loader_path` is now removed from the app binary.
- [x] [Correctness, Spec] No licence notices were shipped. `ThirdPartyNotices.md` and ONNX Runtime's `LICENSE` and `ThirdPartyNotices.txt` now go into `Contents/Resources/Licences/`.
- [x] [Correctness, Spec] Start-up checked sizes only. It now uses `verifyOnce()`, which hashes each file once and remembers it (see "Changed while building").
- [x] [Spec, Correctness] `ListeningLoop` took method calls, which have no order across tasks. It now takes one `AsyncStream<ListenerInput>` (audio, PCM, assistant speaking, mute), as research §1.6 asked.
- [x] [Spec] SPEC §6.1 wording: early recognition is on the second window of the pause (64 ms in, 128 ms before the stop), and 30 s is the longest single pass, not the longest turn (research §1.3). `Listener.swift`'s header says the same.
- [x] [Spec] Recorded the unrecorded changes: the input stream, the error path, the hash stamp, and the narrower benchmark.
- [x] [Spec] Warm-up noise was not seeded (`SpeechModelSet.swift`). It is now a fixed sequence.
- [x] [Standards] `ModelStore` had no tests without models. `ModelStoreTests` now covers places, missing, wrong size, wrong hash, the stamp and no manifest.
- [x] [Standards] Nothing checked that `ListenEvent.description` leaves the words out. `eventDescriptionsLeaveTheWordsOut` now does.
- [x] [Standards] The elapsed-milliseconds helper was written three times. There is now one `Duration.milliseconds`.
- [x] [Standards] `ms(_:)` and `milliseconds(since:)` were near-synonyms. The first is now `msOfAudio(_:)`.
- [x] [Standards] `Entry.place` was a string, so a typo silently meant Application Support. It is now `enum Place`, and a bad value fails to decode.
- [x] [Standards] The loop logged the error publicly, and it can hold a path with the home folder's name. It is now `.private`.

### Not fixing
- [Spec] Name restoration isn't tested on real Parakeet output: the fixture call has no vocabulary. The names it would need are names from the clips, and they don't belong in the repo. `TextRuleTests` covers the rules with neutral names, and `ModelTests` covers Parakeet's own words.
- [Spec] Commit the name-free `calendar` fixtures so the feature-parity tests run on a clean clone. The clips may be a real person's voice, so all fixtures stay local. Without them, `AudioTests` runs only the FFT and silence cases.
- [Spec] `ListenerTests.smartTurnHears…` should use "only one start". This is a false positive: the test has two stretches of speech, and Spark takes `All<SpeechStarted>()[0]` too.
- [Spec] Vocabulary terms containing `$`, and terms whose pattern fails to compile, behave differently from .NET. The vocabulary is a short list of names, and a bad term is dropped rather than crashing.
- [Spec] ICU and .NET regex classes differ (`\s` without `\v` and U+0085; `\w` on Mc, Me and Nl; `\b` around combining marks). None changes Parakeet's English output or any test. Recorded here for whoever widens the languages.
- [Spec] The benchmark ran clean clips only, and there is no Core ML build. It moves to plan 05, with the noise mixer; the CoreML execution provider was timed in research §3.5.
- [Correctness] Frames should reach the loop from one consumer. This is now the input stream; how the audio pump feeds it is plan 04's job.
- [Correctness, Spec] SPEC §9's 0.4 s barge-in target against Spark's interrupt-at-the-pause rule. This is an exact port, as SPEC §6 requires. Faster barge-in is research §4.3's later change, measured on the suite (plan 05).
- [Standards] The sample rate written as `16_000` many times; the `(text, ms)` tuple; the PCM-to-float conversion in three places; `SpeechModelSet` passing calls on; and `parakeetThreads`. These are judgement calls that keep the port line by line with Spark.

