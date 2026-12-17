# Talk-loop harness: porting speechy's scenario simulator to `sosia-sim`

Research for plan 05 (`docs/plan/05-talk-loop.md`, "Harness"). It builds on `docs/research/listening.md` §6,
which summarises the suite and the scorer. This file gives the exact detail needed to write a Swift
`sosia-sim` whose `result.json` and `events.jsonl` speechy's `score.py` scores unchanged.

All speechy paths are under `~/Downloads/speechy/`. `sim/…` means `~/Downloads/speechy/sim/src/speechy_sim/…`
unless a full path is given. Line numbers are as of 2026-12-17.

## Findings

- **A scenario run is one WebRTC call** to the Pipecat bot. `mixer.py` builds the mic audio; `run_scenario.py`
  plays it in real time in 20 ms frames at 48 kHz, records the bot's audio and every RTVI message on one call
  clock, and writes `mic.wav`, `bot.wav`, `events.jsonl` and `result.json`. `cli.py` only drives the bot's
  runs API, which starts one `python -m speechy_sim.mixer` per scenario.
- **The bot is the real Spark pipeline**, not a stub: Silero VAD, Smart Turn v3, Parakeet STT, an LLM over
  OpenRouter (`openai/gpt-6-luna`, temperature 0, seed 0 in every recorded run) with the `talker.md` prompt
  ("one to three sentences"), and Phonon TTS (voice Maeve). Replies vary: in the full `fast` run, first replies
  to clean, pause, filler and noise questions lasted 2.9–23 s (median 10.8 s) and had 6–68 words (median 29).
- **The scorer reads very little.** From `result.json`: `turns[]`, `played[]`, `bot_spans`, `complete` and
  `scenario.id`. From `events.jsonl`: `user-transcription` (final), `server-message` `turn_metrics` and
  `interruption`, and `bot-started-speaking` as a fallback. All times are seconds on one clock.
- **Spark's bar (`fast`, full core-v1, run `b8710481`, 2026-10-21): 37 of 47 passed.** Clean 7/7, pause 9/9,
  filler 2/2, backchannel 5/6, barge-in 0/3, echo 3/9, noise 9/9, jargon 2/2. False cut-offs 0/11, false
  barge-ins 7/15, missed barge-ins 0/3, interrupt latency p50 1383 ms, `v2v_ms` p50 2023 / p90 3456 ms,
  mean WER 0.192 (0.041 without the echo scenarios).
- **Surprises:**
  - No full core-v1 run exists for `fast` as it is now. Five latency changes (6.6) landed after `b8710481`
    and were checked only on 16- and 4-scenario subsets.
  - Spark never passed a barge-in scenario. The 400 ms limit was missed every time (1382–2651 ms).
  - Every echo scenario at −10 or −20 dB failed; every one at −30 dB passed.
  - The echo is transcribed as the caller, so it dominates mean WER.
  - The noise loop's start comes from NumPy's `default_rng(seed)`. Swift cannot easily reproduce it, but for
    seed 0 it is the same fixed offset for every 30 s loop (see §1.5).
- **The scenario files are all on disk:** 27 speech WAVs, each with its `.txt`, and 4 noise WAVs. They total
  15 MB. Speech is 24 kHz mono 16-bit. Noise is 48 kHz, except `second_speaker.wav`, which is 24 kHz.
- **The scorer runs from a copy.** It ran unchanged on recorded runs from a copy of `score.py` and `suite.py`,
  with `uv` and the pinned versions (§3.6).

## 1. How a scenario run works

### 1.1 Entry points

| Layer | File | What it does |
|---|---|---|
| CLI | `sim/cli.py` | `POST /api/scenarios/run` with suite, profiles, repeats, seed, temperature, ids (`cli.py:63-71`), then polls `GET /api/runs/<id>` and prints each score (`cli.py:78-110`). It plays no audio itself. |
| Runner | `bot/src/speechy_bot/runs/runner.py` | For each repeat, scenario and profile in turn (`runner.py:90-96`), it runs `python -m speechy_sim.mixer --suite … --id … --root … --url … --profile … --seed … --request-data … --out <run>/<profile>/r<n>/<id>` (`runner.py:219-237`). Each scenario has a timeout of 240 s (`runner.py:53`). The sim gets no secrets in its environment (`runner.py:56`, `99-101`). The runner reads `score.json` (`runner.py:264-274`). |
| Mixer | `sim/mixer.py` | `main()` loads the scenario from the suite (`mixer.py:436-448`), runs `build_mix` (`mixer.py:298-316`) and `run_mix` (`mixer.py:340-412`), then scores the run into `score.json` (`mixer.py:502-507`). |
| Call | `sim/run_scenario.py` | `Call`, `MicTrack`, `BotRecorder`, the clock, the energy detector and `turns()`. |

The `request_data` for every call in a run is `{"profile", "greet": false, "llm": {"model", "seed",
"temperature"}, "run_id"}` (`run_scenario.py:341`; `bot/src/speechy_bot/api/runs.py:122-125`).

### 1.2 The call clock

- `Clock` is `time.perf_counter()` from just before the SDP offer (`run_scenario.py:143-153`, `342`).
- Every RTVI message is stamped on arrival as `round(clock.now(), 3)` (`run_scenario.py:424`).
- The mic's first frame sets `mic.origin` (`run_scenario.py:207-209`). Frame *k* plays at
  `origin + k × 0.02 s`, paced in real time (`run_scenario.py:210-213`).
- `BotRecorder` places each received bot frame by its arrival time. `origin` is the first frame's arrival
  minus its length. A hole of more than 60 ms is filled with zeros (`MAX_LATE_SECS`,
  `run_scenario.py:267-275`).
- In the recorded runs the mic starts about 5.14 s into the call (the offer and ICE take that long). The first
  clip starts 0.52 s later: 0.5 s of `lead` after `bot-ready` (`mixer.py:348`, `369`), rounded up to the next
  20 ms frame.

A virtual-time harness can put 0 at the mic's first frame. The scorer only compares times with each other,
never with 0.

