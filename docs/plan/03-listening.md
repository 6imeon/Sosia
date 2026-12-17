# Plan 03: listening — speech models and Spark's listener in Swift

**Date:** 2026-12-17
**Status:** planned.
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
- Fallback: 1.31.1, published 2026-10-26.
- The app bundle gets the dylib in `Contents/Frameworks`, signed inside out. Library validation is off
  (plan 01).

## Models

| Model | File | Where |
|---|---|---|
| Silero VAD v6.1 | `silero_vad.onnx` | SwiftPM resource (`.copy("Models")`), fetched, git-ignored |
| Smart Turn v3.2 | `smart-turn-v3.2-cpu.onnx` | SwiftPM resource, fetched, git-ignored |
| Parakeet TDT 0.6B v3 int8 | encoder, decoder_joint, `vocab.txt` | `~/Library/Application Support/Sosia/Models/parakeet/` |

- `scripts/fetch-models.sh` copies the files from the local Spark folder when present. Otherwise it downloads
  them. Parakeet is pinned to commit `96a516af41686ac16739edcdf3f3292d8cab5789`; Spark's old pin returns 404.
- Every file is checked against `Resources/models/manifest.json` (name, size, SHA-256, URL).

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
  ListeningLoop.swift     actor: audio frames in → AsyncStream<ListenEvent> out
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
- [ ] `scripts/fetch-onnxruntime.sh`: download, check the hash, build the xcframework in `Vendor/` (git-ignored)
- [ ] `OnnxRuntime` `binaryTarget` and the `SpeechModels` dependency; `swift build` and `swift test` link it
- [ ] `Resources/models/manifest.json` with sizes, hashes and pinned URLs for all five files
- [ ] `scripts/fetch-models.sh`: copy from Spark when present, otherwise download; verify every hash
- [ ] `scripts/fetch-fixtures.sh`: copy Spark's fixtures into `Tests/Fixtures/local/` (git-ignored)
- [ ] `build-app.sh` copies the dylib into `Contents/Frameworks` and signs it first
- [ ] Add `com.apple.security.cs.disable-library-validation` to `Sosia.entitlements` (moved here from plan 01 by its review)
- [ ] Add an `@executable_path/../Frameworks` rpath to the app binary (`install_name_tool -add_rpath`) before signing

### SpeechModels
- [ ] `ORT` wrapper (environment, session options with 4 threads, tensors, run, errors), with a test that loads all three models
- [ ] `Audio/` port: Fft (or vDSP where it gives the same numbers), MelFilterbank, NemoFeatures, WhisperFeatures, Loudness (BS.1770)
- [ ] `AudioTests` ported and passing
- [ ] `SileroVad` (state carried, reset), `SmartTurn` (last 8 s with 0.7 s lead-in), `Parakeet` (TDT decode loop, vocabulary restore)
- [ ] `SpeechModelSet` load and warm-up; `ModelStore` paths and verification
- [ ] `ModelTests` ported, gated on `SOSIA_TEST_MODELS`, within Spark's tolerances

### Listener
- [ ] `SentenceEnd` (trail-off words, ellipsis rule), `Vocabulary` (restore, full-stop fix), `AudioHistory`, `ListenEvent`
- [ ] `TextRuleTests` ported (neutral words where the originals name things from Spark's domain)
- [ ] `Listener`, line by line from `Listener.cs`: thresholds 0.7 and 0.85, loudness gate, 6/6 windows, reset every 5 s, Smart Turn > 0.5, 0.3 s and 3 s waits, 1.0 s pre-roll, early recognition, interrupt rule (0.4 s and 2 words)
- [ ] `ListenerTests` ported with `FakeModels`; every timing assertion holds to the window
- [ ] `ListeningLoop` actor and streams; `FixtureSpeechTests` with the real models (skipped without fixtures or models)

### Benchmark (Phase 0 spike 2)
- [ ] `SpeechBench`: Parakeet against SpeechAnalyzer on speechy's clean clips: latency, rough WER, and the failure cases noted in research §4
- [ ] Results in `docs/research/listening.md` (an added section), with the decision restated: Parakeet now, SpeechAnalyzer only if the scenario suite says so later

### Close
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push (no models, fixtures with names, or secrets staged)
