# Research: the listening side (mic audio → turn text)

**Date:** 2026-12-17
**Status:** research done, with a working spike. ONNX Runtime from Swift is proven on this Mac: all three models match Spark's reference outputs. Apple's SpeechAnalyzer was benchmarked on the same clips. Ready to plan.
**Covers:** SPEC §3.2, §4, §5 (`SpeechModels`, `Listener`), §6.1, §9, §12, §13 Phase 0 item 2. The port of Spark's `Listening/`, `Models/` and `Audio/`, ONNX Runtime packaging, SpeechAnalyzer as an alternative, the tests to port, the scenario harness, and where the model files live.

Spark means Spark (the owner's own project), `~/Downloads/Spark/backend/src/Spark.Speech/`. Line numbers refer to those files.

## Summary

- **The behaviour to port is small and exact.** `Listener.cs` is 305 lines. It has a four-state voice detector, a turn object and a handful of sample-counted timers. Every SPEC §6.1 value matches the code. Three SPEC wordings are loose (§1.3): early words fire 64 ms into the pause (not 50 ms); "longest turn 30 s" is really "longest single recognition pass"; and the "quiet follow-on" rule is not a separate rule.
- **ONNX Runtime from Swift works.** A Swift spike called the official C API and loaded all three models. Results against Spark's references: Silero within 4.9 × 10⁻⁸ per window; Smart Turn 0.99013 against a reference of 0.99013; Parakeet gave exactly the reference words. Warm times on the M3 Pro: Silero 0.09 ms per window, Smart Turn 37 ms, Parakeet 63 ms for a 2.6 s turn, 157 ms for 7.9 s and 612 ms for 29 s (§3.4).
- **Microsoft's Swift package is gone.** `microsoft/onnxruntime-swift-package-manager` returns 404 on GitHub and on the Swift Package Index today. Its last release was 1.20.0 (November 2024). Use the official **ONNX Runtime 1.32.0** macOS arm64 release instead: published **2026-11-13** (34 days ago), SHA-256 `8ddca23f…c043`. Wrap it as a local `.xcframework` `binaryTarget`. This works with `swift build` and `swift test` (verified).
- **The CoreML execution provider is not worth it** for these int8 models. The Parakeet encoder took 110 ms against 57 ms on the CPU, plus 3.2 s to load (§3.5).
- **The Parakeet download pin in Spark is stale.** Commit `8f23f0c…` of `istupakov/parakeet-tdt-0.6b-v3-onnx` now returns 404. The repository was re-uploaded on 12–17 December 2026 with different int8 files. The exact files Spark tested are still served at commit `96a516af41686ac16739edcdf3f3292d8cab5789`; all four hashes were checked (§7).
- **SpeechAnalyzer is a real contender but not a drop-in.** On this Mac, `SpeechTranscriber` (en-GB, already installed) transcribed whole clips in 33–110 ms after the last sample, or about 90–120 ms including setup. Its rough WER on speechy's 27 clean clips was 3.3% (simple normaliser). But its punctuation breaks the finished-sentence rule: it wrote "Can you draft a reply to?" for a cut fragment, which would end the turn early. It also heard "mm-hm" as "And then." (two words, which would count as an interrupt) (§4).
- **Tests:** five Spark test files carry over; `CallEndpointTests` does not. The fixtures are 0.9 MB and go into the test target as a copied resource folder. The real-model tests are skipped unless a models path is set (§5).
- **Harness:** speechy's scorer reads only `result.json` and `events.jsonl`. A Swift harness that writes those two files in the same shape can be scored by `score.py` unchanged (§6).

## 1. Exact behaviour to port

### 1.1 The pieces

| File | Lines | What it does |
|---|---|---|
| `Listening/Listener.cs` | 305 | The state machine. One instance per conversation. Not thread-safe; called from one loop. |
| `Listening/SentenceEnd.cs` | 36 | `ReadsFinished(text)`: the finished-sentence rule and the 39 trail-off words. |
| `Listening/Vocabulary.cs` | 45 | Restores configured names after recognition, and Q1–Q4. |
| `Listening/AudioHistory.cs` | 37 | A growable float buffer addressed by absolute sample number. It forgets the oldest samples in chunks of 1 s or more. |
| `Listening/ListenEvent.cs` | 52 | Seven events, each with `AtMs` (call audio time), plus `TurnEndReason`. |
| `Listening/IListeningModels.cs` | 22 | The model seam: `NewVoiceDetector()`, `TurnFinished(audio) -> Float`, `Transcribe(audio) -> String`; `IVoiceDetector.Confidence(window)`, `Reset()`. |
| `Audio/Loudness.cs` | 65 | The BS.1770 loudness gate, used directly by `Listener` (line 158). |

### 1.2 Settings: code against SPEC §6.1

All constants are in `Listener.cs` lines 23–45. Samples are at 16 kHz.

| Setting | Code | Samples | SPEC §6.1 | Match |
|---|---|---|---|---|
| Window | `Window = 512` | 512 (32 ms) | 512, 32 ms | yes |
| Speech confidence | `Confidence = 0.7f` | | 0.7 | yes |
| While the assistant speaks | `ConfidenceWhileSparkSpeaks = 0.85f`; the detector is not reset | | 0.85, no reset | yes |
| Loudness gate | `MinVolume = 0.6`, `VolumeSmoothing = 0.2`, block 400 ms (`Loudness.Block` = 6,400) | | 0.6, 400 ms, 0.2 | yes |
| Start / stop | `StartWindows = 6`, `StopWindows = 6` | 3,072 each (192 ms) | 6 windows, about 0.2 s | yes |
| Detector reset | `SileroResetEvery = 5 * SampleRate` | 80,000 | every 5 s | yes |
| Smart Turn lead-in | `TurnPreRoll = SampleRate * 7 / 10` | 11,200 | 0.7 s | yes |
| Smart Turn window | `TurnWindow = 8 * SampleRate` | 128,000 | last 8 s | yes |
| Finished above | `FinishedAbove = 0.5f`, strict `>` | | above 0.5 | yes |
| Audio kept for words | `WordsPreRoll = SampleRate` | 16,000 | 1.0 s | yes |
| Early words | `EarlyWordsAfter = SampleRate * 5 / 100` | 800 | 0.05 s | see 1.3 |
| Keep words after | `KeepWordsAfter = 10 * SampleRate` | 160,000 | 10 s | yes |
| Longest pass | `MaxWords = 30 * SampleRate` | 480,000 | "longest turn 30 s" | see 1.3 |
| Finished-sentence wait | `FinishedSentenceWait = SampleRate * 3 / 10` | 4,800 | 0.3 s | yes |
| Hard end | `HardEnd = 3 * SampleRate` | 48,000 | 3 s | yes |
| Interrupt time | `InterruptAfter = SampleRate * 2 / 10` | 3,200 after Listening began | 0.4 s of speech in all | yes (0.2 s to start plus 0.2 s) |
| Interrupt words | `InterruptMinWords = 2` | | 2 | yes |
| Parakeet threads | `SpeechOptions.ParakeetThreads = 4`; Silero and Smart Turn 1 each; inter-op 1; sequential; `ORT_ENABLE_ALL` | | 4 | yes |
| Padding | `Parakeet.Transcribe` cuts exact zeros at both ends; under 1,600 samples (100 ms) returns `""` | | no trailing zeros | yes |
| Warm-up | `SpeechModels.Load`: Parakeet on noise at 0.5, 1, 1.5, 2, 2.5, 3, 4, 5, 6 and 8 s; Smart Turn once; Silero once | | 0.5–8 s | yes |

`appsettings.json` sets only `ModelsPath` (`/models`) and a four-name `Vocabulary`. The names are specific to Spark's domain; Sosia should start with an empty list in its settings. `MaxCalls`, `Idle` and `MaxCall` belong to Spark's server and do not apply.

These match the speechy `fast` profile (`~/Downloads/speechy/config/profiles/fast.yaml`): `vad` 0.7 / 0.2 / 0.2 / 0.6; `turn.stop_secs` 3.0, `finished_sentence_secs` 0.3, `max_duration_secs` 8; `interruptions` 2 words, 0.4 s, 0.85; `stt.early_secs` 0.05, `trailing_silence_secs` 0.

### 1.3 SPEC wording to correct

1. **Early words are later than 0.05 s.** They fire on the first window where `now - pauseAt >= 800`. `pauseAt` is the start of the first silent window (`now - Window`, line 182), so this is the second window of the pause: 64 ms in, and 4 windows (128 ms) before the stop is confirmed. The test `Words_are_sent_0_15_s_before_the_stop…` asserts exactly that: "four windows before the stop". SPEC says "about 150 ms before"; the true figure is 128 ms.
2. **"Longest turn 30 s" means the longest single recognition pass.** A turn has no length limit. Past 30 s of unbroken speech, the words so far are recognised and kept (`KeepWords`), and recognition starts again from that point. A turn longer than 10 s keeps its words at the next pause in the same way. The 30 s pass costs about 612 ms on this Mac (§3.4).
3. **The "quiet follow-on" rule (SPEC §3.2) is not a separate rule in the code.** The behaviour comes from the turn staying open during its wait (0.3 s or 3 s after the stop). Speech that starts in that time rejoins the same turn, and the whole turn is recognised again. There is nothing extra to port.

Spec §4.2 sizes also need small corrections (§7.1).

### 1.4 The state machine (`Step`, lines 149–209)

Each 512-sample window runs these steps in this order:

1. `now = audio.End` (samples heard, excluding muted time). Get Silero's confidence for the window.
2. If `now - sileroSince >= 80,000`, reset the detector and set `sileroSince = now`. The reset comes **after** scoring the window, and it happens mid-speech too. `sileroSince` starts at 0 and is changed only here; `Mute` resets the detector but does not touch it.
3. Loudness level of the last 6,400 samples. It is 0 until 6,400 samples have been heard. Then `volume += 0.2 * (level - volume)`, starting from 0 and updated every window.
4. `speech = confidence >= threshold && volume >= 0.6` (both `>=`).
5. VAD transitions: Quiet→Starting on speech; Starting→Quiet on silence; Speaking→Stopping on silence; Stopping→Speaking on speech. The counters count windows spent in Starting or Stopping, **including the first**. So the sixth consecutive speech window makes it Speaking, and the sixth silent window makes it Quiet.
6. Edge actions:
   - into Speaking from Starting: `SpeechStarted(now)`;
   - Speaking→Stopping: `pauseAt = now - 512`;
   - Stopping→Speaking: drop `pauseAt` and the early words;
   - into Quiet from Stopping: `SpeechStopped(now)`.
7. While Stopping, with no early words yet and a `wordsFrom`, once 800 samples are past `pauseAt`: run early recognition from `wordsFrom` to `now`.
8. While Speaking, if `longEnoughAt` has been reached, set `longEnough`.
9. While Speaking, if `now - wordsFrom >= 30 s` and `HeardWords(...)` passes, call `KeepWords`.
10. If the turn has `StoppedAt`, the VAD is **Quiet or Starting** (a blip that hasn't become speech doesn't hold the turn), and `now - StoppedAt >= Wait`: end the turn. The reason is `.silence` if `Wait == HardEnd`, else `.finishedSentence`.
11. Audio retention: `keep = min(wordsFrom ?? now, now - 0.7 s)`; with a turn, also `min(keep, max(turn.Start, now - 8 s))`; then `ForgetBefore(max(0, keep))`.

`SpeechStarted(now)` (lines 211–222):

- Emit `speechStarted`.
- If there is no turn, create one with `Start = max(now - 0.7 s, audio.Start)`. It is **gated** if the assistant is speaking right now. Reset `longEnough`.
- `wordsFrom ??= max(now - 1 s, wordsDone, audio.Start)`. `wordsDone` stops a new turn from picking up the previous turn's audio.
- `turn.StoppedAt = nil`. If gated, `longEnoughAt = now + 3,200`.
- Note that `now` here is already 192 ms after the speech began (six windows). So "0.7 s before" and "1 s before" are measured from the event, not from the onset.

`SpeechStopped(now)` (lines 224–243):

- Emit `speechStopped`. Take the early words. Clear early words, `pauseAt` and `longEnoughAt`.
- If there is no `wordsFrom`, or `HeardWords(now, early ?? WordsOf(from, now))` fails, return. The early words cover up to the second silent window. When they exist, the last 128 ms are not recognised again.
- Smart Turn on `audio[max(turn.Start, now - 8 s) ..< now]`. This includes the 192 ms of confirmed silence. Emit `turnDecision`.
- If the probability is above 0.5, end the turn (`.smartTurn`). Otherwise set `StoppedAt = now` and `Wait = ReadsFinished(turn.Text) ? 4,800 : 48,000`. Then, if `now - from >= 10 s`, call `KeepWords`.

`HeardWords(now, words)` (lines 250–268): this is the interrupt gate.

- If the turn is gated and either `!longEnough` or the turn has fewer than 2 words: emit `speechIgnored`, forget the turn and return false.
- Otherwise clear the gate, count an interruption and emit `interrupted`.
- Then `Latest = words`. Emit `words` with the **whole turn text** (`Kept` and `Latest` joined with spaces, empties skipped), but only if that text is not empty. It returns true even when the text is empty: Smart Turn still runs, and an empty turn ends silently (`EndTurn` emits nothing and doesn't count it).

Other subtleties a port could get wrong:

- **Gating is fixed when the turn is created.** If the assistant stops speaking mid-utterance, the turn is still gated (test `The_gate_holds_…`). `SparkSpeaking(true)` also clears `longEnough`.
- **The interrupt is only decided at a pause.** `HeardWords` runs at the stop, or at the 30 s pass, never while speech continues. That is why barge-in takes about 1.4 s (SPEC §3.1). Port this as it is first; the faster barge-in in SPEC §6.3 is a later, separately tested change.
- **`Ms(sample) = sample * 1000 / 16000`** uses integer division. Event times are whole milliseconds rounded down.
- **`Hear` converts with `pcm / 32768f`** and accepts frames of any length (test `Frames_of_any_size…` uses 7, 512 and 4,096). Muted audio is dropped before windowing, so `Heard` doesn't count it. `Mute(true)` clears the partial window, the turn, the early words and the VAD state, resets the detector and sets `wordsDone = audio.End`.
- **`AudioHistory.Range` throws** if a range isn't held. Treat that as a programming error (`precondition`). `ForgetBefore` drops nothing until at least 16,000 samples can go. It starts with room for 64,000 samples and doubles as needed (a 30 s pass needs about 480,000).
- **Time is samples heard, not the clock.** The `Words.Ms` and `TurnDecision.Ms` fields are wall-clock model times, for logs only.
- **Regexes.** `SentenceEnd` uses `(?<![.…])[.?!]["')\]]*$` and `[a-z']+` on lower-cased text. `Vocabulary` uses `(?<!\w)…(?!\w)` with `IgnoreCase`, and the quarter rule is `(?<!\w)Q[\s\-]?(?i:(one|two|three|free|four))(?!\w)`. The `Q` is case-sensitive, but the number word isn't.
  - In Swift, use `NSRegularExpression` (ICU) or Swift `Regex` with `.wordBoundaryKind(.simple)`. Swift `Regex` uses Unicode default word boundaries by default, which differ from .NET's `\b`. That matters for the Parakeet spacing rule (§2.3).
  - .NET's `$` also matches before a final `\n`. Trim first, as the C# does.
  - An acronym is a single word of at most 6 characters, all ASCII capitals. It matches dotted (`p.c.g.`), spaced or run-together forms. Its last dot is kept only in the dotted form.

### 1.5 Events

| Event | Fields | When |
|---|---|---|
| `speechStarted` | `atMs` | 192 ms after speech begins |
| `speechStopped` | `atMs` | 192 ms of silence |
| `words` | `atMs`, `text` (the whole turn so far), `ms` (recogniser time) | at each pause or 30 s pass that has words |
| `turnDecision` | `atMs`, `finished`, `probability`, `ms` | at each pause with a live turn |
| `turnEnded` | `atMs`, `text`, `reason` (`smartTurn`, `finishedSentence`, `silence`) | end of turn, if the text isn't empty |
| `interrupted` | `atMs` | a gated turn passes the gate |
| `speechIgnored` | `atMs` | a gated turn fails the gate |

Typical orders, from `ListenerTests`:

- Plain turn: `speech_started`, `speech_stopped`, `words`, `turn_decision`, `turn_ended`.
- Interrupt: `speech_started`, `speech_stopped`, `interrupted`, `words`, `turn_decision`, `turn_ended`.

### 1.6 Threading and time

- Spark runs one `Listener` per WebSocket. `Hear` runs inline on the receive loop, and the models run synchronously inside it. Events are collected into a list and sent after each message. Control messages (`spark_speaking`, `mute`) are processed in the same order as the audio (`CallEndpoint.cs` lines 48–85).
- **For Swift:** make `Listener` a plain `final class`, not `Sendable`, confined to one serial executor. For example, an actor whose `unownedExecutor` is a `DispatchSerialQueue` with user-initiated QoS, so blocking ONNX calls don't hold a cooperative-pool thread.
  - Feed it one `AsyncStream` of `enum ListenerInput { case audio([Int16]), assistantSpeaking(Bool), mute(Bool) }`. Then speaking and mute changes land at the same audio position every run. That is what makes the harness and the tests deterministic.
  - Events go out on an `AsyncStream<ListenEvent>`.
  - The real-time audio callback only copies samples into the stream.
- A model call can block for up to about 0.6 s (the 30 s Parakeet pass). Audio queues meanwhile. Decisions don't change, because time is counted in samples, but the wall-clock delay grows.

## 2. Models and features

### 2.1 Tensors (verified by the spike)

| Model | Inputs | Outputs | State |
|---|---|---|---|
| Silero VAD v6.1 (`silero_vad.onnx`) | `input` f32 [1, 576] (the last 64 samples of the previous window, then 512 new); `state` f32 [2, 1, 128]; `sr` i64 scalar [] = 16000 | `output` f32 [1, 1]; `stateN` f32 [2, 1, 128] | Copy `stateN` into `state`, and the window's last 64 samples into the context, after every run. `Reset` zeroes both. One detector per listener. |
| Smart Turn v3.2 (`smart-turn-v3.2-cpu.onnx`, int8) | `input_features` f32 [1, 80, 800] | `logits` f32 [1, 1]. Despite the name it is already a probability: the graph ends in a sigmoid. | none |
| Parakeet encoder (`encoder-model.int8.onnx`) | `audio_signal` f32 [1, 128, frames]; `length` i64 [1] | `outputs` f32 [1, 1024, T] (T is about frames / 8); `encoded_lengths` i64 [1] | none |
| Parakeet decoder-joint (`decoder_joint-model.int8.onnx`) | `encoder_outputs` f32 [1, 1024, 1]; `targets` **i32** [1, 1]; `target_length` **i32** [1]; `input_states_1`, `input_states_2` f32 [2, 1, 640] | `outputs` f32 [8193 token logits + 5 duration logits]; `output_states_1`, `output_states_2` | Keep the states only when the token is not blank. |

### 2.2 TDT greedy decoding (`Parakeet.cs` lines 69–110)

- The vocabulary is read from `vocab.txt`, one `<token> <id>` per line: 8,193 entries, with `<blk>` = 8192. Each `▁` becomes a space.
- Start with `t = 0`, `emitted = 0` and zero states. While `t < valid` (`valid = min(encoded_lengths, T)`):
  - Take column `t` (strided: `encoded[d * T + t]`).
  - `target` = the last token, or blank if there is none yet.
  - Run the decoder. `token` = argmax of the first 8,193 values; `step` = argmax of the last 5.
  - If the token is not blank, keep the new states, append the token and increment `emitted`.
  - If `step > 0`, advance `t` by `step` and reset `emitted`. Else, if the token is blank or `emitted == 10`, advance `t` by 1 and reset `emitted`.
- The C# `ArgMax` keeps the first maximum on ties (strict `>`). Do the same.
- Text: join the tokens, then apply onnx-asr's spacing rule `\A\s|\s\B|(\s)\b`. Only `(\s)\b` keeps its space, so the effect is to remove a leading space and any space not followed by a word character. In Swift: drop a leading space, then `NSRegularExpression("\\s\\B")` → `""`. That reproduced the reference text exactly. The listener then trims and applies `Vocabulary.Restore`.
- Before all this, `Transcribe` cuts exact zeros at both ends and returns `""` for under 1,600 samples. speechy measured why: Parakeet normalises its features over the whole clip, so a dead-silent tail after noisy speech costs words. Keyboard noise at 10 dB went from 5.7% WER with no padding to 13.3% with 0.2 s of padding (`speechy/docs/IMPLEMENTATION_PLAN.md` §6.6).

### 2.3 Features

| | NeMo (Parakeet) `NemoFeatures.cs` | Whisper (Smart Turn) `WhisperFeatures.cs` |
|---|---|---|
| Input | the turn's audio, any length of at least 2 frames | exactly 8 s; a shorter turn is **left**-padded with zeros, a longer one keeps its last 8 s |
| Pre-processing | pre-emphasis 0.97 (`y[0] = x[0]`) | normalise over all 128,000 samples: `(x - mean) / sqrt(var/N + 1e-7)`, with the padding included |
| Frames | 512-point FFT; hop 160; `frames = samples / 160` (rounded down); centred with **256 zeros** each side | 400-point FFT; hop 160; centred with **reflect** padding (edge not repeated); 801 frames, the last dropped, so 800 |
| Window | symmetric Hann of 400 (`N-1` denominator) placed at offset 56 in the 512 frame | periodic Hann of 400 (`N` denominator) |
| Mel | 128 Slaney filters, 0–8,000 Hz, on 257 bins | 80 Slaney filters, 0–8,000 Hz, on 201 bins |
| Log | `ln(mel + 2⁻²⁴)` | `log10(max(mel, 1e-10))`, floored at (max − 8), then `(x + 4) / 4` |
| Normalise | per mel over the clip: mean, and std with **`frames − 1`**, plus 1e-5 **on the std** | none further |
| Layout | [128, frames], mel by mel | [80, 800], mel by mel |

Everything is computed in `Double` and stored as `Float`. `MelFilterbank.Slaney` builds librosa's `norm="slaney"` filters, linear below 1 kHz and logarithmic above. It was checked against onnx-asr's stored `nemo128` bank to within 3 × 10⁻⁸ (Fixtures README).

`Loudness.Level` filters each 400 ms block **from rest** with libebur128's two K-weighting biquads at 16 kHz, in direct form I. Then `lufs = -0.691 + 10·log10(mean square)`. It returns 0 if the result is NaN or below −70; otherwise `clamp((lufs + 110) / 100, 0, 1)`. So 0.6 is about −50 LUFS.

### 2.4 Accelerate

| Piece | Replace with vDSP? |
|---|---|
| 512-point FFT (NeMo) | Yes. `vDSP_DFT_zrop_CreateSetupD` (double, real) accepts 512 (verified). |
| 400-point FFT (Whisper) | **No.** vDSP's DFT accepts only lengths f·2ⁿ with f ∈ {1, 3, 5, 15}. 400 = 25·16 is refused (verified: `vDSP_DFT_zrop_CreateSetupD(nil, 400, …)` and the complex variant both return nil). Either port Spark's mixed-radix `Fft.cs` (107 lines, already tested against a direct DFT), or compute the 201-bin DFT as one matrix product (`cblas_dgemm`, [800 × 400] · [400 × 402]). |
| Mel filters | Optional: `vDSP_dotprD` per filter, or one `cblas_dgemm`. |
| Means and variances | `vDSP_meanvD` is fine. Do **not** use `vDSP_normalizeD` for NeMo: it divides by N, and NeMo uses N−1 and adds 1e-5 to the std. |
| Logs | `vvlog`, `vvlog10` (vForce). |
| Loudness | Keep the plain loop. It is about 13,000 multiply-adds per window, and filtering from rest is easy to get wrong with `vDSP_biquad` setups. |

Recommendation: port the plain `Double` code first and prove it with the ported tests. Swap in vDSP only where a measurement says so. The models themselves take 37–600 ms, so feature code is unlikely to be the bottleneck. This was not measured; the spike fed the stored reference features to the models.

### 2.5 Warm-up and memory

- Loading in the spike: Silero 23 ms, Smart Turn 21 ms, Parakeet encoder **464 ms on 1.32.0 against 974–997 ms on 1.31.1** (file cache warm, run twice each), decoder 11 ms.
- The first encoder run at a new length was no slower than later runs on this Mac (59 against 57 ms). speechy measured 0.6–1.7 s cold on Linux. Keep Spark's warm-up anyway: it is cheap, and it pages the weights in before the first turn.
- Spark's warm-up noise comes from .NET `Random(0)`, which Swift can't reproduce. Any fixed-seed noise at ±0.01 will do.
- Peak resident memory in the spike, with all three models loaded: 1.03 GB after a 2.6 s pass, 1.09 GB after 7.9 s and 1.39 GB after 29 s. That is in line with SPEC's "about 1.5 GB".

## 3. ONNX Runtime from Swift

### 3.1 Packaging options (checked today)

| Option | State on 2026-12-17 | Verdict |
|---|---|---|
| `microsoft/onnxruntime-swift-package-manager` | `api.github.com/repos/...` 404; `github.com/...` 404; Swift Package Index 404. The last release recorded elsewhere is 1.20.0 (2024-11-27). | Not usable. |
| CocoaPods archives (`download.onnxruntime.ai/pod-archive-onnxruntime-c-*.zip`) | TLS certificate does not match the host (curl error 60) | Not usable. |
| Community forks named `onnxruntime-swift-package-manager` | Several, none forked from Microsoft on GitHub, unknown binaries | Do not use (supply chain). |
| **Official GitHub release, `onnxruntime-osx-arm64-<v>.tgz`** | Present for every release. Contains `libonnxruntime.<v>.dylib` (arm64, linked with CoreML, Metal and others) and the C headers. | **Use this.** |

### 3.2 Version to pin

| Version | Published (GitHub API) | Age today | Tarball SHA-256 (published digest = measured) | Tarball / dylib |
|---|---|---|---|---|
| **1.32.0** (recommended) | 2026-11-13T09:36:22Z | 34 days | `8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043` | 38.7 MB / 47.6 MB |
| 1.31.1 (fallback; the version Spark ran) | 2026-10-26T19:29:51Z | 52 days | `2e1344a1926ee50eb25b38153cb6992c3567515aef0e677a1a520a1798896d6f` | 36.9 MB / 44.8 MB |

Both give identical results on all three models (§3.4). 1.32.0 loads the Parakeet encoder twice as fast; its release notes mention faster session initialisation on large graphs. The C API version for 1.31.1 is `ORT_API_VERSION 31`.

The dylib is arm64 only and ad-hoc linker-signed. Under the hardened runtime it needs either the same signing identity as the app or `com.apple.security.cs.disable-library-validation` (see `docs/research/app-shell.md` §2.4). Microsoft publishes no static macOS build. A static or minimal build from source is possible but would mean a CMake build of ONNX Runtime; not worth it for the prototype.

### 3.3 How to wrap it (verified)

1. `scripts/fetch-onnxruntime.sh`:
   - download the release tarball from `github.com/microsoft/onnxruntime/releases/download/v1.32.0/`;
   - check the SHA-256 above;
   - copy `libonnxruntime.1.32.0.dylib` to `libonnxruntime.dylib` and run `install_name_tool -id @rpath/libonnxruntime.dylib`;
   - copy every top-level `onnxruntime_*.h` and `.inc` plus `coreml_provider_factory.h` into `Headers/`, with a `module.modulemap` (`module onnxruntime { header "onnxruntime_c_api.h" … export * }`). All the headers are needed: `onnxruntime_c_api.h` includes `onnxruntime_error_code.h`;
   - run `xcodebuild -create-xcframework -library libonnxruntime.dylib -headers Headers -output Vendor/onnxruntime.xcframework`.
2. `Package.swift`: `.binaryTarget(name: "onnxruntime", path: "Vendor/onnxruntime.xcframework")`, then `import onnxruntime` in Swift.
3. Git-ignore `Vendor/onnxruntime.xcframework` (47 MB); the script recreates it.
4. `swift build` copies the dylib next to the products, and `swift test` finds it. An executable needs an rpath: `@executable_path/../Frameworks` in the app, or `-Xlinker -rpath -Xlinker @executable_path` for a command-line tool. The app script copies the dylib to `Contents/Frameworks/` and signs it before the app.
5. Ship `ThirdPartyNotices.txt` and the MIT `LICENSE` from the tarball.

This was built and run in the scratchpad: the spike as a SwiftPM executable, and a Swift Testing target calling `OrtGetApiBase()`. Note that `.macOS(.v26)` needs tools version 6.2.

The C API is a struct of optional function pointers (`api.Run!(…)`). A thin Swift wrapper is about 150–200 lines: `OrtEnvironment`, `OrtSession(path:threads:)`, `OrtTensor` from `[Float]`, `[Int32]` or `[Int64]`, and `run(inputs:outputs:)`. Each call returns an `OrtStatus*`; turn it into a thrown error.

### 3.4 Spike results (M3 Pro, macOS 26.6.2, Swift 6.4, CPU)

Code: `/private/tmp/claude-501/s/498792260002/scratchpad/listening/spike/main.swift`. Inputs: Spark's fixtures. Smart Turn and Parakeet were fed the stored reference features (`calendar.whisper`, `calendar.nemo`), so feature code was not part of this test.

| Check | 1.31.1 | 1.32.0 | Reference |
|---|---|---|---|
| Silero, 82 windows of `calendar.pcm`, worst difference | 4.86e-08 | 4.86e-08 | Pipecat 1.12.0 per window; Spark's test allows 1e-3 |
| Silero per window, p50 / max | 0.104 / 0.79 ms | 0.088 / 0.63 ms | |
| Smart Turn, `calendar` | 0.99013 | 0.99013 | 0.99013 (allowed ±5e-3) |
| Smart Turn per run, p50 | 37.1 ms | 38.9 ms | speechy measured 40–76 ms |
| Parakeet, `calendar` (2.64 s) text | exact | exact | "What is on my calendar tomorrow morning?" |
| Parakeet 2.64 s: encoder + decoder (22 joint calls), warm | 56 + 6 ms | 57 + 6 ms | SPEC: 68–100 ms per turn |
| Parakeet 7.92 s (features tiled 3×) | | 143 + 13 ms | |
| Parakeet 29.0 s (features tiled 11×) | | 568 + 44 ms | |

The tiled runs only measure time; their audio isn't real.

### 3.5 CoreML execution provider

Measured on 1.32.0 with `OrtSessionOptionsAppendExecutionProvider_CoreML(opts, 0)` on the encoder:

- load 3,248 ms (against 464);
- first run 532 ms;
- warm 110 ms (against 57);
- same text.

The int8 graph partitions badly, so most of it falls back to the CPU with copies in between. **Don't use it.** A Core ML conversion of Parakeet (fp16, the ANE) is a separate project that would also need the decoder loop reworked; it is not needed to meet SPEC §9.

## 4. Apple SpeechAnalyzer (macOS 26)

### 4.1 API

Taken from Apple's documentation JSON, `developer.apple.com/tutorials/data/documentation/speech/<symbol>.json`.

- `SpeechAnalyzer(modules:options:)` runs modules: `SpeechTranscriber` (general speech to text), `DictationTranscriber` (the older dictation models), `SpeechDetector` (VAD). All are macOS 26.0.
- Input is an `AsyncSequence` of `AnalyzerInput(buffer:)`. The best format, from `SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:)`, is **16 kHz mono Int16** on this Mac: the same as the listener's input.
- Results are an `AsyncSequence` per module, with `isFinal`, volatile results (`.volatileResults`), `.fastResults`, alternatives and time ranges.
- Control: `finalize(through:)`, `cancelAnalysis(before:)`, `finalizeAndFinishThroughEndOfInput()` and `prepareToAnalyze(in:)` (preheat). `SpeechAnalyzer.Options.ModelRetention` keeps models loaded.
- Assets are system-managed (`AssetInventory`) and shared between apps. On this Mac, `SpeechTranscriber.isAvailable` is true and the installed locales include en-GB and en-US, so nothing needed downloading.
- `AnalysisContext.contextualStrings` biases recognition towards given words; Apple documents it with `DictationTranscriber`. The convenience providers (`AssetInputSequenceProvider`, `CaptureInputSequenceProvider`, `AnalyzerInputConverter`) are **macOS 27.0**, so not available on this Mac (26.6.2); convert with `AVAudioConverter`.
- Running from a plain command-line tool needed no permission prompt here. Inside the signed app it may need `NSSpeechRecognitionUsageDescription` (not verified).

### 4.2 Measured on this Mac

Bench: `/private/tmp/claude-501/s/498792260002/scratchpad/listening/sa/bench.swift`. Setup:

- `SpeechTranscriber(locale: en-GB, preset: .transcription)`, a new analyzer per clip, `prepareToAnalyze`.
- Input: 1 s of silence, the clip, then 0.2 s of silence, fed in 20 ms buffers as fast as possible.
- Timed from the last buffer to the final result, three runs per clip.

| Clips | Time after the last sample | Including setup and feeding |
|---|---|---|
| Spark fixtures, 1.25–4.08 s | 33–91 ms | 88–117 ms (warm), 203 ms for the very first |
| speechy clips, 0.45–3.86 s | 31–110 ms (about 28 ms per second of audio) | not measured per clip |

Accuracy, against each clip's `.txt` (lower case, punctuation stripped; simpler than speechy's `normalize`): **7 word errors in 210 words (3.3%)** over speechy's 27 clean clips. Most are format, not hearing:

- "4" for "four": speechy's normaliser would count that as right.
- "Whales" for "Wales", and "Bass" for "Bath".
- "Make some…" for "some…" (the start of a cut clip).
- "mm-hm" heard as "And then." (2 of 2 words wrong).

speechy's own Parakeet benchmark was 2.4% on 38 clips of the core suite, including noisy ones. The numbers are not directly comparable.

On Spark's fixtures, SpeechAnalyzer:

- matched the whole-utterance reference for `calendar`, `okay` and `stop`, and wrote "3" for "three" in `meeting`, with both proper names right;
- ended both cut fragments with a mark: "I need the budget numbers for the." and "Can you draft a reply to?".

### 4.3 Can it replace Parakeet?

**Not as a drop-in, but it is close enough to be worth the full comparison.**

- Speed is comparable: about 90–120 ms per pass with a fresh analyzer, against about 65–160 ms for Parakeet at 2.6–7.9 s. Memory and disk are much better: 670 MB less to download, and the model runs outside our process (assumed, not measured).
- **The punctuation differs.**
  - SpeechAnalyzer puts a `?` on an unfinished fragment. `SentenceEnd.ReadsFinished` trusts `?`, so the turn would end 0.3 s after a mid-sentence pause. That is a false cut-off, the error speechy tuned hardest against.
  - A trailing `.` after "the" is handled (trail-off word).
  - Fix options: drop the `?`/`!` shortcut when the last word is a trail-off word, or rely on Smart Turn alone with SpeechAnalyzer. Either is a behaviour change that must go through the suite.
- **Backchannels.** "mm-hm" came back as two words, which passes the 2-word interrupt gate.
- **Numerals.** "3" for "three". That is fine for Claude, but `Vocabulary`'s quarter rule ("Q three" → Q3) and any spoken-number logic assume words.
- **A streaming mode is possible later.** Volatile results while speaking could give early words and faster barge-in (SPEC §6.3). That would be a different listener design, not a swap.

### 4.4 How to benchmark properly (SPEC §13 Phase 0, item 2)

1. Put both recognisers behind the same `Transcriber` protocol: `transcribe([Float]) async throws -> String`. SpeechAnalyzer uses a new analyzer per pass, kept warm with `ModelRetention`.
2. Clip level: run both on Spark's 7 fixtures and speechy's 27 clips, clean and mixed with speechy's noise at 20, 10 and 5 dB SNR. Score WER with speechy's own `normalize` and `jiwer` (copy `score.py`'s normaliser), and time each pass.
3. Listener level: run the core-v1 suite in the harness (§6) once with each recogniser. Compare false cut-offs, ignored backchannels, missed barge-ins and end-of-turn delay. This is the number that decides, because of the punctuation issue above.

## 5. Tests to port

### 5.1 Spark's test files (`~/Downloads/Spark/backend/tests/Spark.Speech.Tests/`)

| File | Tests | Needs models | Covers | Port? |
|---|---|---|---|---|
| `Fixtures.cs` | helpers | | fixture loading; `Tone` (220 Hz, `(short)(a·32767·sin)`, truncated); `Silence`; `Join`; `WithRoomNoise` (±10 LSB, `Random(7)`); `FakeModels`; `TestCall` (20 ms frames by default) | **yes** |
| `AudioTests.cs` | 7 cases | no | the FFT against a direct DFT (400, 512, 105, 1) to 1e-9; the FFT refuses 22; Whisper features against `calendar.whisper` to 1e-4; NeMo features against `calendar.nemo` to 1e-3 and 264 frames; loudness against Pipecat per window to 0.0005; digital silence = 0 | **essential** |
| `TextRuleTests.cs` | 33 cases | no | 14 finished-sentence cases; 10 vocabulary cases (multi-word names, hyphens, acronyms dotted, spaced and bare, whole words only); 8 quarter cases; empty vocabulary | **essential** |
| `ListenerTests.cs` | 20 tests (24 cases) | no (fakes) | every rule in §1: start and stop timing to the window (41 × 32 and 85 × 32 ms), early words 4 windows before the stop, whole-turn recognition, 10 s keep, 30 s passes, 8 s Smart Turn cap, 0.7 s lead-in, 0.3 s and 3 s waits, gate (0.4 s and 2 words), thresholds 0.7 and 0.85, loudness gate, mute, empty turns, frame-size independence, counters | **essential**: this is the state machine's contract |
| `ModelTests.cs` | 5 tests (9 cases) | yes | Silero against Pipecat per window (1e-3); Smart Turn per clip (±5e-3) and the same decision; Parakeet words for the 5 whole clips; silence and under 100 ms give `""`; timings | **essential** (gated) |
| `FixtureSpeechTests.cs` | 6 | yes | real speech through the listener: a question ends within 332 ms; a mid-sentence pause holds; trailing off waits 3 s; names restored; "wait, stop there" interrupts over the assistant; "okay" is ignored | **essential** (gated) |
| `CallEndpointTests.cs` | | no | Spark's WebSocket server and tokens | **no** |

To make the Swift port provably equal: all of `AudioTests`, `TextRuleTests` and `ListenerTests` run on every `swift test`. `ModelTests` and `FixtureSpeechTests` run when a models folder is given.

Port notes:

- **`WithRoomNoise` uses .NET `Random(7)`**, which Swift can't reproduce. Use a fixed SplitMix64 or LCG with the same ±10 range. The fixture tests' assertions (text, decisions, time windows) tolerate that.
- **`FakeModels`:** a window is speech when its RMS is above 1e-4, with confidence 1 (or as set). Smart Turn answers from a queue (0.9 when it is empty) and Parakeet from a queue (`""` when empty). Each records the length of audio it was given. `Reset()` does nothing.
- **Two fixture clips and the vocabulary tests contain proper names** from Spark's domain. The vocabulary cases can use neutral names with the same shapes: a two-word name, a hyphenated form, a run-together form, a 3-letter acronym. The audio fixtures can't be renamed (see Open questions).
- Swift Testing: use `@Test(arguments:)` for the theories, and `.enabled(if: ProcessInfo.processInfo.environment["SOSIA_TEST_MODELS"] != nil)` for model tests. Load the models once into a `static let` (Spark's `Lazy`).

### 5.2 Fixtures

`Fixtures/` holds 0.9 MB:

- 7 raw PCM16 16 kHz mono clips (501 KB);
- `calendar.nemo` (128 × 264 f32, 135 KB);
- `calendar.whisper` (80 × 800 f32, 256 KB);
- `reference.json` (2.9 KB);
- `README.md`.

All are synthetic: Phonon's voice, no recordings of people.

In SwiftPM:

```swift
.testTarget(name: "SpeechModelsTests", dependencies: ["SpeechModels"], resources: [.copy("Fixtures")])
```

Then load with `Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appending(path: "calendar.pcm")`. Read the `.pcm` files and the f32 dumps with `Data.withUnsafeBytes` (little-endian, as on arm64). Keep `README.md` with them: it records how the references were made. The current `.gitignore` already lets fixtures through: it ignores `*.wav` except under `Tests/**/Fixtures/`, and doesn't ignore `.pcm`.

## 6. Testing harness (speechy's suite and scorer)

- **Suite:** `scenarios/suites/core-v1.yaml` has 48 scenarios: clean 7, pause 9, filler 2, backchannel 6, barge_in 3, echo 9, noise 9, jargon 2, two_speakers 1 (record only).
  - A scenario's `speech` is a list of `{file}`, `{gap: s}` and `{wait_for: bot_speaking, offset: s}`. It can add `noise: {file, snr_db, seed}` and `echo: {delay_ms, gain_db}`.
  - `expect` can check `turns`, `interruptions`, `max_interrupt_latency_ms` and `transcript_contains`.
  - Speech WAVs are 16-bit mono 24 kHz with a `.txt` reference each. Noise WAVs are 48 kHz. The scenarios are 15 MB in all.
- **Mixer** (`mixer.py`): items between waits are joined into one segment, with gaps exact to the sample. Noise loops under the whole call, its gain set from the RMS of speech-active 20 ms frames (−45 dBFS and up) against the noise RMS. Echo is the bot's audio, delayed and attenuated, added to the mic. A wait plays the next segment `offset` seconds after the bot starts speaking. The call ends 6 s after the last reply (`SETTLE_SECS`). speechy works at 48 kHz; Sosia's listener needs 16 kHz, so resample (`AVAudioConverter`).
- **What the scorer reads** (`score.py` `score_run`):
  - `result.json`:
    - `turns[]`, one per clip, with `clip`, `start`, `end`, `speech_start`, `speech_end` (by level), `bot_started_event`, `client_v2v_ms`, `user_text`, `bot_text`;
    - `played[]` with `wait_for`, `start`, `end`, `skipped`;
    - `bot_spans`, as [start, end] pairs;
    - `complete`.
  - `events.jsonl`: one `{"t", "type", "data"}` per message, using:
    - `bot-started-speaking`;
    - `user-transcription` with `data.final = true` and `data.text`;
    - `server-message` with `data.event = "turn_metrics"` (`turn`, `v2v_ms`, `eot_by`, …);
    - `server-message` with `data.event = "interruption"` (`turn`, `offset_ms`).
  - All times are seconds on one call clock.
  - It computes turns (replies), false cut-offs (a reply that started inside a clip's speech), interruptions, barge-in latency, WER with `jiwer` after `normalize`, and aggregates per kind.
- **A file-backed `AudioIO` needs to:**
  - play a scenario's mix into the listener as 16 kHz Int16;
  - follow `wait_for` from the Speaker's own "started speaking" signal;
  - add noise and echo, the echo from the Speaker's output with the scenario's delay and gain;
  - record the assistant's output (24 kHz) with timestamps;
  - write the two files above.
- **Two modes:**
  1. Virtual time: listener only, with a stub brain that "speaks" a fixed clip. It is fast and deterministic, and it covers turns, false cut-offs, interrupts and WER.
  2. Real time: the real Brain and Speaker, for voice-to-voice.

  Echo scenarios only mean something on real hardware with voice processing on (SPEC §13, Phase 0 item 1). In virtual time, mixed-in echo is the worst case, as in speechy.
- **Running the scorer** needs Python 3.12 with `jiwer`, `numpy`, `pydantic` and `pyyaml`. `score.py` and `suite.py` don't import the WebRTC stack. Copy those two files into `tools/sim/` in Sosia (speechy is the owner's own) and run them with `uv` there. Running them inside speechy's folder would create a `.venv` in it. Read the scenario audio from `~/Downloads/speechy/scenarios` through a path setting rather than copying 15 MB into the repo.

## 7. Model files in the app

### 7.1 Files, sizes and checksums (all verified on disk and against the source today)

| File | Bytes | SHA-256 | Source (pinned) | Licence |
|---|---|---|---|---|
| `silero_vad.onnx` (v6.1) | 2,327,524 | `597d30b3ec076608d059477bb14cfeffdf951bf5cae370d38f65d33bbfe82004` | `raw.githubusercontent.com/snakers4/silero-vad/3f0c9ead5490e20f6a2ce7e9d16a53af9e0e5818/src/silero_vad/data/silero_vad.onnx` (200, size matches) | MIT |
| `smart-turn-v3.2-cpu.onnx` | 8,679,182 | `2bb026316b14a660486a75b1733cd3fbab8c2fd0314dc9af7be49f8cca967e4f` | `huggingface.co/pipecat-ai/smart-turn-v3/resolve/f766f81d3cfdf7737ac64aad813d91bbfd56bf93/smart-turn-v3.2-cpu.onnx` (302, linked etag matches) | BSD-2-Clause |
| `parakeet/encoder-model.int8.onnx` | 652,183,999 | `6139d2fa7e1b086097b277c7149725edbab89cc7c7ae64b23c741be4055aff09` | `huggingface.co/istupakov/parakeet-tdt-0.6b-v3-onnx/resolve/96a516af41686ac16739edcdf3f3292d8cab5789/encoder-model.int8.onnx` (etag matches) | CC-BY-4.0 |
| `parakeet/decoder_joint-model.int8.onnx` | 18,202,004 | `eea7483ee3d1a30375daedc8ed83e3960c91b098812127a0d99d1c8977667a70` | same commit (etag matches) | CC-BY-4.0 |
| `parakeet/vocab.txt` | 93,939 | `d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d` | same commit (downloaded and hashed) | CC-BY-4.0 |
| `parakeet/config.json` | 97 | `666903c76b9798caf2c210afd4f6cd60b08a8dbf9800ec8d7a3bc0d2148ac466` | same commit (downloaded and hashed) | CC-BY-4.0 |

- **Parakeet total: 670,480,039 bytes (about 670 MB).** SPEC §4.2 says 670 MB: right. Silero is 2.3 MB (SPEC: 2 MB) and Smart Turn 8.7 MB: right. ONNX Runtime is 47.6 MB as a dylib, not about 35 MB.
- **The Parakeet pin has moved.** Spark's `deploy/models.lock` pins commit `8f23f0c03c8761650bdb5b40aaf3e40d2c15f1ce`, which now returns 404; it is no longer in the repository's history.
  - The repository was re-uploaded on 2026-12-12, 12-16 and twice on 12-17, with **different** int8 files: encoder 636,386,400 bytes (`e8d4ad9e…`), decoder 30,045,854 bytes (`f47653b8…`).
  - The same files Spark tested are served at commits `96a516af…` (2026-02-17), `58ad42ca…` and `676e7dfc…`.
  - Pin `96a516af41686ac16739edcdf3f3292d8cab5789` and verify every hash. Do not move to the new upload without re-running the parity tests: three of those four commits are inside the 7-day window anyway.

### 7.2 Where the app keeps them

- **Bundle** Silero and Smart Turn (11 MB) as a SwiftPM resource of `SpeechModels` (`resources: [.copy("Models")]`). The build script copies `Sosia_SpeechModels.bundle` into `Contents/Resources/` (app-shell §1.3). `*.onnx` is git-ignored, so `scripts/fetch-models.sh` fills `Sources/SpeechModels/Models/` from the pinned URLs with hash checks, as Spark's script does.
- **Parakeet** goes in `~/Library/Application Support/Sosia/Models/parakeet-tdt-0.6b-v3-int8/`. It is fetched on first run, or by `scripts/fetch-models.sh` for development:
  - download to `.part`, check the hash, then rename;
  - use `https` only;
  - the app checks size and hash at start-up (hashing 652 MB takes a second or two; do it once and record it in a stamp file).
- **For the prototype**, the script can copy the files from Spark's `backend/.models/speech/`, since they already match these hashes. An in-app downloader with progress can wait until Phase 5.
- **A models manifest** (Swift constant or JSON) lists path, size, SHA-256 and URL for each file, as in Spark's `models.lock`. Credit Parakeet (CC-BY-4.0) in the app's About or licences file.

## 8. Benchmark: Parakeet against SpeechAnalyzer (plan 03, 2026-12-17)

`SpeechBench` (`swift run -c release SpeechBench`) ran both recognisers on speechy's 27 clips, with 3 runs per clip, on an M3 Pro with macOS 26.6.2 and a release build.

- **Parakeet** is Sosia's own port through ONNX Runtime 1.32.0, already loaded and warmed.
- **SpeechAnalyzer** uses `SpeechTranscriber`, en-GB, the `.transcription` preset, with a new analyzer per pass, as in §4.2.
- **Word errors** use a Swift port of speechy's `normalize` and a word-level edit distance, so the results score as jiwer would. No vocabulary was applied.

| | Parakeet TDT 0.6B v3 int8 | SpeechAnalyzer |
|---|---|---|
| Word errors (213 words) | 11 (5.2%) | 6 (2.8%) |
| Errors left after removing one empty fragment and one joined name | 3 (1.4%) | 6 (2.8%) |
| Median time per pass | 59 ms (27 ms per second of audio) | 77 ms after the last sample |
| Slowest pass | 94 ms (3.9 s clip) | 139 ms |
| Including setup and feeding | (already loaded) | 107 ms median |

The other two models, from the same release build:

| Model | Median |
|---|---|
| Smart Turn, one 8 s window | 51 ms |
| Silero, one 32 ms window | 0.08 ms |

Debug builds are about 25 times slower in the Swift feature code. For example, Smart Turn took 1.4 s in `swift test`. Time only release builds.

### Where the errors came from

- **Parakeet:**
  - It returned nothing for one 2 s fragment that starts mid-phrase (6 of its 11 errors). The listener never sends a fragment on its own: Parakeet hears the whole turn at each pause, so this matters less than the count suggests.
  - It wrote one company name as a single word (2 errors). The listener's `Vocabulary` restores that.
  - It heard "Wales" as "whales" (as SpeechAnalyzer did) and wrote "mm-hm" as "Mm.".
- **SpeechAnalyzer:**
  - It heard "whales" and "Bass" for "Wales" and "Bath".
  - It heard "some ideas" as "Make some ideas".
  - It heard the backchannel "mm-hm" as **"And move."**. Those are two words, which pass the 2-word interrupt gate: over the assistant's voice, it would be a false barge-in.

### Punctuation at the end of fragments (the rule that matters, §4.3)

| Fragment | Parakeet | SpeechAnalyzer | `SentenceEnd` reads it as |
|---|---|---|---|
| three pause clips that stop mid-phrase | no mark | `...` | unfinished, for both |
| "…you could um" | no mark | ", um." | unfinished, for both ("um" is a trail-off word) |
| Spark's "a reply to" fragment (§4.2) | no mark | `?` | **finished** for SpeechAnalyzer: a false cut-off |

On speechy's clips, SpeechAnalyzer's ellipsis keeps the rule safe. On Spark's fragment it still writes `?`.

### Decision, restated

**Parakeet now.** It is faster per pass and already ported with exact parity. Its punctuation suits the finished-sentence rule, and it keeps backchannels short. SpeechAnalyzer is slightly more accurate on clean speech and saves a 670 MB download, but it would need two behaviour changes:

- a sentence rule that doesn't trust `?` after a trail-off word;
- a backchannel check that doesn't count "And move.".

Revisit SpeechAnalyzer only if the core-v1 suite (§6, plan 05) says so.

## Recommendations for the plan

### Dependency

- **ONNX Runtime 1.32.0**, GitHub release `v1.32.0`, published 2026-11-13. Asset `onnxruntime-osx-arm64-1.32.0.tgz`, SHA-256 `8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043`. Wrapped as `Vendor/onnxruntime.xcframework` (git-ignored, built by `scripts/fetch-onnxruntime.sh`) and used as a SwiftPM `binaryTarget`. Fallback: 1.31.1 (2026-10-26, `2e1344a1…896d6f`).
- No other packages. Speech is Apple's own framework.

### Layout (fits the package sketch in `docs/research/app-shell.md`)

```
Sources/
  OnnxRuntime/            # (binary target: Vendor/onnxruntime.xcframework)
  SpeechModels/
    ORT/                  # Swift wrapper over the C API: Environment, Session, Tensor, errors
    Audio/                # Fft, MelFilterbank, NemoFeatures, WhisperFeatures, Loudness
    SileroVad.swift  SmartTurn.swift  Parakeet.swift
    ListeningModels.swift # protocols ListeningModels, VoiceDetector (the seam; fakes in tests)
    SpeechModelSet.swift  # load + warm-up (Spark's SpeechModels.Load)
    ModelStore.swift      # paths, manifest (size, SHA-256, URL), verification
    Models/               # silero_vad.onnx, smart-turn-v3.2-cpu.onnx (fetched, git-ignored)
  Listener/
    Listener.swift  SentenceEnd.swift  Vocabulary.swift  AudioHistory.swift  ListenEvent.swift
    ListeningLoop.swift   # actor on a serial queue: AsyncStream<ListenerInput> in, AsyncStream<ListenEvent> out
  SpeechBench/            # (executable, Phase 0) Parakeet vs SpeechAnalyzer on clips
Tests/
  SpeechModelsTests/  (AudioTests, ModelTests; Fixtures/ copied)
  ListenerTests/      (ListenerTests, TextRuleTests, FixtureSpeechTests; FakeModels, TestCall)
tools/sim/            # score.py, suite.py copied from speechy
scripts/fetch-onnxruntime.sh  scripts/fetch-models.sh
```

`Listener` depends on `SpeechModels` for the protocols and `Loudness`. The listener tests use `FakeModels`. Both test targets need the fixtures; put them in one shared test-support target, or copy them into both (0.9 MB).

### Order of work

1. `fetch-onnxruntime.sh` and `fetch-models.sh` (pinned hashes, the Parakeet commit `96a516af…`), the `binaryTarget`, and the `ORT` wrapper. Done when a test loads all three models.
2. `Audio/` DSP: plain `Double` port of `Fft`, `MelFilterbank`, `NemoFeatures`, `WhisperFeatures` and `Loudness`. Port `AudioTests` and make them pass.
3. `SileroVad`, `SmartTurn`, `Parakeet` and the loader with warm-up. Port `ModelTests`, gated on `SOSIA_TEST_MODELS`. Parity bar: Spark's tolerances.
4. `SentenceEnd`, `Vocabulary` (NSRegularExpression, simple word boundaries), `AudioHistory` and `ListenEvent`. Port `TextRuleTests`.
5. `Listener`, line by line from `Listener.cs`. Port `ListenerTests` with `FakeModels`. Every timing assertion must hold to the window.
6. `ListeningLoop` (actor and streams) and `FixtureSpeechTests` with the real models.
7. Phase 0 spike: `SpeechBench`, Parakeet against SpeechAnalyzer on the clips (§4.4). Record WER and times in `docs/research/`.
8. With `AudioIO` (another plan): the virtual-time scenario harness writing `result.json` and `events.jsonl`, scored by `tools/sim/score.py`. Done when core-v1 runs (Phase 1's bar: "at least as well as Spark").
9. Only then consider changes: faster barge-in, or SpeechAnalyzer with an adjusted sentence rule. Each is measured on the suite.

### Tests

- Every `swift test` runs: `AudioTests` (7), `TextRuleTests` (33 cases), `ListenerTests` (24 cases). No models needed; fast.
- With `SOSIA_TEST_MODELS=~/Library/Application Support/Sosia/Models` (or Spark's folder): `ModelTests` and `FixtureSpeechTests`.
- A test that the models manifest's hashes match the files on disk, when present.
- A performance log, not an assertion: Parakeet p50 at 2.6 and 8 s, Smart Turn p50, Silero p50 (Spark's `Times_are_recorded`).

## Open questions

1. **Proper names in the fixtures.** Two of Spark's fixture clips, the vocabulary tests and two speechy jargon clips contain names from Spark's domain. The Sosia repo is pushed. Can those clips be committed? Or should the two clips be left out, or re-synthesised with neutral names? That needs Phonon and a new reference run, so the `ModelTests` rows for those clips would drop to the remaining five. The vocabulary unit tests can switch to neutral names either way.
2. **Default vocabulary for Sosia.** Empty, with a settings field? Spark's four names are not Sosia's.
3. **SpeechAnalyzer's sentence marks.** If it wins on everything else, should the finished-sentence rule change (for example, ignore `?` after a trail-off word), or should Sosia rely on Smart Turn alone with it? Decide after the suite run (§4.4).
4. **Signing.** ONNX Runtime is a dylib. Use the free Apple Development identity, or `disable-library-validation` for the prototype? This is the same question as app-shell §2.4.
5. **Not verified here:**
   - the cost of the Swift feature code;
   - whether SpeechAnalyzer needs `NSSpeechRecognitionUsageDescription` inside the signed app;
   - SpeechAnalyzer's memory use;
   - its accuracy under speechy's noise mixes;
   - whether the CoreML EP does better on a fp16 export.

Sources: GitHub REST API (`api.github.com/repos/microsoft/onnxruntime/releases`, checked 2026-12-17); Hugging Face model API (`huggingface.co/api/models/istupakov/parakeet-tdt-0.6b-v3-onnx`, commits); Apple Speech documentation JSON (`developer.apple.com/tutorials/data/documentation/speech/…`); for context only, [Argmax on SpeechAnalyzer](https://www.argmaxinc.com/blog/apple-and-argmax) (SpeechTranscriber 14.0 WER on an Earnings22 subset) and the [Open ASR Leaderboard paper](https://arxiv.org/html/2510.06961v3) (Parakeet TDT 0.6B v3 6.32 WER).