### 1.3 Sample rates and audio helpers

| Item | Value | Source |
|---|---|---|
| Call audio, both ways | 48 kHz mono s16 | `run_scenario.py:61` |
| Frame | 20 ms = 960 samples | `run_scenario.py:62-63` |
| WAV loading | 16-bit only. Channels are averaged and the audio resampled to 48 kHz with libav (`av` 17.1.0 `AudioResampler`), flushed at the end | `run_scenario.py:79-99` |
| Frame level | `20·log10(max(rms, 1e-3)/32768)`; an empty frame is −120 dBFS | `run_scenario.py:111-115` |
| Speech level | −45 dBFS (`SPEECH_DBFS`) | `run_scenario.py:66` |
| "Signal" level | −100 dBFS: anything but digital silence | `run_scenario.py:67` |
| Span merge gap | 0.6 s (`SPAN_GAP_SECS`) | `run_scenario.py:68` |
| Shortest span | 0.1 s (`SPAN_MIN_SECS`) | `run_scenario.py:69` |

`speech_spans(pcm, rate)` (`run_scenario.py:118-137`):

1. Step through the audio in frames of `rate × 0.02` samples. The last frame may be short.
2. Skip any frame below the threshold.
3. A frame at or above it starts a span at `i/rate`, or extends the last span if
   `start − last_end < 0.6`. The span's end is `min(i+n, size)/rate`.
4. Drop spans shorter than `min_secs`. Round both ends to 3 places.

### 1.4 Building the mix (`mixer.py`)

**Segments** (`build_segments`, `mixer.py:245-295`):

- The items between waits are joined into one `Segment`. Gaps are `round(gap × 48000)` zero samples.
- A `wait_for` closes the segment before it. The next segment carries `wait_for` and `offset`.
- Each file in a segment is a `Part` with sample offsets inside the segment.
- The label is the file stems joined with `+` (`mixer.py:89-91`). In core-v1 every segment has one file, so
  the label is that file's stem.

**Noise** (`build_mix`, `mixer.py:298-316`; `NoiseLoop`, `mixer.py:176-188`; `noise_gain`, `mixer.py:235-242`):

- `speech_rms` is the RMS over every 960-sample frame of every segment's PCM (noise not included) whose level
  is at least −45 dBFS (`active_rms`, `mixer.py:217-227`).
- `gain = speech_rms / (rms(noise_file) × 10^(snr_db/20))`. The noise RMS is taken over the whole file.
- Start offset: `int(np.random.default_rng(seed).integers(noise_pcm.size))`. `seed` is the scenario's
  `noise.seed`, or else the run's `--seed` (default 0).
- The loop starts at the mic's first sample and runs the whole call. It renders
  `pcm[(pos + arange(n)) % size] × gain` and advances `pos` by `n` each frame. It ignores `t`.

**Echo** (`EchoLayer`, `mixer.py:191-207`):

- `delay = delay_ms/1000` and `gain = 10^(gain_db/20)`.
- For a mic frame at call time `t`, it reads `n` bot samples from `round((t − delay − bot.origin) × 48000)`.
  Samples the bot has not sent yet are zeros, and `missing` counts them (`echo_missing_secs` in the result).
- `delay_ms` must be at least 20 ms (`mixer.py:69`, `195-196`).
- **The bot's audio is taken as the sim receives it.** The network adds about 80 ms from bot to sim and about
  100 ms from sim to bot (`mixer.py:21-27`). So the bot hears its own echo roughly `delay_ms + 180 ms` after
  it played the audio, not `delay_ms`.

**Mic frame mixing** (`MicTrack._fill`, `run_scenario.py:219-229`):

- `mixed = round(clip_samples + Σ layer.render(t, 960))`.
- Samples past ±32767/−32768 are counted in `mic_clipped`, then clipped to int16.
- Without layers the clip samples go out unchanged.

### 1.5 Noise start offsets for seed 0

These were computed with `numpy==2.5.4` in a scratch folder, and checked against `mix.noise.start_secs` in the
recorded results:

| File | Size at 48 kHz | Start (samples) | Start (s) |
|---|---|---|---|
| `office.wav`, `cafe.wav`, `keyboard.wav` (30.0 s) | 1,440,000 | 1,224,898 | 25.5187 |
| `second_speaker.wav` (13.88 s at 24 kHz) | 666,240 (libav may differ by ±2) | 566,719 | 11.8066 |

The generator is NumPy's default bit generator, seeded through `SeedSequence`. Hard-code this table for seed 0.
For any other seed, compute it with a one-line Python call in `tools/sim`. Don't port the generator.

### 1.6 Playing the mix (`run_mix`, `mixer.py:340-412`)

1. Connect. Wait for `bot-ready` (15 s timeout, `run_scenario.py:478-485`). Sleep `lead` = 0.5 s.
2. For each segment:
   - If it has `wait_for: bot_speaking`:
     - `after` is the **start** of the previous played segment, or 0.0 for a first segment.
     - Take the first RTVI `bot-started-speaking` whose `t ≥ after` (`Call.wait_for`,
       `run_scenario.py:451-476`). The timeout is 30 s (`mixer.py:349`).
     - If none comes: `skipped = "no bot-started-speaking within 30.0 s"`, and stop playing
       (`mixer.py:376-379`).
     - Otherwise `trigger = m.t`. Sleep until `trigger + offset` (`mixer.py:381`).
   - `say()` queues the clip. It starts at the **next mic frame boundary**: `clip.start` is the frame time plus
     any samples already filled in that frame, rounded to 4 places (`run_scenario.py:231-249`). `late_ms` is
     `round((start − trigger − offset) × 1000)` (`mixer.py:334-337`). It was 3–20 ms in the recorded runs.
   - `say()` returns once the clip's last sample is sent. `clip.end` is rounded to 4 places.
3. After the last segment, `wait_reply(after = speech_end of the last clip, or its end; timeout 30; quiet 2.0;
   settle 6.0)` runs (`mixer.py:392-398`; `run_scenario.py:514-550`). It loops every 0.1 s:
   - `started`: any `bot-started-speaking` with `t > after`. With no such events in the call, it uses onsets in
     the bot's audio instead (`run_scenario.py:552-559`).
   - `last = max(after, bot.last_voiced, every bot-stopped-speaking t)`.
   - `quiet_for` is 0 while the last `bot-started-speaking` has no `bot-stopped-speaking` after it. Otherwise it
     is `now − last`.
   - `started` and `quiet_for ≥ 2.0` → done, `replied = true`.
   - Not `started`, `quiet_for ≥ 6.0` (`SETTLE_SECS`, `mixer.py:70`), and the last `state` server event is not
     `thinking` → done, `replied = false`.
   - After 30 s → `replied = started`.
4. Save (`Call.save`, `run_scenario.py:678-687`). Then `result.json` is rewritten with the mixer's extra keys
   (`mixer.py:399-411`).

`complete = all(p.skipped is None) and len(played) == len(segments)` (`mixer.py:405`).

### 1.7 `result.json`: every key

From `Call.result()` (`run_scenario.py:660-676`), then `run_mix` (`mixer.py:401-410`):

| Key | Type | Read by `score.py`? | Meaning |
|---|---|---|---|
| `url`, `request_data`, `pc_id`, `session_id`, `offer_ms`, `connected_at` | various | no | call setup |
| `mic_origin`, `bot_origin` | float s | no | the first mic frame; bot sample 0 |
| `bot_audio_secs`, `bot_padded_secs` | float | no | |
| `turns` | list | **yes** | one entry per clip played (below) |
| `bot_spans` | list of `[start, end]` floats | **yes** | `speech_spans` of the whole bot recording at −45 dBFS, 0.6 s merge, 0.1 s minimum, shifted by `bot.origin`, rounded to 3 places (`run_scenario.py:304-311`) |
| `turn_metrics` | list | no | the bot's `turn_metrics` events, flattened |
| `rtvi_types` | list of str | no | |
| `scenario` | `{"suite", "id"}` | **yes** (`id`, by `score_dir`) | `mixer.py:474-476` |
| `mix` | object | no | `Mix.describe()` (`mixer.py:142-170`) |
| `played` | list | **yes** (`start`, `wait_for`) | one per segment attempted (below) |
| `complete` | bool | **yes** | |
| `replied` | bool | no | |
| `interruptions` | list | no | the `interruption` events, flattened |
| `mic_clipped` | int | no | |
| `echo_missing_secs` | float or null | no | |

**`turns[i]`** (`Call.turns`, `run_scenario.py:563-643`), one per clip, in play order:

| Field | Type | How it is computed |
|---|---|---|
| `clip` | str | the segment label |
| `start`, `end` | float, 4 places | the first sample's call time; the time just after the last sample |
| `speech_start` | float, 3 places, or null | `start` + the first span of `speech_spans(clip PCM)` at −45 dBFS on the **clean clip** (no noise or echo) at 48 kHz |
| `speech_end` | float, 3 places, or null | `start` + the end of the last span |
| `bot_started_event` | float or null | the first `bot-started-speaking` with `speech_end < t < next clip's start` (no upper bound for the last clip) |
| `first_bot_audio` | float or null | the first `bot_spans` start `≥ bot_started_event − 0.1` (`EVENT_SLACK_SECS`, `run_scenario.py:71`). If the call has no `bot-started-speaking` at all, it is the first span start after `speech_end` |
| `first_bot_signal` | float or null | the same, using spans at −100 dBFS with no minimum length |
| `client_v2v_ms` | int or null | `round((first_bot_audio − speech_end) × 1000)` |
| `user_text` | str | final `user-transcription` texts with `start < t < next start`, joined by spaces |
| `bot_text` | str | the texts of `bot-output` messages with `spoken_status == "completed"` (or `spoken: true`) that belong to this clip. A sentence belongs to the latest clip that had started when the reply it is in began (`owner`, `run_scenario.py:593-605`) |

When the call has `bot-started-speaking` events but none falls in a clip's window, that clip's
`first_bot_audio`, `first_bot_signal` and `client_v2v_ms` are null (`run_scenario.py:615-620`).

**`played[i]`** (`Played.as_dict`, `mixer.py:322-337`): `label` (str), `wait_for` (`"bot_speaking"` or null),
`offset` (float), `trigger` (float or null), `start`, `end` (float or null), `parts` (`[{file, start, end}]`
on the call clock, 4 places), `skipped` (str or null) and `late_ms` (int or null).

### 1.8 `events.jsonl`: what the bot side sends

One line per RTVI message, `{"t": <float, 3 places>, "type": <str>, "data": <object or null>}`
(`run_scenario.py:424`, `683-684`). `ping` messages, `user-audio-level`, `bot-audio-level` and the `vad`
server event are dropped (`run_scenario.py:72-73`, `410-425`).

What a recorded `fast` run (`barge-in-wales` in `b8710481`) contains:

| Type (and `data.event`) | Count | Read by score.py | Data keys |
|---|---|---|---|
| `bot-ready` | 1 | no | `version`, `about` |
| `server-message` / `session` | 1 | no | `event`, `t_ms`, `session_id` |
| `user-started-speaking`, `user-stopped-speaking` | 2 each | no | null |
| `user-transcription` | 4 | **yes** (`final`, `text`) | `text`, `user_id`, `timestamp`, `final` |
| `server-message` / `state` | 6 | no (the sim's settle uses it) | `event`, `t_ms`, `ts`, `state` (`listening`, `thinking`, `speaking`) |
| `server-message` / `turn_metrics` | 2 | **yes** | see below |
| `bot-started-speaking`, `bot-stopped-speaking` | 2 each | fallback only | null |
| `bot-output` | 7 | no (the sim's `bot_text` uses it) | `text`, `aggregated_by`, `segment_id`, `spoken`, `will_be_spoken`, `spoken_status` (`new`, `completed`), `spoken_progress` |
| `server-message` / `interruption` | 1 | **yes** (`turn`, `offset_ms`) | `event`, `t_ms`, `ts`, `turn`, `offset_ms` |
| `server-message` / `vad_started`, `vad_stopped`, `turn_verdict`, `user_turn_started`, `user_turn_stopped`, `bot_started_speaking`, `bot_stopped_speaking` | several | no | |
| `bot-llm-text`, `metrics`, `bot-transcription`, `bot-tts-text`, `bot-interrupted`, `user-llm-text`, `bot-llm-started` / `stopped`, `bot-tts-started` / `stopped` | many | no | Pipecat RTVI |

The server events come from `TurnMetricsObserver` (`bot/src/speechy_bot/observability/metrics.py`) through
`DebugEvents` (`observability/debug_events.py:37`, `101-103`). Each event is
`{"event", "t_ms", "ts", …}` (`metrics.py:510-516`).

**`turn_metrics`** is sent when the bot starts speaking after a released user turn that has a last-speech time
(`metrics.py:433-444`). Its keys (`metrics.py:470-492`) are:

- `session_id`, `turn` (1, 2, …), `speech_end_ms`, `released_ms`;
- `eot_delay_ms`, `eot_by` (`smart_turn`, `stop_secs`, `finished_sentence`, `vad_silence`);
- `stt_final_ms`, `llm_ttft_ms`, `tts_ttfb_ms`;
- `v2v_ms` (last speech, which is the VAD stop minus `stop_secs`, to `BotStartedSpeakingFrame`);
- `llm_ms`, `v2v_excl_llm_ms`, `user_turn_ms`, `stt_ms`, `typed`;
- `interrupted` (false when sent), `interrupt_offset_ms` (null);
- `turn_verdicts` (list), `user_text`, `bot_text`, `bot_text_cut`.

A turn still unanswered at session end gets a record with `v2v_ms: null` (`metrics.py:249-258`). The scorer
ignores those.

**`interruption`** is sent only while the bot is speaking, the reply's record is open and not yet cut
(`metrics.py:409-424`). `offset_ms = round((now − reply start) × 1000)`. A cut during a pause between sentences
does not count: Pipecat sends `BotStoppedSpeakingFrame` after 0.35 s of bot silence (`metrics.py:74-77`).

In the recordings, `turn_metrics`, `state: speaking` and `bot-started-speaking` arrive in the same
millisecond. The scorer relies on this (§3.2, `MATCH_SECS`).

## 2. What the bot does in a scenario run

### 2.1 The real pipeline

The run plays against the full Spark bot with the chosen profile (`config/profiles/fast.yaml`):

| Stage | `fast` setting | Line |
|---|---|---|
| VAD | Silero, confidence 0.7, start 0.2 s, stop 0.2 s, min volume 0.6 | `fast.yaml:11-16` |
| Turn end | Smart Turn v3, `stop_secs` 3.0, `finished_sentence_secs` 0.3, max 8 s | `fast.yaml:17-21` |
| Barge-in | on, `min_words` 2, `min_speech_secs` 0.4, VAD confidence raised to 0.85 while the bot speaks | `fast.yaml:22-26` |
| STT | Parakeet TDT 0.6B v3 (`asr` service), a vocabulary list restored after decoding, `trailing_silence_secs` 0, `early_secs` 0.05 | `fast.yaml:27-35` |
| LLM | OpenRouter. The model is pinned per run (`openai/gpt-6-luna` in every recorded run); temperature 0 and seed 0 by run override; `reasoning_effort: minimal`; prompt `config/prompts/talker.md` | `fast.yaml:36-42`; `api/runs.py:122-125` |
| TTS | Phonon `gradium/phonon-31m-en`, voice Maeve, speed 1.0, first clause of at least 4 words sent alone, 50 ms lead-in, 0.15 s tail | `fast.yaml:43-51` |
| Greeting | off | `fast.yaml:52-54` |

The prompt asks for short spoken replies: "one to three sentences", no markdown, and numbers as words
(`config/prompts/talker.md:3-10`).

### 2.2 How long its replies are, and how long it waits

Measured from `data/runs/b8710481-…/fast/r1/*/result.json`, on the first reply when it was not interrupted:

| Measure | Value |
|---|---|
| Audible reply length (first to last bot span of the reply), clean, pause, filler and noise, 27 runs | median 10.8 s, range 2.9–23.0 s |
| Words in `bot_text` (same runs) | median 29, range 6–68 |
| Per question: mountain / trains / roast / egg / lakes / tulips / museums (clean runs) | 11.9 / 13.0 / 22.3 / 6.4 / 21.3 / 10.0 / 23.0 s |
| LLM wait (`llm_ms`) p50 / p90 | 1191 / 2758 ms (`IMPLEMENTATION_PLAN.md:1006-1015`) |
| TTS first audio p50 / p90 | 132 / 188 ms (same table) |
| End of turn p50 / p90 | 334 / 502 ms (same table) |
| `v2v_ms` p50 / p90 | 2023 / 3456 ms (all 55 replies) |

Replies to a barge-in are short. For example "Sure. What would you like to know about whales?" took about
3.1 s (`barge-in-wales`).

### 2.3 A deterministic stand-in for Sosia

The scores depend on the reply in three ways:

1. **Overlap.** A backchannel starts 1.5 or 3.0 s into the reply. A barge-in starts 2.0 or 3.0 s in and lasts
   2.2–2.6 s. So the reply must still be playing at least about 6 s after it starts.
2. **Echo.** A longer reply gives the echo more time to do harm. The suite notes that q_trains "gets a long
   answer, so the echo has time to do harm" (`scenarios/suites/core-v1.yaml:143-145`). Spark's reply to it
   lasted about 13 s.
3. **Latency.** The delay before speaking is part of `v2v_ms`.

Proposal for a scripted brain (`ScriptedBrain`):

- **First reply in a call:** one fixed text of about 37 words and three sentences, close to Spark's clean-trains
  reply (40 words, 13 s). For example: "Sure, here's a quick answer. The simplest way is to start early, keep things
  short, and check each step as you go. If you'd like more detail on any part of that, just ask and I'll
  explain."
  - Render it once with Sosia's Speaker (24 kHz PCM16, after `SpeechTrim`).
  - Check that it plays for 12–13 s. Adjust the text until it does.
  - Pauses between sentences under 0.6 s keep `bot_spans` comparable with Spark (§1.3).
- **Every later reply:** a short fixed text, "Sure. What would you like to know?" (about 2–3 s).
- **Delay before speaking:** a setting, `thinkMs`.
  - Default 1191 ms (Spark `fast` `llm_ms` p50). With it, `v2v_ms` compares with Spark's `v2v_ms`.
  - With 0 it compares with Spark's `v2v_excl_llm_ms` (778 ms p50 in `b8710481`; 530 ms in the later subset run
    `acbae8da`).
- **Per-question replies (optional):** for closer parity per scenario, a table keyed by the first clip's label.
  It holds the text Spark actually said (`turns[0].bot_text` of the matching clean scenario in `b8710481`).
  The single fixed text is simpler and removes LLM variance, which is the point of a scripted brain.

The scripted brain replies to every user turn the Listener ends. It must not reply to a backchannel that the
Listener's barge-in gate dropped. Spark's bot did not reply to "Okay." while it was speaking, and a second reply
counts as `turns: 2`, which fails the scenario.

## 3. `score.py` and `suite.py`

### 3.1 Suite schema (`suite.py`)

- `Suite`: `suite` (must match the file name), `description` and `scenarios` (ids must be unique,
  `suite.py:203-221`).
- `Scenario` (`suite.py:143-200`):
  - `id`, `kind` (one of 9, `suite.py:54-64`), `note`, `speech`, `noise`, `echo`, `expect`, `record_only`;
  - unknown keys are errors (`suite.py:67-68`);
  - a wait may come first (a wait for the greeting) or after a file (`suite.py:153-169`);
  - `record_only` scenarios have no `expect`, and the others need at least one key (`suite.py:171-176`);
  - `two_speakers` must be `record_only` (`suite.py:177-178`).
- `Noise`: `snr_db` −10 to 60, and an optional `seed`. `Echo`: `delay_ms` 20–1000, `gain_db` −60 to 0
  (`suite.py:97-105`).
- `Expect`: `turns`, `interruptions`, `max_interrupt_latency_ms` (needs `interruptions ≥ 1` and a wait) and
  `transcript_contains` (`suite.py:108-129`, `179-182`).
- `load_suite` checks that every speech WAV, its `.txt` and every noise file exist (`suite.py:132-140`,
  `241-256`).
- `reference(root)` is the speech files' `.txt` contents, stripped and joined by spaces (`suite.py:195-200`).

### 3.2 What `score_run` reads (`score.py:291-357`)

From `result.json`:

- `played[]`: entries with a non-null `start`, paired **by index** with `turns[]`. Only `wait_for` is taken
  (`score.py:204-224`).
- `turns[]`: `clip`, `start`, `speech_start` (null falls back to `start`), `speech_end`, `client_v2v_ms`,
  `bot_started_event`, `user_text` and `bot_text`.
- `bot_spans`, for the overlaps.
- `complete`: a missing key counts as true (`score.py:316`).
- `scenario.id`, through `score_dir` (`score.py:451-460`).

From `events.jsonl` (`t`, `type`, `data`):

- **Replies** (`_replies`, `score.py:227-261`):
  - every `server-message` `turn_metrics` with non-null `v2v_ms`;
  - if there are none, each `bot-started-speaking` after the first clip's `start`, numbered 1, 2, …;
  - each reply takes the `TURN_FIELDS` (`score.py:51-65`);
  - `client_v2v_ms` comes from the clip whose `bot_started_event` is within **0.05 s** of the reply's `t`
    (`MATCH_SECS`, `score.py:66`);
  - `interrupted` and `interrupt_offset_ms` come from the `interruption` event with the same `turn`.
- **Interruptions:** every `server-message` `interruption`.
- **Transcript:** the `text` of every `user-transcription` with `final` true, stripped and joined by spaces
  (`score.py:299-305`).

### 3.3 Metrics per scenario

| Output key | Rule |
|---|---|
| `turns` | the number of replies |
| `interruptions` | the number of `interruption` events |
| `false_cutoff`, `false_cutoff_at` | any reply with `speech_start < t < speech_end` of any clip (`score.py:306-315`). A pause scenario's clip spans both parts and the gap |
| `overlaps[]` | for each clip played after a `wait_for` with a `speech_start`: `latency_ms` is speech start to the first `interruption` with `s ≤ t < next clip's start`; `bot_quiet_ms` is speech start to the end of the `bot_spans` span that contains it (`score.py:264-284`) |
| `wer`, `word_errors` | `jiwer.process_words` on `normalize(reference)` and `normalize(transcript)`. Null if the reference normalises to empty (`score.py:177-188`) |
| `replies[]` | `t`, the `TURN_FIELDS`, `client_v2v_ms`, `interrupted`, `interrupt_offset_ms` |
| `clips[]` | the clip fields above |

`normalize` (`score.py:156-169`):

- lower case;
- curly quotes made straight;
- `&` becomes "and" and `%` becomes "percent";
- contractions are expanded;
- numbers, decimals and ordinals become words;
- characters other than `a-z0-9'-` and spaces are dropped;
- the fillers um, umm, uh, uhm, er and erm are dropped;
- hyphens split words, and apostrophes are removed.

### 3.4 Pass and fail (`score.py:319-344`)

A record-only scenario has `passed: null` and no checks. For the others, every check must pass:

| Check | Pass when |
|---|---|
| `complete` (added only if false) | always fails |
| `turns` | `len(replies) == expect.turns` |
| `interruptions` | `len(interruptions) == expect.interruptions` |
| `max_interrupt_latency_ms` | every overlap has a latency (none missed) and the worst is `≤` the limit |
| `transcript_contains` | every phrase is in the transcript as whole words, after `normalize` on both |

### 3.5 Aggregates (`aggregate`, `score.py:396-437`)

- Record-only runs are left out of everything except `runs` and `record_only`.
- Runs with an `error` count as failed and are left out of the rates.
- `passed`, `pass_rate`, and `by_kind` (`runs`, `passed`).
- `false_cutoff`: pause and filler runs with any false cut-off.
- `false_barge_in`: backchannel and echo runs with any interruption.
- `missed_barge_in`: barge-in runs with no overlaps, or any overlap without a latency.
- `v2v_ms`, `v2v_excl_llm_ms`, `client_v2v_ms`: p50, p90 and n over every reply (`np.percentile`, linear),
  skipping null and 0.
- `interrupt_latency_ms`: over barge-in overlaps.
- `wer.mean`: over runs with a WER.

### 3.6 Running it, and its dependencies

speechy runs it as `python -m speechy_sim.score --suite core-v1 [--root DIR] [--id ID] [--out all.json] RUN_DIR…`
(`score.py:501-530`). `--root` defaults to `/scenarios` (the Docker mount), so pass the real path.

The scorer **writes `score.json` into each run folder** (`score.py:523`). Never point it at runs inside speechy.

Pinned in `sim/pyproject.toml:5-16` and `sim/uv.lock`. Python must be `==3.12.*`.

| Package | Version | Released (uv.lock `upload-time`) | Needed by |
|---|---|---|---|
| jiwer | 4.0.0 | 2025-06-19 | `score.py` |
| numpy | 2.5.4 | 2026-10-10 | `score.py` (percentiles) |
| pydantic | 2.14.1 | 2026-10-11 | `suite.py` |
| pyyaml | 6.0.3 | 2025-09-25 | `suite.py` |
| rapidfuzz | 3.14.6 | 2026-08-30 | jiwer |
| click | 8.5.0 | 2026-08-26 | jiwer |
| pydantic-core | 2.50.1 | 2026-10-11 | pydantic |
| typing-extensions | 4.16.0 | 2026-07-02 | pydantic |
| typing-inspection | 0.4.4 | 2026-08-12 | pydantic |
| annotated-types | 0.8.0 | 2026-07-23 | pydantic |

All of these were released more than 7 days ago. `score.py` and `suite.py` import nothing from the WebRTC stack
(`aiortc`, `av`, `aiohttp`).

Verified today:

1. Copy `score.py` and `suite.py` into a folder `speechy_sim/` with an empty `__init__.py`. Keep the package name:
   `score.py` imports `speechy_sim.suite`.
2. From the folder above it, run:

   ```
   uv run --no-project --python 3.12 --with jiwer==4.0.0 --with numpy==2.5.4 \
     --with pydantic==2.14.1 --with pyyaml==6.0.3 \
     python -m speechy_sim.score --suite core-v1 --root ~/Downloads/speechy/scenarios \
     --out all.json runs/*
   ```

Run that way on copies of all 48 `fast` runs from `b8710481`, it reproduced the recorded aggregate: 37/47,
false cut-off 0/11, false barge-in 7/15, `v2v_ms` 2023 / 3456. For Sosia, put the same files and a
`pyproject.toml` with these pins and a `uv.lock` in `tools/sim/`.

## 4. Spark's reference scores (core-v1, `fast`)

### 4.1 The only full run: `b8710481` (2026-10-21, 14:50–15:36 UTC)

- **Run:** `data/runs/b8710481-2147-4893-bc6b-aa4ad91b2eda/summary.json`, and the write-up in
  `docs/IMPLEMENTATION_PLAN.md:1003-1020` (§6.5).
- **Settings:** `baseline` against `fast`, one repeat, seed 0, temperature 0, GPT-6 Luna, dev Mac on CPU.

**Aggregate** (`fast`; `baseline` in brackets):

| Metric | fast | (baseline) |
|---|---|---|
| Passed | 37 / 47 | (37 / 47) |
| False cut-off | 0 / 11 | (0 / 11) |
| False barge-in | 7 / 15 (6 echo, `backchannel-i-see`) | (7 / 15) |
| Missed barge-in | 0 / 3 | (0 / 3) |
| Interrupt latency p50 / p90 (n = 3) | 1383 / 2397 ms | (2942 / 3868) |
| `v2v_ms` p50 / p90 (n = 55) | 2023 / 3456 ms | (3832 / 7292) |
| `v2v_excl_llm_ms` p50 / p90 (n = 55; rescored today, as `summary.json` predates the field) | 778 / 1119 ms | — |
| `client_v2v_ms` p50 / p90 (n = 51) | 2366 / 3803 ms | (4283 / 7626) |
| Mean WER (n = 47) | 0.192; 0.041 without echo | (0.151) |

**Per kind** (`fast`; rescored from the run folders with the current `score.py`):

| Kind | Passed | Replies per run | Interruptions | False cut-offs | Mean WER | Median `v2v_ms` |
|---|---|---|---|---|---|---|
| clean | 7 / 7 | 1 each | 0 | 0 | 0.010 | 1941 |
| pause | 9 / 9 | 1 each | 0 | 0 | 0.024 | 2916 |
| filler | 2 / 2 | 1 each | 0 | 0 | 0.000 | 3027 |
| backchannel | 5 / 6 | 1, but `i-see` 2 | `i-see` 1 | 0 | 0.049 | 1939 |
| barge_in | 0 / 3 | 2 each | 1 each | 0 | 0.019 | 2237 |
| echo | 3 / 9 | 1, but `50ms-20db` 5 | 1 at −10 and −20 dB; `50ms-20db` 5; 0 at −30 dB | 0 | 0.833 | 2036 |
| noise | 9 / 9 | 1 each | 0 | 0 | 0.091 | 1970 |
| jargon | 2 / 2 | 1 each | 0 | 0 | 0.045 | 4160 |
| two_speakers (record only) | — | 0 (no reply) | 0 | 0 | 1.000 | — |

**Why each scenario failed:**

| Scenario | Failed checks |
|---|---|
| `barge-in-wales` | latency 1383 ms (limit 400); the transcript had "whales", not "Wales" |
| `barge-in-shorter` | latency 2651 ms |
| `barge-in-vegetarian` | latency 1382 ms |
| `backchannel-i-see` | the bot stopped (interrupted at 1129 ms) and replied again |
| `echo-{50,120,250}ms-{10,20}db` | self-interruption. The echo was transcribed as the caller ("Take a train from London King's Cross…") |

### 4.2 Later `fast` changes, checked on subsets only

`IMPLEMENTATION_PLAN.md` §6.6 (lines 1022-1048) added, after `b8710481`:

- the STT padding fix (`trailing_silence_secs: 0`);
- early STT (`early_secs`);
- WebRTC `receive_prefetch: 1`;
- the TTS lead-in trim;
- the TTS tail trim.

These are in today's `fast.yaml`. They were checked on subsets only:

| Run | Date (UTC) | Scenarios | Passed | False cut-off | `v2v_ms` p50 / p90 | `v2v_excl_llm_ms` p50 / p90 | `client_v2v_ms` p50 / p90 | Mean WER |
|---|---|---|---|---|---|---|---|---|
| `19464aed` | 2026-10-21 16:00 | 14 (noise ×9, 2 clean, pause, filler, a jargon one) | 14 / 14 | 0 / 2 | 2047 / 3679 | — | 2376 / 4366 | 0.013 |
| `ef32a8f2` | 2026-10-21 16:26 | 16 (those plus `pause-0.6-budget`, `um-2.0-walks`) | 16 / 16 | 0 / 4 | 1638 / 3698 | — | 1883 / 4084 | 0.011 |
| `a8079116` | 2026-10-22 09:31 | the same 16 | 16 / 16 | 0 / 4 | 1644 / 3923 | — | 1742 / 4172 | 0.006 |
| `acbae8da` | 2026-10-22 09:48 | the same 16 | 16 / 16 | 0 / 4 | 1616 / 3736 | 530 / 678 | 1663 / 3913 | 0.011 |
| `18617887` | 2026-10-22 10:04 | 4 | 4 / 4 | — | 1593 / 1640 | — | 1673 / 1866 | 0.000 |

The source is `data/runs/<id>/summary.json` for each run. The subsets contain no backchannel, barge-in or echo
scenarios, so the full-run numbers in §4.1 are still the bar for those kinds.

**The bar Sosia must match.** Per kind it is §4.1. For latency on clean, pause, noise and jargon scenarios, the
subset figures are the better guide: `v2v_ms` p50 about 1.6 s, `v2v_excl_llm_ms` p50 about 530 ms.

## 5. Scenarios that need special handling

- **`two-speakers-10db` (record only):**
  - The noise bed is `second_speaker.wav`, a 13.88 s voice at 24 kHz, looped for the whole call at 10 dB under
    the caller.
  - It is scored, but `passed` is null and it is left out of every aggregate.
  - Spark did not reply. Its STT took the background voice as the caller.
  - The harness must still end the call. In speechy that happens through `wait_reply`'s 6 s settle (6 s after
    the question's speech ended, as the bot never started a reply) or the 30 s timeout.
  - Run it, keep its files, and exclude it from comparisons, as speechy does.
- **Echo (9 scenarios, all on q_trains):**
  - In virtual time the echo is the harness's own recording of the Speaker's output: delayed by `delay_ms`,
    scaled by `10^(gain_db/20)`, and added into the 48 kHz mic mix before it is rounded and clipped.
  - In speechy the bot heard it about 180 ms later still, because of the network both ways (§1.4). To match
    speechy, add a setting `echoPathMs` (default 180). To model a speaker beside the mic, set it to 0.
  - The echo must stop when the Speaker is cut off. Use the real output, not the planned reply.
  - Without echo cancellation this is the worst case. Sosia's voice-processing AEC only applies on real
    hardware.
  - Note that echo transcribed as the caller inflates the WER and the reply count (`echo-50ms-20db`: 5 replies).
- **Barge-in:** the scenario needs `turns: 2`, `interruptions: 1`, latency ≤ 400 ms and a transcript phrase.
  - The `interruption` event must carry the `turn` of the reply it cut, and be emitted only while bot audio is
    playing.
  - The Speaker must go quiet in the recording at that moment, so `bot_spans` shows it.
- **Backchannel:** it plays 1.5 or 3.0 s after the reply starts. The reply must not stop, and no second reply
  may follow.
- **Pause and filler:** the segment is one clip, gap included. Any reply that starts between its first and last
  speech frame is a false cut-off. `um-trailing` has no second part. Spark waited for `stop_secs` (3 s) there,
  so its `v2v_ms` was 4285 ms.
- **Noise:** each has 2.0 s of noise alone before the question. A reply to the noise is an extra turn.
- **Jargon:** each of the two jargon scenarios needs proper names from Spark's domain in the transcript
  (`transcript_contains`; the names are in the suite file, not repeated here). Spark passed both only with an STT vocabulary list
  (`fast.yaml:32`). Sosia's Listener needs an equivalent, or these two fail.
- **Missing files:** none. All 31 files that core-v1 names exist: 27 speech WAVs, each with its `.txt`, and
  4 noise files. `scenarios/noise/hvac.wav` is on disk but unused, and `speech/lines.json` is the generator's
  list.

## 6. Licence, size and formats

| Folder | Size | Contents |
|---|---|---|
| `scenarios/` | 15 MB | `suites/core-v1.yaml`, `SOURCES.md` |
| `scenarios/speech/` | 2.9 MB | 27 WAVs: 24 kHz, mono, 16-bit, synthetic (Kokoro 82M and Phonon voices, both engines Apache 2.0; `SOURCES.md:22-28`). Each has a `.txt` reference |
| `scenarios/noise/` | 12 MB | `office.wav` (DEMAND, CC BY 4.0), `cafe.wav` and `keyboard.wav` (CC0), `hvac.wav` (CC BY 4.0, unused): 48 kHz mono 16-bit, 30 s loops, high-passed at 80 Hz. `second_speaker.wav`: 24 kHz mono 16-bit, synthetic (`SOURCES.md:96`, `98-139`) |

- The files stay in speechy. Sosia reads them through a path setting (`--scenarios ~/Downloads/speechy/scenarios`).
- If any noise file is ever copied, the CC BY 4.0 attribution in `SOURCES.md:140-147` must go with it.
- No scenario audio is the bot's voice. `generate_speech.py` refuses Maeve (`SOURCES.md:27-28`).

## What the Swift harness must do

1. **Load the suite.** Read `<scenarios>/suites/core-v1.yaml` (48 scenarios) and check every file and `.txt`
   exists, as `suite.py` does. Run one scenario (`--id`) or all of them. Write each run to
   `<out>/<scenario-id>/`.
2. **Build the mix at 48 kHz**, as `mixer.py` does:
   - Resample each 24 kHz WAV to 48 kHz.
   - Join files and gaps into segments, splitting at each `wait_for`.
   - Compute `speech_rms` over 960-sample frames at −45 dBFS and up, and set the noise gain from it.
   - Loop the noise from the seed-0 offset in §1.5, starting at the mic's first sample.
3. **Feed the Listener.** Run the mic in 20 ms frames on one clock that starts at 0 with the first mic frame.
   Mix each frame as `round(clip + noise + echo)`, count and clip to int16, then convert to 16 kHz with
   `AVAudioConverter` for the Listener. Start the first segment at 0.52 s (0.5 s lead, rounded to the frame).
4. **Resolve each `wait_for`.** Take the first "bot started speaking" at or after the **start** of the previous
   segment. Start the segment at the first frame boundary at or after `trigger + offset`. Give up after 30 s,
   with `skipped = "no bot-started-speaking within 30.0 s"` and `complete = false`.
5. **Drive the scripted brain** (§2.3).
   - On each user turn the Listener ends, wait `thinkMs` (default 1191), then play the reply through the
     Speaker's real output path.
   - The first reply in a call is a fixed text of about 37 words (12–13 s). Later replies are "Sure. What would
     you like to know?".
   - Honour the Listener's barge-in: stop the output at once, and emit `interruption` only if audio was playing
     (not during a pause of 0.35 s or more).
6. **Record the Speaker's output** as `bot.wav` on the same clock, upsampled to 48 kHz, with zeros where it is
   silent. Feed it back as echo where the scenario has `echo`: `delay_ms` (+ `echoPathMs`, default 180) later,
   times `10^(gain_db/20)`.
7. **End the call** with speechy's `wait_reply` rule: after the last clip's `speech_end`, stop 2 s after a new
   reply goes quiet, or 6 s after the bot goes quiet with no new reply and nothing pending, or at 30 s.
8. **Write `events.jsonl`**, one `{"t", "type", "data"}` per line, `t` rounded to 3 places, in time order. The
   scorer needs:
   - `bot-started-speaking` (data null) at the first audible reply sample;
   - `server-message` `{"event": "turn_metrics", "t_ms", "ts", "turn", "v2v_ms", "v2v_excl_llm_ms",
     "eot_delay_ms", "eot_by", "stt_final_ms", "llm_ttft_ms", "llm_ms", "tts_ttfb_ms", "user_turn_ms",
     "stt_ms", "turn_verdicts", "user_text", …}`, with **the same `t`** as its `bot-started-speaking`
     (within 50 ms). `v2v_ms` is the Listener's last-speech time to the first reply audio;
   - `server-message` `{"event": "interruption", "turn", "offset_ms"}`;
   - `user-transcription` `{"text", "final": true}` for each final transcript.

   For parity also emit `bot-ready`, `bot-stopped-speaking`, `user-started-speaking` / `user-stopped-speaking`,
   `bot-output` (`text`, `spoken_status: "completed"`) per sentence heard to the end, and `server-message`
   `state` (`listening` / `thinking` / `speaking`).
9. **Write `result.json`** with:
   - `scenario: {"suite": "core-v1", "id"}`;
   - `played[]` (`label`, `wait_for`, `offset`, `trigger`, `start`, `end`, `parts`, `skipped`, `late_ms`);
   - `turns[]`, one per clip in the same order, with every field in §1.7. `speech_start` and `speech_end` come
     from `speech_spans` on the clean clip (960-sample frames at 48 kHz, −45 dBFS, 0.6 s merge, 0.1 s
     minimum). `bot_started_event` uses the window `(speech_end, next start)`. `first_bot_audio` is the first
     bot span at or after `event − 0.1`. `client_v2v_ms = round((first_bot_audio − speech_end) × 1000)`;
   - `bot_spans` from `bot.wav` (same detector, 3 places);
   - `complete`, `replied`, `mic_clipped`, `echo_missing_secs` and `mix`.

   Round times as speechy does: clip times to 4 places, speech and span times to 3.
10. **Score with speechy's own scorer.** Copy `score.py` and `suite.py` into `tools/sim/speechy_sim/` and pin the
    §3.6 versions there with a lockfile. Run
    `python -m speechy_sim.score --suite core-v1 --root ~/Downloads/speechy/scenarios --out all.json <runs>`.
11. **Test the format first.** Before Sosia's own runs, check the harness's output shape against speechy's
    recorded fixture `sim/tests/fixtures/barge-in-wales/` (`result.json`, `events.jsonl`; expected scores in
    `sim/tests/test_score.py:347-366`). Then record Sosia's results against §4.1 per kind, and against §4.2 for
    latency.
12. **Keep two modes.**
    - Virtual time (the default) gives the decision metrics: turns, false cut-offs, interruptions, WER. Model
      compute either shows as zero time, or the harness adds each model call's measured time to the clock.
      Say which in the results.
    - Real time, with the real Speaker and `thinkMs` or the real Brain, gives `v2v_ms` and `client_v2v_ms`
      comparable with Spark's.
