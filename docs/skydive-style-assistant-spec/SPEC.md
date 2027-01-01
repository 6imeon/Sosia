# Sosia — a Skydive-style voice assistant for the Mac — build spec

Status: draft 2, 17 December 2026. Written to be handed to Claude in VS Code and built from.
Name: **Sosia** (S-O-S-I-A; Latin for a double, someone who stands in for you). Chosen 17 December 2026.
It has not been through a trademark check. This document mostly calls it "the assistant".

## 1. What we are building

A Mac assistant you talk to that sees your screen and operates your apps while you watch, in the manner of
OpenAI's Skydive. You press a shortcut, speak, and it starts working: it answers out loud, points at things on
screen, clicks and types for you, and stops to ask before anything that can't be undone.

It must not feel like another app. There is no window and no Dock icon. It is a thin layer over whatever you
are already doing: a small presence at the top of the screen, a second pointer, and a voice.

### Goals

- Voice in, voice out, with turn-taking good enough that you stop thinking about it. Reuse the tuning already
  done in speechy and Spark.
- Sees the screen and acts in any Mac app.
- Feels immediate. First spoken word within about a second of you finishing. First action soon after.
- Small and quick: a native app of a few megabytes plus models fetched on first run.
- The way it reaches Claude is swappable: Claude Code on the Max plan first, the Claude API behind the same
  interface.
- Safe by construction: asks before sending, deleting, paying or submitting; stops instantly; your own input
  always wins.

### Not goals (for version 1)

- Matching Skydive's speed. Skydive runs a model trained to read live video and audio directly, with no public
  API. With stock APIs we will be slower per step. Section 9 says how close we can get and how.
- Windows, Linux, iOS.
- Running the reasoning model locally.
- Long unattended jobs. This is a thing you work alongside.
- A wake word by default. A shortcut starts it. Waking by name is an option, off by default (plan 35).

## 2. What Skydive does (the bar)

From OpenAI's announcement, system card and help pages (launched 14 December 2026):

| Area | Skydive |
|---|---|
| Model | GPT-6.1 Terra. Reads a live video feed of the desktop and microphone audio as audio tokens. No speech-to-text step, no screenshot loop. |
| Feel | Starts acting while you are still talking. Draws on screen to point things out. About 300 clicks a minute in its fastest mode. |
| Surface | A panel that opens top-centre and can be dragged. Default shortcut ⌃Space. |
| Control | Stop button, or Esc twice within a second. Pauses for review before send and delete. |
| Safety | Two monitors run alongside every action: a fast probe and a slower reasoning check. |
| Permissions | Screen Recording, Accessibility, optionally Microphone and Automation (music apps). macOS 26 or later. |
| API | None. |

What matters for us is the list of behaviours, not the model: instant start, talk-over, pointing, a visible
second pointer, a hard stop, and a pause before irreversible steps. All of those can be built.

## 3. What we already have

### 3.1 speechy (`~/Downloads/speechy`)

A Python playground built on Pipecat. Its job is to find good voice settings and prove them with a scored test
suite. **The tuning comes from here.**

- Pipeline: WebRTC in → Silero VAD → speech-to-text per turn → Smart Turn v3.2 → LLM → first-clause and
  sentence chunker → Phonon TTS.
- The `fast` profile is the tuned one.
- A simulator and scorer (`sim/src/speechy_sim/`) with a 48-scenario suite: clean speech, mid-sentence pauses,
  fillers, backchannels, barge-in, echo, noise and jargon.
- Measured on that suite: voice-to-voice excluding the LLM is about 380–550 ms at the median. The LLM is about
  60% of total voice-to-voice time (about 1.6 s all in).
- Time to first token it measured: Gemini 3.5 Flash-Lite 536 ms, Claude Haiku 5.5 542 ms (p95 1,244 ms),
  GPT-5.6 Luna 744 ms.
- Known gaps: barge-in takes about 1.4 s at the median against a 400 ms target; every echo scenario fails
  because there is no echo cancellation; starting the LLM early is not built.

### 3.2 Spark (`~/Downloads/Spark`)

A correction to the starting assumption: Spark is not separately tuned. Its voice worker is a **clean C# port
of speechy's fast profile, with fixes on top**. That makes it the better thing to port from, because the logic
is in one small, readable state machine with tests, and it has no framework underneath it.

- `backend/src/Spark.Speech/Listening/Listener.cs`: the whole listening state machine in about 300 lines,
  counted in audio samples, so it is deterministic and testable.
- Fixes Spark added over speechy: the whole turn is recognised again at each pause; 1.0 s of audio before
  speech start is kept for the recogniser; a loudness gate; a fix for full stops in restored vocabulary; a rule
  that joins a quiet follow-on to the previous turn.
- Hand-written audio features and decoder (`Audio/NemoFeatures.cs`, `Models/Parakeet.cs`), so no Python or
  NeMo is needed at run time.
- Reply side (`backend/src/Spark.App/Voice/`): `ReplyChunker.cs`, `Speakable.cs`, `SpeechTrim.cs`,
  `NumberWords.cs`.
- Design rules in `docs/design/voice.md`, and visual concepts in `docs/design/voice-concepts/`. One of them,
  "C Edge" (`1c-edge.html`), is already close to Skydive's look.
- The orb is a WebGL shader in `frontend/src/pages/voice/orb.ts`.

**Licence.** Spark is the owner's own project, so its code, including the orb shader, can be ported and
reused directly. See section 14.

### 3.3 JOSIE (github.com/Goekdeniz-Guelmez/JOSIE)

A native Mac voice assistant in SwiftUI with MLX. The repository holds only its website; the app's source is
private and there is no licence, so it gives ideas, not code.

- It confirms the shape works natively on a Mac: echo cancel → Silero VAD → Smart Turn v3 → speech-to-text →
  LLM → TTS, all in one Swift app.
- It lets you pick the LLM, including Claude's Messages API and OpenAI-compatible endpoints.
- It offers Parakeet and Apple's on-device recogniser as speech-to-text options, and Kokoro and Phonon for
  speech.
- It does not see the screen or control anything. That half is ours to build.

## 4. Decisions

| Question | Decision | Why |
|---|---|---|
| Language | **Swift 6**, one native app | Every hard part is an Apple framework. See 4.1. |
| Shape | Menu-bar agent, no Dock icon, no window | "Not another app". |
| Speech stack | Port Spark's listener and reply code to Swift, keep the models | It is the tuned, tested version. |
| Speech-to-text | Parakeet TDT 0.6B v3 first; benchmark Apple's SpeechAnalyzer | Parity first, then see if the built-in one is good enough to drop 670 MB. |
| Text-to-speech | Gradium Phonon, run in process through Gradium's Swift package (Core ML) | Already chosen and tuned; no helper, no Docker; first audio in 16–21 ms on this Mac (plan 04). |
| Reasoning | Claude, behind a `Brain` protocol. **Claude Code on the Max plan first**, Claude API second | Runs on the subscription today with no API key; the API adds batched computer actions. See section 7. |
| Seeing | Accessibility tree first, screen frames second | Text is faster and cheaper than pixels. |
| Acting | Accessibility actions first, synthetic mouse and keys second | Faster, exact, and doesn't take your pointer. |
| Look | **Look 1 (Edge)**; see section 10 | Chosen 17 December 2026: it looks best, and it is closest to Skydive. |

### 4.1 Why Swift, and not Rust or a web shell

The request was "quick and not a big file". Checked on this machine: Swift 6.4, Xcode 27.0, rustc 1.96.0,
macOS 26.6.2, Apple M3 Pro, 18 GB.

| Need | Swift | Rust | Electron or Tauri |
|---|---|---|---|
| Screen capture (ScreenCaptureKit) | Native | Bindings, thin and lagging | Needs a native helper anyway |
| Echo cancellation with the true playback signal (AVAudioEngine voice processing) | Native, one flag | Bindings or your own canceller | Browser canceller only |
| Accessibility tree and actions | Native | Bindings to a C API, painful | Native helper |
| Click-through overlay above everything, hidden from capture | NSPanel, a few lines | Possible, much more code | Awkward, heavy |
| Global shortcut, event tap, menu bar item | Native | Crates, uneven | Plugins |
| Orb shader | Metal or SwiftUI shader | wgpu | WebGL (could reuse Spark's as is) |
| App size | A few MB | A few MB | 100 MB+ (Electron), 10 MB+ and a helper (Tauri) |
| Start-up | Instant | Instant | Slow (Electron) |

Rust would be as fast and as small, but most of this app is calls into Apple frameworks, and in Rust each of
those is a fight. Use Rust only where it already exists: Phonon's core is Rust, and Gradium ships it as a
prebuilt framework with a Swift wrapper, so it links straight into the app (plan 04).

Speed does not come from the language here. Capture, audio and model inference all run in system or native
libraries either way. It comes from the design in section 9.

### 4.2 Size

| Piece | Size | When |
|---|---|---|
| The app itself | about 5–10 MB | Download |
| ONNX Runtime | about 35 MB (estimate) | Download |
| Phonon runtime (`PhononCore`, linked in) | check actual | Download |
| Phonon voice model (`phonon-31m-en`, Core ML) | 94 MB, plus a compiled copy | First run |
| Silero VAD v6.1 | 2 MB | Bundled |
| Smart Turn v3.2 | 8.7 MB | Bundled |
| WeSpeaker ResNet34-LM (plan 83) | 27 MB | Bundled |
| Parakeet TDT 0.6B v3 (int8) | about 670 MB | First run |

So: an app of roughly 110 MB that fetches about 700 MB once. If Apple's recogniser passes the benchmark, the
700 MB goes away and ONNX Runtime is only needed for the three small models. Memory with Parakeet loaded is about
1.5 GB.

## 5. Architecture

```
                         ┌───────────────── the assistant (one Swift process) ─────────────────┐
  microphone ─► AudioIO ─► Listener ─► turn text ─┐                                             │
  (echo-cancelled)  ▲      (VAD, Smart Turn, ASR) │                                             │
                    │                             ▼                                             │
  speaker ◄─ AudioIO ◄─ Speaker ◄── words ──── Brain ◄──► Claude Code  /  Claude API            │
              (playback) (chunk, clean, TTS)      ▲ │                                           │
                                                  │ └─ tool calls ─► Safety gate ─► Hands ──► your apps
  screen ─► Eyes (frames + accessibility tree) ───┘                     │        (AX, events)   │
                                                                        ▼                       │
                                             Overlay (island / notch / pointer / drawings)      │
                         └───────────────────────────────────────────────────────────────────────┘
```

Swift packages, one per box, so each can be built and tested alone. They sit in `Sources/Core` and `Sources/Base`; the app is
in `Sources/App`, and what it can do in `Sources/Features`. A folder uses what is below it, never what is above: App,
Features, Core, Base (plan 86).

| Package | Does | Ported from |
|---|---|---|
| `AudioIO` | Mic capture at 16 kHz mono with voice processing on; playback at 24 kHz; level meters. A listen mode captures the mic alone, without voice processing or ducking, to hear the name while asleep (plan 35) | New |
| `SpeechModels` | Silero VAD, Smart Turn, Parakeet (features, decoder) and WeSpeaker on ONNX Runtime | `Spark.Speech/Models`, `Spark.Speech/Audio` |
| `Listener` | The turn-taking state machine; emits speech start, early words, turn end, interrupt | `Spark.Speech/Listening` |
| `Speaker` | Reply chunker, text clean-up for speech, trim, TTS client, playback queue with interrupt | `Spark.App/Voice` |
| `Brain` | Protocol plus `ClaudeCodeBrain` (Max plan), `CodexBrain` (ChatGPT plan), `APIBrain` (API keys); the tool server; tool loop | New, with launch code from Lathe |
| `Eyes` | ScreenCaptureKit stream, latest-frame store, accessibility snapshots | New |
| `Hands` | Accessibility actions, synthetic events, the ghost pointer's position | New |
| `Safety` | Risk rules, confirm gate, stop, input priority, action log | New |
| `Overlay` | The panel, the looks, the orb, drawings | Spark's orb and concepts |
| `WidgetFacts` | What a widget shows, the model's lines for one, and fetching the live ones (plan 57) | New |
| `App` | Menu bar item, shortcut, permissions, settings, keys in the Keychain | New |

## 6. The voice loop

Port these exactly. They were found by measurement, and small changes move the scores.

### 6.1 Listening (`Listener.cs` → Swift)

| Setting | Value |
|---|---|
| Voice detector | Silero VAD **v6.1** (not v6.2), 512-sample windows (32 ms) at 16 kHz |
| Speech threshold | 0.7; **0.85 while the assistant is speaking**. Change the threshold only; do not reset the detector |
| Loudness gate | Minimum volume 0.6, measured BS.1770 K-weighted over 400 ms, smoothing 0.2 |
| Below the gate (plan 123; not in Spark) | The detector isn't asked. It hears those windows, in order, before the next one that is loud enough, so every answer that counts is the same |
| Start / stop | 6 windows each (about 0.2 s) |
| Detector reset | Every 5 s |
| Turn end | Smart Turn v3.2 on the last 8 s with 0.7 s lead-in; above 0.5 means finished |
| Wait after a finished sentence | 0.3 s. A sentence is finished if it ends in `?` or `!`, or in `.` unless the last word is a trail-off word. An ellipsis never counts |
| Trail-off words | a, an, the, and, but, or, so, because, if, to, of, for, with, about, from, in, on, at, by, as, than, like, um, uh, er, erm, hmm, my, your, our, their, his, her, its, this, that, these, those |
| Hard end | 3 s of silence ends the turn whatever the model says |
| Recogniser | Parakeet TDT 0.6B v3, int8 ONNX, 4 threads; 68–100 ms per turn on Apple silicon |
| What the recogniser is handed (plan 83; not in Spark) | The turn's sound without the quiet before and after the words. Fewer than 1.5 words for each second of speech: heard again in two pieces, and the fuller answer wins |
| Audio kept before speech start | 1.0 s |
| Early recognition | Fire on the second window of the pause (at least 0.05 s in: 64 ms), 128 ms before the stop is confirmed |
| Keep words after | 10 s; longest single recognition pass 30 s (a turn has no length limit) |
| Padding | No trailing zeros. Restore vocabulary after decoding |
| Interrupt | Needs 0.4 s of speech **and** at least 2 words; otherwise it's ignored (a cough, "mm"). Sosia change (plan 100): a stop phrase said alone interrupts however short it is. Under 0.2 s only the plain ones count ("stop", "cancel", not "wait"), and none with "Only my voice" on. Up to 2 s of speech in which no stop was heard is heard once more, with the 0.2 s before it. While presenting (plan 111), its name said alone interrupts too, and a short sound that was dropped is heard again with the question that follows within 2.5 s |
| Warm-up | Run each model once at start, at input lengths from 0.5 to 8 s |

### 6.2 Speaking (`Spark.App/Voice` → Swift)

- **Chunking** (`ReplyChunker.cs`): speak the first clause as soon as it has 4 words and reaches `, ; : — –`
  followed by a space. After that, whole sentences up to 300 characters. Flush at the end of each assistant
  message so words before a tool call are spoken. After 1,500 characters say "The rest is on screen." The sentences of a drawing don't count (plan 100).
  Sosia change (plan 12): only words before the first tool call are spoken at once. Words between tool calls
  are dropped, and words after the last one wait for the end of the reply (or until they pass 160 characters).
  Sosia change (plan 53): initials ("U.K.") and more abbreviations ("St.", "Ltd.") don't end a sentence unless a word
  that opens one follows.
- **Clean-up** (`Speakable.cs`, `NumberWords.cs`): turn markdown, numbers, units, dates and symbols into
  speakable British English. Phonon is also given "read" as it sounds, "reed" or "red", where the sentence
  settles it, and "resume", "refuse", "lead" and "sea bass" likewise. Words it says wrongly are respelt (plans 45
  and 53). Sosia also writes out what Spark's rules don't cover: keys ("Esc", "⌘S"), menus, more units,
  abbreviations and initials ("U.K."), and, for Phonon, file names,
  single letters and words it says rightly only in small letters.
- **Voice**: Phonon `phonon-31m-en`. The standard voice is "Deep calm man", made for Sosia; "Low calm woman" and
  Spark's Maeve (en-GB) are the other choices (plan 45). Spark ran Phonon through the `ptts-openai-server` helper and
  read PCM at 24 kHz in 0.1 s pieces; Sosia runs it in process and takes each 80 ms chunk as it is made
  (plan 04). Chunks are spoken in order; the queue is tagged with a generation number so an
  interrupt drops everything queued.
- **Trim** (`SpeechTrim.cs`): cut silence below −50 dBFS; keep 50 ms lead-in on the first chunk and 150 ms
  tail.
- **Interrupt**: fade out over 150 ms.

### 6.3 What a native app lets us fix

These are the gaps speechy measured. Being one process with direct audio access closes most of them.

| Gap | Fix |
|---|---|
| Echo scenarios all fail | `AVAudioEngine` voice processing on the input node. It cancels against the real playback signal. Then try dropping the 0.85 threshold back toward 0.7 while speaking. |
| Barge-in 1.4 s | With echo gone, allow interrupt on the first recognised word while speaking. Run recognition on partial audio during assistant speech. |
| LLM not started early | Start the request when Smart Turn first says "probably finished"; cancel it if you carry on. See 9. |
| Assistant "remembers" saying things it was cut off from | On interrupt, trim its last message in history to the words actually played. |
| Silence during long work | After 12 s without speech, say a short progress line. Not while a step runs, for up to 30 s, since the user can see it work; never with replies on screen (plan 22). |

### 6.4 Rules carried over from Spark's voice design

- Approvals are never given by voice. Use a key press (Return) or a click. A recogniser error must not approve
  anything. With "Ask when risky" (plan 23), the owner's words decide whether a step of a kind they let through
  asks at all, so a mis-heard request word can let such a step go. That is the owner's choice in Settings; every
  kind can be set back to Always ask.
- Only one voice speaks. If a sub-task reports, the main voice reads its result.
- The note that tells the model it is in a voice conversation goes on the user message, not in the system
  prompt, so the prompt cache stays warm.

## 7. The brain

One protocol, so the model is a setting:

```swift
protocol Brain {
    /// Start or continue a turn. Events stream back as they happen.
    func send(_ input: TurnInput) -> AsyncThrowingStream<BrainEvent, Error>
    /// Stop generating now (barge-in or Esc Esc).
    func cancel()
}
struct TurnInput { var text: String?; var audio: AudioChunk?; var frame: ScreenFrame?; var ui: UISnapshot?; var toolResults: [ToolResult] }
enum BrainEvent { case words(String); case audio(AudioChunk); case toolCalls([ToolCall]); case done }
```

### 7.1 Any model, and the two Claude brains

Since plan 47, Sosia doesn't know which company its model comes from. A way to reach a model is one `Connection`: its
name, how it is paid for, whether it is ready, its models, and how to make a `Brain`. Everything that differs between
providers is behind it. To add one, write it and put it in `Connections.all`. Each connection keeps its own model,
effort and fast mode, and its key has a Keychain entry of its own.

The first two connections were both Claude (decided 17 December 2026).

**ChatGPT on the owner's plan (plan 48)** is the third. Sosia runs OpenAI's own unmodified `codex app-server` and talks
to it over stdin and stdout.

- Its conversation is isolated: only Sosia's tools, no shell, no files, none of the owner's own Codex setup. Sosia
  checks that Codex confirms this, and doesn't start on one that doesn't.
- A session for research, flight prices or checking a video has web search and nothing else of Codex's. The owner's own global Codex instructions still reach it.
- Any command, file change or MCP call that appears all the same ends the turn and the program.
- Nothing said or seen is written to disk. The environment is an allowlist, with no `OPENAI_*` variable.

**OpenAI with an API key (plan 49)** is the fourth: the Responses API, with `store: false`, Sosia's own tools, and web
search in a session for research, flight prices or checking a video. It shares one turn loop with path B (`APIBrain`); each maker adds only its format. Not yet
tried with a real key.

**Models the owner adds (plan 51)** follow: a provider or an address, a key if it needs one, and a model.

- They all speak Chat Completions, over the same turn loop. Fields Sosia doesn't know go back unchanged, unless the
  server refuses them.
- The address is `https`, or plain `http` on this Mac only. Settings says where words and pictures will go.
- A model is added only once it has called a tool and named three colours in a made-up picture.
- The address and model are saved with the settings, the key only in the Keychain. Removing a row removes both.
- Without web search of its own, a session for research or checking a video uses the first ready connection that has it, and
  Sosia says which.

Claude has no audio or realtime API, so speech is handled locally, on every connection: local recogniser → model →
local voice. That is exactly the stack we already have tuned. **Speech stays on the Mac.**

The two Claude connections differ only in how Sosia reaches Claude. Every connection sits behind the `Brain` protocol
and uses the same tools (7.4), so `Listener`, `Speaker`, `Eyes`, `Hands`, `Safety` and `Overlay` don't care which one
is running.

| | Path A: Claude Code on the Max plan | Path B: Claude API |
|---|---|---|
| Pays with | The owner's Max subscription limits | An API key; Max's monthly API credits cover it up to their limit |
| Available now | Yes | No, until an API key is created (claim the credits in the Claude Console) |
| Computer control | Sosia's own tools only | `computer_toolset`, with batched actions, plus Sosia's tools |
| History and cache | Owned by Claude Code | Owned by Sosia |
| Build | First | Second; compare on the section 9 targets |

**Model** (both): start with `claude-opus-5-5`, effort `low`. Benchmark `claude-sonnet-5-5` and
`claude-haiku-5-5` in Phase 0 and choose on measured time-to-first-token and task success. Thinking cannot be
turned off on Opus 5.5; effort is the control. Fast mode (`speed: "fast"`) is an API setting; check whether
Claude Code exposes it.

**A short prompt (plan 123).** The standing prompt has what every conversation needs: the rules, how to act, and a line for each
thing Sosia can do. How to use what is seldom used comes when it is needed, once in a conversation: with the turn's note, when the
owner's words or what is there call for it, else with the tool's first result, or when the model asks `help` with `how`. It is
told again after the conversation was made shorter, lost or begun afresh. It goes through the tool host, so it is the same on every
connection. It never changes what asks first.

### 7.2 Path A — Claude Code on the Max plan (build first)

Runs on the owner's Max subscription with no API key. Research and reasoning are in
`docs/research/claude-subscription-connection.md`.

- **Installed at a click (plan 124).** Without Claude Code, or with one too old, Settings runs its maker's own installer, then
  `claude auth login --claudeai`, both out of sight. The sign-in page opens in the browser. Codex is installed the same way.
- **One process per conversation.** At wake, start one unmodified `claude -p` with
  `--input-format stream-json --output-format stream-json --include-partial-messages`, and keep it running
  for the whole conversation.
- **A conversation lasts across sleep (plan 36).** Settings → Working sets how long: Off, 10 minutes,
  1 hour (the default) or 8 hours.
  - Sleep still halts Sosia's own work first (§11). Background task sessions run on after a quiet spell or the
    shortcut (plan 37); Stop and Esc twice end them, but ask about jobs handed over (plan 104). Other open cards stay, marked stopped.
  - A wake within the time carries on with the same process. Its first turn says how long Sosia slept, why, and
    what sleeping stopped. Stopped work goes on only when the owner asks.
  - The checklist, the mark count, the whiteboard and the screen text stay with the conversation.
  - If the process was replaced meanwhile (a brain setting changed, or path B, which starts over at every sleep),
    that turn carries the recap.
  - A talk past 150,000 tokens is started afresh the same way while it is quiet, or at sleep (plan 100).
  - When the time runs out asleep, all of it goes and the process starts over, warm. The next wake is a new
    conversation. Each recognised turn is written as one user frame. Text deltas go straight to the
  `Speaker`.
- **Only Sosia's tools.**
  - Claude Code's own tools are off: `--tools ""`, plus `--restricted` as a second fence.
  - Sosia's tools come from `--mcp-config` as an in-process server (`"type":"sdk"`): the CLI sends each MCP
    message to Sosia over its own control channel, so there is no second process or socket. Measured and
    agreed in plan 02; the fallback is the Sosia binary as a stdio MCP server.
  - Also set: `--strict-mcp-config`, `--setting-sources ""`, `--settings '{"disableAllHooks":true}'` (plan 31),
    `--allowedTools mcp__sosia__*`, `--permission-prompts none`, `--system-prompt-file`.
  - A research session (plan 32) is one exception: `--tools WebSearch,WebFetch` and
    `--allowedTools WebSearch,WebFetch,mcp__sosia__*`, with a limit of 30 turns. It has no screen tools.
    Flight prices (plan 60) and checking a video (plan 119) are the others: `WebSearch` alone, with limits of 5 and 6.
  - A job handed over (plan 87) isn't a brain. It is the owner's own Claude Code at work, with its own tools and in its auto
    mode, in the project's folder (`ClaudeJob`). Its flags are kept apart from these. With Codex (plan 88) it is a `codex app-server` of its own
    (`CodexJob`), with Codex's tools and two of Sosia's, for its steps and its questions. With Grok Build (plan 91) it is a
    `grok agent stdio` of its own (`GrokJob`), with Grok's tools. With OpenCode or Hermes (plan 94) it is an `opencode acp` or
    a `hermes acp` of its own (`AcpJob`), with their tools.
- **No extra round after a silent step (plan 33).** When a turn ends without words after a step, the CLI adds a
  "no visible output" prompt, which costs a model round of about a second. The conductor's CLI gets
  `CLAUDE_CODE_TERMINAL_MCP_TOOLS`, naming every Sosia tool but the two looks and `wait_for_user`, so a turn may
  end silently after a step and the done knock says it is done. The variable is not in Claude Code's published
  docs (`docs/research/latency.md` §4b); a CLI that ignores it only brings the extra round back. Tasks and
  research keep the prompt.
- **The login stays in Claude Code.** Sosia never reads, stores or forwards it. Sosia does **not** use Lathe's
  relay design (`ANTHROPIC_BASE_URL` pointed at a local server).
- **Taken from Lathe** (`~/Downloads/lathe/shell/Sources/LatheCore/ClaudeCli.swift`):
  - the environment allowlist (no `ANTHROPIC_API_KEY`, proxy or `CLAUDE_CODE_*` variables);
  - an empty working directory;
  - `posix_spawn` in its own process group, with one kill;
  - the minimum-version check;
  - the sign-in, model-list and usage reads;
  - plan-limit messages in plain words, with the reset time.
- **No `computer_toolset`** on this path. Screenshot, click, type, key and scroll are Sosia's own tools (7.4).
- **A step that doesn't go through (plan 100).** When the reply is still being written 1.5 s after a step was refused, Sosia
  stops it and says what the step answered; the reply goes on from there. At most three times a turn.
- **Interrupt.** Barge-in and Esc-Esc cancel Sosia's own tool calls at once and send an `interrupt` control
  request. Mid-task, barge-in stops only the speech, and the words steer the task (§9 point 9). If the CLI
  doesn't answer within 1 s, kill the process group; the next turn starts a fresh process (there is no transcript to `--resume`, because of `--no-session-persistence`).
- **Heard words.** Claude Code owns the history, so it can't be trimmed after an interrupt (6.3). Instead, the
  next user frame says where the user cut in.
- **Unknowns**, measured in Phase 0: time to first token through the CLI; whether images from MCP tools reach
  the model; interrupt time; many tool steps without a prompt.

### 7.3 Path B — Claude Messages API (build second)

Needs an API key. The Max plan includes monthly API credits that cover the Messages API; claim them in the
Claude Console.

- **Endpoint**: `POST /v1/messages`, streaming, raw HTTP (there is no official Swift SDK). The key lives in
  the Keychain.
- **Computer control**: add `{"type": "computer_toolset_20260801"}` to `tools`. No beta header. It gives
  screenshot, zoom, clicks, drag, scroll, type, key and wait. Coordinates are in the pixel space of the
  screenshot you sent. **It can return several actions in one response, to be run in order.** That is the
  single biggest speed-up available, and the main reason to build this path.
- **History**: keep it append-only. On current models, removing old screenshots from history invalidates the
  thinking blocks that follow. Use prompt caching on the system prompt and tools; try the message threads beta
  (`message-threads-2026-08-12`) to send only new messages each turn.
- **Screenshots**: up to 2,576 px on the long edge. About 1,000–1,800 tokens each. Send a downscaled frame by
  default and let the model `zoom` when it needs detail.
- **Research** (plan 32): a research session sends the server tools `web_search_20260318` and
  `web_fetch_20260318`, each with `max_uses` 10, and no `computer_toolset`. It runs up to 30 rounds, and a
  `pause_turn` carries on. Citations on text blocks are kept in the history. A search for flight prices (plan 60)
  sends `web_search_20260318` alone, with `max_uses` 3, for up to 5 rounds. So does a check of a video (plan 119), for up to 6.
- **Refusals**: check `stop_reason` before reading content; handle `refusal` by saying so out loud.
- **Do not force `tool_choice`**: it returns a 400 on current models.
- Check the exact request shapes against the computer use page in Claude's docs before coding; this section
  records what was read on 17 December 2026.

### 7.4 Sosia's tools (both paths)

| Tool | Purpose |
|---|---|
| `ui_snapshot(scope)` | The focused window's accessibility tree as compact text, each element with a short id, role, label, value and frame |
| `ui_act(id, action, value?)` | Press, set value, focus, select, show menu on an element by id |
| `do(steps)` | Up to 12 steps in one go, each naming its control by label. Each is found on a fresh look, goes through the same rules and questions as on its own, and the list stops at the first surprise (plan 67) |
| `tabs(action: close or keep, which?)` | The browser tabs Sosia opened itself, in front or not. It can't name one of the owner's (plan 109) |
| `open(app or url, display?, just_look?)` | Launch or switch. With `just_look`, the page is only to find something out: its tab closes when the reply is over (plan 109). With `display`, or while Sosia keeps to one screen, the window it opened moves onto that screen (plan 28) |
| `screens(only? or all?, because)` | Lists the screens, sets "use this screen only", or lifts it. Only the owner's words change it: moving it needs them to have spoken of screens, lifting it needs them to have asked for more than one (plan 28) |
| `point(x, y, label?)`, `highlight(rect, label?, name?)`, `clear_marks()` | Draw on the overlay to show the user something. `clear_marks` takes the widgets away too, except timers |
| `draw(shape, id or rect or x,y, from?, points?, color?, label?, sticky?, name?)`, `write(text, id or x,y, color?, size?, font?, bold?, italic?, sticky?, name?)` | Pen marks (arrow, circle, underline, tick, cross, line) and short text on the overlay; they fade unless sticky. Each returns an id (`m4`). A colour is a name or any hex code; written words take any installed font and any size that fits on the screen (plan 27) |
| `note(text, id or rect?, display?, sticky?, line?, size?, color?, text_color?, font?, bold?, italic?, name?)` | A box of up to 600 characters that Sosia places near what it is about, or in the screen's emptiest spot, light or dark to suit what is behind. With an anchor it is a callout: a little away, with a curved line to the thing (plan 25). Small, medium or large, or any size in points that fits on the screen. On request it takes any card and word colour, any installed font, bold and italic; Sosia says when the words are hard to read (plan 27). It stays until removed, or for a while with `sticky: false`; the owner can close it with its ×. At most 20 show (plan 24; four until plan 115) |
| `<note at? name? size? display? sticky?>words</note>` in the reply | Not a tool: how the model writes any note that needs no colour, font, exact size or `rect` (plan 54). Sosia takes it out of what is said and shows it as it is written. A line starting `# ` is a title, one starting `- ` an item. Its id comes with the next tool result, or the next turn's note |
| `<card weather="London"/>`, or `<card>lines</card>`, in the reply | Not a tool: a widget (plan 57). A live one names what is wanted (`weather`, `rain`, `money`, `time`, `from` and `to`, `departures`, `timer`, `calendar`, `mac`, `flight`, `fares`, `news`) and Sosia fetches the facts. A written one holds short lines, drawn as they come: a figure, facts, bars, a line, a table, a list, steps |
| `card_size(by? or screen? or usual?, card?, all?, always?)` | Makes a card bigger or smaller, only when the owner asks (plan 115): so many times its size now, a share of the screen, or its usual size. The newest, one by name, all, or `always`, which is saved. `size="60%"` in a card's tag does it at once |
| `news(action, number?, words?, from?, because)` | Opens a story of a news card in the owner's browser, or has Sosia read the headlines aloud (plan 114). No answer has a word of them. `because: screen` waits for a click |
| `watch(action, about?, because)` | Follows the video in the app in front with the owner (plan 119): `start`, only when they ask; `look`, for what was said and how it held up, as data; `finish`, for the summary. When the owner's words in this turn don't plainly ask for a video to be watched or checked, `start` waits for a click |
| `doing` on every tool | Two to four words for what Sosia is doing, shown under the orb while the tool runs. A step that changes an app is still named for what it does, such as "Pressing space" (plan 24) |
| `change_marks(changes[{id or name, color?, text_color?, text?, size?, font?, bold?, italic?, move?, to? or to_rect?, scale?, sticky?, remove?}])` | Change marks already on screen by id or name, leaving the rest alone (plan 14). `to` moves a mark onto a new element or rect: a note is placed again near it (plan 25). Colours, fonts and sizes change only when the owner asks; `color: auto` gives a note its own look back, and a mark keeps its look when moved or rewritten (plan 27) |
| `wait_for_user(step, seconds?)` | While teaching, or for a step Sosia may not do, waits for the owner to do the step shown: a click (named by what it hit), Return, typing or speech, or up to 90 s. The pill says "Your turn" and the step, shortened at a word past 40 letters in all. After two waits in a row that nothing came of, a third is refused (plan 118). The owner's input then is expected, not a takeover (plan 26) |
| `media(action, app?, uri?, playlist?)` | Play, pause, skip or check Spotify or Music with commands that never toggle (plan 14) |
| `transcript(show)` | Show or hide the transcript captions under the island, when the user asks |
| `plan(set? or changes[{change, item?, text?}]? or clear?)` | The task's checklist, at most 12 items, shown on the island and in the transcript box; every acting tool's result ends with the current item (plan 17) |
| `task(action: start, tell, look, ask, show, update, done or stop, title?, app?, id?, words?, when_done?, kept?, terms?, turns?, still?, review?, step?, state?, question?, answers?)` | Work that runs on in another app becomes a task, shown as a round app icon with a status ring beside the island; a click opens its card. Up to six on the board, and any research that waits its turn (plan 55). Needs you only with a question; the card's answers are the owner's click. Done ones tick, then leave; Stop on a card ends one; Esc twice ends all, but asks about jobs handed over (plans 29, 104). A started task runs in a brain session of its own, at most three at once; `tell` passes it the owner's own words from this turn (plan 30), or in `words` what the two agreed, shown whole first for one press. What was agreed is kept until it has gone (`kept`), and `when_done` sends it when a job handed over is finished (plan 103). `look` reads such a job's own notes, `ask` asks its agent on the side, `show` puts its latest picture up (plan 102) |
| `research(action: start or sources, app, question?)` | Starts a quiet research session about an app, shown as a task card. Three run at once beside the tasks; more wait their turn on a card and start by themselves, and one app has one at a time (plan 55). It searches and reads the web only, then saves a guide; `sources` lists the guide's pages so Sosia can open them on another screen when asked (plan 32) |
| `save_guide(text, sources)` | A research session's own tool: saves the app's guide, up to 12,000 characters, with up to 10 web addresses (plan 32) |
| `report(state, step?, question?, answers?)` | A background task's own tool: its status on its card (working, waiting on its app, needs you, done, failed). A task has only the looking and acting tools, `ask_confirm`, `report` and `research` (plan 32); its `type` takes `owner_words`, the owner's words that back the text (plan 30); without them Sosia asks the owner first, showing the text's first line (plan 40) |
| `pace(pace: steady, quick or fastest)` | How fast Sosia acts, when the user asks in their own words; "go faster" and "slow down" said alone are heard by Sosia itself (plan 18) |
| `replies(mode: spoken or on_screen)` | Whether Sosia's replies are spoken or shown in a note on the screen, when the user asks; saved to the setting (plans 19, 22 and 56) |
| `finish(did, checks)` | Ends a job of three or more steps: words that must show or be gone, files that must be there or not. Code looks afresh and answers for each: yes, no, or not sure. Also the last part of a `do` (plan 70) |
| `routine(action, name, …)` | Keeps a checked job as steps, does one again with no model between the steps, or forgets one. Keeping and forgetting always wait for Return. Not a task tool (plan 71) |
| `history(day?, words?)` | What Sosia did, from its own records. Not a task tool (plan 70) |
| `help(about?, card?, show?, how?)` | Sosia's own handbook: what it can do, where that is and how it is now. `card` shows a few things to say, under the island (plan 96). `show` opens that place in Sosia's windows with a ring round it; the owner clicks. `how` tells the model how to use one of its own tools (plan 123). Not a task tool (plan 95) |
| `remember(text or forget, never?, because)` | Keeps one line in the owner's notebook, or forgets one, when they ask. Always waits for Return. Not a task tool (plan 68) |
| `planner(action, title?, when?, …)` | Adds a reminder or an event, or reads a day, through EventKit. Never changes or deletes one. Offered only when its switch is on, like the next three; none is a task tool (plan 73) |
| `find_files(words, kind?, folder?)` | Paths from Spotlight. Reads only |
| `undo(because)` | Puts back what the last job set or typed, checked to be as it was, and says what can't be. Always waits for Return |
| `when(action, say?, at?, repeats?, folder?, file?, from?, device?, becomes?, …, because)` | Something to tell the owner later: at a time, when a new file is in a folder, when somebody writes (plan 81), or when a device at home changes (plan 82). Kept on Return |
| `home(action, names?, room?, kinds?, to?, …, because)` | Looks at or changes the owner's home through their Home Assistant: lights, blinds, speakers, heating, locks. Speaks on a speaker, or passes words to an Echo. Off until turned on; locks, doors, plugs and the like ask (plan 82). Shows a camera's live picture on a card, which the model never sees (plan 84) |
| `review(action, id?, with?, title?, called?, could_be?, seen?, priority?, name?, moves?, from?, to?, x?, y?, good?, did?, anyway?)` | Goes through the owner's site, slides, app or game with them (plan 106): `start`, then `note`, `split`, `join` or `drop` for each remark, `pause`, `go_on`, `finish`, `show`. It changes only the list. While it is on, no tool acts in any app. The finished list goes aside before Sosia's own next step, and `fixed` writes down what it changed (plan 110). Once an agent or Sosia has worked on it: `check`, then `look` and `settle` for each (plan 107). For what moves, `moment` picks another strip from the film (plan 108) |
| `present(action, …)` | Sosia as the presenter (plan 111). `read` reads the documents, the deck or a project's code the owner named, after a press; `look_up` finds passages in what was read for this presentation, also while it is on; `draft`, `change` and `script` write and read the script, with what is said in short, the likely questions and the closing words; `open` shows it. `check`, `rehearse` and `run` do it: `run` only what was approved with a click. What a check finds, Sosia corrects itself from what the page had, and checks again, twice at most; the owner keeps or undoes it. `pause`, `go_on`, `back`, `skip` while it is on; `show` brings another product or a slide on for a question; `diagram` draws on a board of the presentation's own, to answer how something works (plan 113); `wrap_up` says the closing words, `end` takes it off (plan 112). While one is on, most other tools aren't used |
| `connector(action, name?, tool?, arguments?, because)` | What a connected service can do (`tools`, `about`), one thing done with it (`call`), the rest of a long answer (`more`), or the window where they are (`show`). Offers to connect one it is ready for. Looks go at once in those; the rest asks (plan 85) |
| `agents()` | Which Claude Code sessions run on this Mac, and the Codex, Grok Build and OpenCode conversations of the last hour, with Grok Build's that are open, and how each is, with Sosia's own tasks, and a card of them. Only when asked; reads no conversation (plans 87, 88, 91, 94) |
| `hand_over(action, name?, job?, agent?, id?, commit?, uncommitted?, terms?, turns?, still?, review?, because)` | Gives a new coding project to the owner's own Claude Code, Codex, Grok Build, OpenCode or Hermes (`start`), or goes on with one, on the board or from before (`carry_on`). Both always wait for Return. From then on it is a task on the board. `projects` lists those from before, and asks nothing. As many at once as the owner set, two at first, and one in each project: otherwise `busy`. When the agent isn't ready, a card offers to get it ready (`not_ready`). Not a task tool (plans 87 to 94, 104) |
| `shortcut(name, input?)` | Runs one of the Shortcuts the owner added. Always waits for Return |
| `script(source)` | Runs an AppleScript that the question shows whole. Always waits for Return. Never presses keys, clicks or holds a password |
| `call(name?, by_name?)` | A new name for Sosia, and whether it answers only when called by it, when the owner says so in their own words; saved to the settings. Not a task tool (plan 35) |
| `diagram(add?, link?, change?, remove?, clear?, say?, because)` | Boxes and arrows drawn while the user explains, changed by name: in the whiteboard app in front when Sosia knows it (Excalidraw, draw.io), else on the overlay (plan 20). `clear` takes away only what Sosia drew (plan 39) |
| `sketch(parts[{path or text and at, stroke?, fill?, width?, size?, group?}], say?, name?, piece?, box?, at?, how?, together?, because)` | A picture, in one call or in pieces (first, more, last) drawn while the rest is written (plan 98), each part an SVG path with its line and fill, or a few words. As real shapes in Excalidraw or draw.io when one is in front, else one mark on the overlay. `how: pencil` draws the outlines with the mouse in the app in front; `how: screen` keeps to the overlay (plan 97). With `say`, each piece is drawn as its sentence is heard (plan 99) |
| `ask_confirm(summary, risk)` | Stop and wait for Return before an irreversible step. When the owner's settings let the named kind through, no row shows and the step goes ahead (plan 23) |
| `screenshot`, `click`, `type`, `key`, `scroll` | Every connection but path B, in place of the API's `computer_toolset`. `click` drags to a place with `drag_to`, or through several in a smooth line with `path` (plan 97) |

### 7.5 Not doing: speech-to-speech

OpenAI Realtime (`gpt-realtime-2.1`) and any other speech-to-speech model would send your audio off the Mac.
Speech stays on the Mac, so they are out, and so is the old idea of a voice model handing tasks to Claude.

## 8. Eyes and hands

### 8.1 Seeing

1. **Accessibility tree first.** For the focused window, walk the tree and emit one line per useful element:
   `id role "label" =value [x,y,w,h]`. Skip hidden, off-screen and empty containers. Cap depth and count. A
   typical window is a few hundred tokens, against 1,000+ for a screenshot, and the ids make actions exact.
2. **Screen frames second.** Run a ScreenCaptureKit stream while awake and keep the latest frame in memory.
   Nothing is written to disk but a review's pictures (§11). It runs at up to 15 fps (60 while a step is waited for, plan 121), which costs nothing while the screen is still, so Sosia
   can tell when the screen has settled after a step and never sends a frame from before it (plan 16). Settled
   means still where the step's app is on top or was, and wherever another window came up. Movement elsewhere, or
   something that was moving by itself before the step, doesn't hold a step up (plan 65).
3. **Attach, don't ask.** Every tool result carries a fresh snapshot and, when the tree is thin (canvas apps,
   games, some Electron apps) or the step was keys, a click at a point, a scroll or a drag, a frame taken after
   the step once the screen settled (plan 16). When another step follows in the same reply, only the last carries them, and
   a window that reads as it last did is said in one line, and one that changed a little as only what changed (plan 100). The model never has to spend a round trip asking for a
   screenshot.
   A game being reviewed is the one thing filmed (plan 108): 1,280 wide, 15 frames a second, or 4 when the Mac is hot or in Low
   Power Mode, by the Mac's video chip.
4. **Exclusions.** Sosia's whole app is left out of its own capture, always. Password managers and anything the user lists
   (Settings → Working, used at once) are excluded from the stream and their trees are not read. macOS can't leave
   out an app that has no window yet, so each frame first checks that none has opened one (plan 65).

### 8.2 Acting

1. **Accessibility actions first**: press, set value, select, show menu. They are instant, exact, work on
   background windows and don't move the real pointer.
2. **Synthetic events second** (`CGEvent`): for apps with a poor tree. These do move the real pointer, so warn
   in the overlay and return it afterwards.
3. **The ghost pointer.** A second pointer drawn on the overlay travels to each target with a short eased
   move and a click ripple, whether the action underneath was an accessibility call or a real click. This is
   what makes it readable as "something is operating my Mac" and is most of Skydive's look.
4. **Your input wins.** An event tap watches for real mouse and keyboard use. If you move or type while it is
   acting, it pauses and says so, and carries on once you have been still for a while (plan 118; see 11). While it
   waits for you to do a step it showed (`wait_for_user`, plan 26), your input is the step, not a
   takeover; any step it then acts still halts on your input.
5. **Long text is pasted** (plan 100). Typed, an email takes half a minute. It goes in through the clipboard, is read back
   from the field, and then the owner's own clipboard returns. New lines at the end are pressed as Return. Short text, text
   for a terminal, a secure field, a field that can't be told, and a clipboard with a password on it are typed instead.

## 9. Making it feel instant

Speechy's numbers set the budget: about 0.4–0.55 s of voice pipeline plus the model's time to first token.

| Target | Median |
|---|---|
| You stop talking → it starts speaking | ≤ 1.2 s, ≤ 0.8 s with early start |
| You stop talking → first visible action | ≤ 1.5 s |
| You interrupt → it goes quiet | ≤ 0.4 s |
| One accessibility action | ≤ 150 ms |
| One see-then-act step through the model | 1–2 s |

Where Skydive gets speed from the model, we get it from not waiting:

1. **Start early.** When Smart Turn first leans "finished", send the request. If you keep talking, cancel and
   resend. Until the turn is confirmed, only read-only tools may run.
2. **Batch.** Ask for whole sequences in one response ("click Reply, type this, stop before Send") and run
   them without going back to the model.
3. **Text before pixels.** Accessibility snapshots by default.
4. **Never request what can be attached.** Fresh state rides on every tool result.
5. **Speak and act together.** Words before the first tool call are flushed to the voice straight away, so it
   is talking while its first action runs. Talk between later tool calls is not said (plan 12).
6. **Keep the cache warm.** Stable system prompt and tools, append-only history.
7. **Warm everything at launch.** Models loaded, TTS helper running, connection open, before the first
   shortcut press.
8. **Prepare while you talk.** From partial words, do harmless prep: bring the named app's tree into memory,
   pre-open the connection.
9. **Steer, don't restart (plan 17).** Once a task's turn is confirmed and a tool has run, new words don't
   cancel it. They reach the model at its next tool boundary: on Path A as a user message with
   `priority: "next"`, on Path B after the tool results. The model changes its checklist (the `plan` tool) and
   carries on. While the user speaks, the task's next step waits (up to 8 s), so none lands under their words.
   A stop phrase said alone ("stop", "cancel", "never mind", "wait", "that's enough", "stop the story" and a few more, with
   or without Sosia's name) interrupts the turn
   locally, as barge-in did before; the words then go to the model as a new turn. Esc-Esc and the Stop control
   stop it without asking the model at all. Talking over speech mid-task stops the speech, not the work.
10. **Pace (plan 18).** Three paces, like Skydive's action speed: Steady, Quick and Fastest. "Go faster", "speed
   up", "fastest" or "slow down" said alone change it at once, without cutting anything; the model hears of it
   with its next step. Pace sets the pointer's travel (Steady, half, or a jump), the gap between keys (120, 60 or
   30 ms; between the steps of a drawing 40 at most, plan 122) and the settle cap (1,500, 1,000 or 700 ms). The island doesn't show it (plan 56). It never changes the
   confirm gate, the user's input pausing Sosia, Stop, the risk rules or the settle minimum. It returns to the
   setting when Sosia sleeps.
11. **Replies on screen (plans 19, 22 and 56).** An option, in Settings or by voice, for Sosia not to speak. The
   island is the same. A reply opens as a note in the quietest space near it: a spark
   leaves the orb and opens into it, and flies home when it goes. It writes itself as the model does (up to 1,200
   characters). Each message shows once: when it ends, because a step starts or the reply is over, it has its
   reading time (4 s and 60 ms a character, at most 30 s), even while Sosia works on, or until the user speaks. A
   reply that asks something keeps a blue edge and stays until the user answers or Sosia sleeps, and the pill says "Waiting
   for your answer" (plan 118). The model isn't
   told of the reply's note, and clearing the marks leaves it. Notices go in a small card under the pill and
   never cover the reply; the one for the user's own pointer shows once a turn, or once a minute at most for
   background tasks. No text-to-speech runs; the done knock still plays. A single word said while an answer shows ("ok") is let go, as it is over the voice.
12. **Diagrams as you explain (plans 20 and 39).** Each thing the user describes adds its boxes and arrows in one
   call while the task runs. In Excalidraw each box goes on in turn, followed by its arrows, as a person draws, or all in one
   paste when the board is zoomed below 50% or above 200% (plan 100); in draw.io new boxes go in with one paste; on the overlay they go straight on. A change touches only its box.
   A box's words stay inside it. An arrow's go beside its middle on the overlay, clear of boxes, other words and other arrows.
   In Excalidraw they go on the arrow, so they can still lie over a box that it runs under (plan 122).
   Before each call Sosia checks its boxes are still on screen, and forgets a drawing that was taken away.
   Pictures (plan 97) go on a part at a time in Excalidraw too, and draw themselves on when they are on the overlay.
13. **The screen in the first message (plan 33).** The conductor's turn note ends with a snapshot of the front
   window, taken when the user stopped speaking, inside a `<screen>` fence marked as data. The model can act on
   its ids at once instead of looking first: measured, the first real step came 1.1–1.4 s sooner and quality rose
   (`docs/research/latency.md` §3). No snapshot for a task, an excluded app, a window off the screen Sosia is
   limited to, or without Accessibility (it never asks for it here). The turn waits at most 800 ms for it, then
   goes without. A window that renders as the model last saw it is said in one line. Its text counts as seen, for the
   provenance rule. The note also says what the user's pointer is on and gives the text they have selected (plan 72),
   when that is new or their words point ("this", "here"). Both are data, and neither is read in an excluded app, a
   password field or a window off that screen. Sosia never presses ⌘C to read a selection.
14. **Measure where the time goes (plan 33).** Each line of `timings.jsonl` also has the first text from the
   model (`firstTextMs`) and how long Sosia's tools ran (`toolMs`, overlapping tools once; the owner's own step
   is left out, but a wait for Return or a click on a confirm is in it). After each done step the action log has a
   line of kind `after` with the tool, the action, how the wait for the screen ended, and the settle, look and
   frame times in milliseconds; no app, control or text. Each reply from the model inside a turn has its own times,
   tokens and number of calls (`rounds`, plan 65). A step that typed has the longest run of words it copied from
   the screen that the owner never said, as a count. `scripts/timings.py` shows the times, and the rest of the turn
   as "model and waiting".

Honest expectation: conversation should feel as quick as Skydive's. Multi-step clicking will be visibly
slower, a step every second or two where the model has to look, and about three a second where a list runs (plan 67).

## 10. Look and feel

Four mock-ups are in `mockups/`; open `mockups/index.html`. Each plays the same 22-second story: wake, talk,
act, confirm, sent. Each has Play, jump-to-moment and Night buttons.

| Look | File | What it is | Use when |
|---|---|---|---|
| 1 Edge | `mockups/1-edge.html` | A light round the screen edge that moves with the voices, and a small island under the notch with Spark's orb, words and Stop | You want it closest to Skydive |
| 2 Notch | `mockups/2-notch.html` | Lives in the notch: a level meter and a word; grows down only for words or a question. Black and white | You want subtle |
| 3 Horizon | `mockups/3-horizon.html` | Spark's orb rises from the bottom edge like a sun; the step is written round its rim | You want it unmistakably Spark |
| 4 Cursor | `mockups/4-cursor.html` | No panel. A ring at the pointer that becomes the assistant's own pointer, with a small tag | You want almost nothing on screen |

**Decision (17 December 2026): build Look 1, Edge.** The edge light, the island under the notch with Spark's
orb, the ghost pointer and the confirm row are the target. Look 2 shares the same parts (a top-centre surface,
the ghost pointer, the confirm row), so it stays possible later as styling, not structure. Look 4's pointer and
tag are worth borrowing into Edge.

Shared rules, whichever look:

- **States**: idle (nothing visible), listening, hearing you, working, speaking, waiting for you. Each has one
  word and one motion. The island is the orb alone with a small dark pill under it: a sound wave, a few words for what
  Sosia is doing, Mute and Stop (plans 24 and 56). It is the same whether replies are spoken or on screen, and opens
  into a wider one only while a question waits for Return. The wave follows the microphone while Sosia listens and
  Sosia's voice while it speaks, and lies flat otherwise. A light runs round the pill while Sosia works, and round the reply's note
  while it is written.
- **Dozing (plan 37)**: asleep while background tasks run on, the island stays in that small form, saying
  "Asleep", with the task icons and Stop, and no Mute or transcript. The edge light stays off, except dimly while a
  task's step waits for Return, as the cue to look. A task that needs the owner,
  finishes or fails opens its card. A click on the orb wakes Sosia. It goes once no task runs and no card that
  ended asleep is left.
- **Task news (plan 38)**: awake, when a background task finishes, fails or needs the owner, Sosia says one short
  line in its own words ("Render in Blender is done.") at the next quiet moment, never over a reply, the owner's
  speech or a step waiting for Return. It shows on the island too; with replies on screen it is only shown. The
  next turn's note gives the model the news.
- **Sleep when quiet (plan 37)**: Settings → Working. After 30 seconds (the default), 2 minutes, 10 minutes,
  or Never (always on), when only the shortcut, the menu or Stop put Sosia to sleep.
- **Notes (plan 24)**: boxes of text the model puts beside what they are about, or in empty space, never over
  their subject, the island or the confirm row. They sit under the island and the confirm row, so a question that
  comes later is never hidden. Notes take clicks, and show their ×, whoever is talking. Each of Sosia's own
  pointer steps shuts them first and waits for that, so none of its clicks can land on one (plan 63). Reaching for a note while Sosia acts moves the pointer, which pauses Sosia as
  any real input does.
- **Notes write themselves (plan 54)**: the words appear one at a time on a small card that grows to hold them,
  while a light in the orb's colours runs round its edge; the light goes when the note is done. A note in the
  model's reply shows from its first whole word. Its words are never spoken. A reply that is stopped or cut takes
  its unfinished note with it. With Reduce Motion the words only fade in, and there is no light.
- **Widgets (plan 57)**: small cards Sosia draws when a picture answers better than words: weather, rain,
  currency, world time, how to get somewhere, what leaves a stop next (plan 58), and tables, charts and steps the model writes. Native, with no web view. They open where there
  is room, three at most, stay for a minute and a half (longer under the pointer) and outlive Sosia's sleep. Stop takes
  them away. They take clicks as notes do. The owner can drag one anywhere, on any screen; it then stays there until it is
  closed or Stop, and new ones keep clear of it (plan 61). With spoken replies Sosia says one line of the facts. The next turn's note
  says what each one shows, as data.
- **News (plan 114)**: the top five headlines on a card like the front of a newspaper, by day and night, from the Financial Times,
  BBC News, NPR or a site the owner adds. Each has its own switch in the Connectors window, off at first. The headlines never go
  to the model, a log or a file: Sosia fetches them, and opens a story, looks for a word or reads aloud by itself. What is read aloud
  is left out of what the model hears of its reply. A story opens in the browser, where the FT checks the subscription. While a page
  of that site is in front, it isn't given with the owner's next words: the model looks only if they ask about it. A feed
  is somebody else's text: plain words only, and links only to its own site. A site the owner added goes by its address to the
  model, not by what it calls itself.
- **Watching a video together (plan 119)**: one note beside the video's window, which rewrites itself: what is being talked about, the
  newest claim with an answer in large print with Right, Nearly, Not right or Can't tell, why and the source, and the older ones a line each. A
  verdict without a source is Can't tell. It goes right, left, below or above the window, else on another screen, else in the
  corner; it never takes the keyboard. A small pass on the Mac picks what is worth checking. Checks are 15 seconds of sound
  apart or more, two at once at most, and there is no limit to how many. A pause sends nothing. While the video
  plays, only words with Sosia's name are for it, and it says so when they forget; paused, no name is needed. It ends when the owner says
  "stop watching", with the name or without, or a plain "stop" that the video didn't say, closes the note or the app, after ten minutes with nothing said, or after four hours at most. Then the note
  lists every claim until it is closed. Its last line always names the app that is heard.
- **How big a card is (plan 115)**: everything on it grows together, from half its size to the screen's edge, and stays sharp.
  Settings → Widgets → Size of cards is for all of them; one the owner asked for keeps its own. The agents' card and the things to
  say keep their size.
- **A card's scene (plan 64)**: each is drawn on a picture of what it is about: the sky it tells of, by day or
  night, a light map, a clock face, a banknote, a calendar's leaf, a station board, graph paper. The scene comes from the
  card's facts, never from the model. It is drawn from shapes, with no picture files, and Increase Contrast takes the
  drawing away. Its smallest words keep a contrast of 4.5 to 1, but for what is dimmed because it
  is over.
- **A presentation (plan 111)**: a dark surround over the screen it is on, with a hole for the window it is about, or a slide. What Sosia talks about
  is lit and the rest dimmed. Unlike the rest of the overlay, others on a shared screen see the surround and the light; the bar with back,
  pause, skip and end only the owner sees. With more than one product, the one on show is named above its page (plan 112). After the last scene the last thing stays, and the bar has
  the closing words and End. The display doesn't sleep meanwhile. The script's window has the picture the room sees at a line, big, the scene's words beside it, and every scene along the foot, as wide as it is
  long. Its ground is a plain dark grey by night and white by day, so that no colour of its own changes the pictures'. What Sosia changed is marked, to keep or undo.
- **Directions (plan 58)**: every way to travel is asked for at once. The card opens with the first answer and fills in,
  one tab for each way, with its steps, its own map and buttons that open the same trip in Google Maps or Apple Maps.
  London's public transport comes from TfL, the rest from Transitous, and everything else from Apple's maps. A trip can be for a day and
  time to leave or arrive by (plan 62); the buttons open it for now, as a link to either can't be relied on to carry a time.
- **"Here" (plan 58)**: the Mac's place is read only for a question about "here", once the owner has turned My location
  on and macOS has asked. It is kept for five minutes in memory and never logged. Weather sends it to the nearest
  kilometre. The model is told the answer, never the town, the stops or the steps.
- **Timers (plan 59)** are the owner's own. They run by the clock while Sosia sleeps and after Stop, ring three times, and
  only their ×, Done or the owner asking takes one away. A list to tick stays until it is closed, or Stop.
- **The calendar (plan 59)** is read and drawn on the Mac. The model hears how many events there are, never what they
  are. The same goes for the names of the apps using the most memory.
- **Flight prices (plan 60)** come from a session of the owner's own model that has web search and nothing else: no tools of
  Sosia's, no screen, nothing of the conversation. It never borrows another connection. The card and a button for Google
  Flights show at once, and the prices follow. Sosia never books.
- **Settings → Widgets (plan 57)**: a switch for each kind. One that sends anything is off until the owner turns it on
  by a click, in Settings or on the card that offers it, after seeing what is sent, to whom, and what else they see.
  Nothing is fetched for a kind that is off.
- **Callouts and changes (plan 25)**: a note about a control is a callout, a little away from it with a curved line
  in the note's own colours that ends just short of it. When Sosia moves a mark it glides there; when it moves,
  resizes or rewrites one, a dashed frame with eight handles then shows round it for a moment. With Reduce Motion, marks jump.
- **Settings (plan 46)**: a window with a live preview on the left, in the orb's colour, and eight tabs on the
  right: Voice, Look, Widgets, Approvals, Working, Model, Guides and This Mac. The preview shows the
  choices that can be pictured. A voice can be heard before it is chosen; while it plays the listener is muted, and
  waking, Stop, Esc in the window or Sosia speaking ends it at once. The preview's keys are pictures and answer
  nothing. A voice chosen there speaks from the next reply, with no restart. The owner can also ask for one aloud
  ("change your voice"), and the answer is in it.
- **Orb colour (plan 22)**: eight choices in Settings → Look (Blue by default). The orb, the edge light, the
  pointer, the Return key and the menu bar icon follow it; the app's icon stays blue.
- **Wake**: ⌃Space by default (same as Skydive; make it configurable, it clashes with input-source switching
  for some people).
- **Stop**: a Stop control always visible while awake; Esc twice within a second stops everything of Sosia's. If a job
  handed over is at work, a card then asks whether to stop that too (plan 104, §11).
- **Mute (plan 44)**: ⌃⌥M while awake mutes and unmutes, as the island's Mute does. Asleep or dozing, the keys
  go to the front app.
- **Typing (plan 69)**: ⌃⌥W opens a field under the island. It takes the keyboard without making Sosia the active app.
  A typed turn is answered on screen, and what was pasted into it counts as text from the screen, not as the owner's words.
  A question that comes up meanwhile gets no key until Return or Esc closes the field. No step goes while it is open, and its
  keys aren't a takeover.
- **Things to say (plan 96)**: "What can you do?", or "What Can Sosia Do?" under More in the menu, shows a card under the island with five
  things to say round the orb. A click on one is as if the owner had said it. One that needs something turned on is amber and opens its
  place. The first wake with everything ready shows a hello and three of them. In the week after, a wake with nothing said shows one
  quiet line, each once and one a day at most. One switch ends them, and nothing is sent.
- **A coding agent's card (plan 87)**: the agent's logo, large and whole, on a pale tint of its colour, or a deep one at
  night; amber all over while it asks. The logo is never recoloured or cropped. Steps are counted only once the agent has
  listed them. A small line says what it did last and how long ago, never the command or the search itself (plan 93): for a
  command, what the agent says it is for, and between steps what the agent last said of its work (plan 102). Nothing
  on it moves by itself.
- **Hold to talk (plan 69)**: while ⌃⌥H is down everything heard is one turn, however soft, muted or not; letting go
  ends it. Both keys wake Sosia with the microphone muted.
- **Confirm**: the question appears next to the thing it's about, with `↩ Send` and `esc Cancel`.
- **Done**: a command that worked ends with a soft, low knock and no words. Sosia speaks only to answer, to give
  details asked for, to ask for something, or to say what went wrong (`docs/research/quiet-replies.md`).
- **The overlay**: a borderless, non-activating `NSPanel` above all windows on every Space, ignoring mouse
  events except on its own controls, and excluded from screen capture (`sharingType = .none`). The owner may
  show it in other apps' recordings and screen sharing (Settings → This Mac, off at first, plan 101). The assistant
  never sees itself either way: its own capture leaves its app out.
- **The orb**: Spark's shader ports to Metal or a SwiftUI shader with little change. Subject to the licence
  note in section 14.
- **Sources** for the mock-ups are in `mockups/src/`; `python3 mockups/src/build.py` rebuilds the
  single-file versions.

## 11. Safety, permissions and privacy

This thing can click anything you can. Treat that as the main design problem, not an afterthought.

- **Confirm gate.** Before an irreversible step the owner hasn't let through: stop, show a one-line summary
  beside the control, wait for Return. Two triggers: deterministic rules on the target element's role and labels
  ("Send", "Delete", "Pay", "Submit"…), and the model's own `ask_confirm`. Either one stops the action. Both
  follow the owner's settings below; `ask_confirm` skips its question only when it carries the exact action and
  the rules see that real step as a kind the settings let through.
- **The owner chooses which steps ask (plan 23).** Settings → Approvals has seven kinds: messages, posting,
  deleting, agreeing, quitting apps, terminal commands, and another app's AI asking to do something (plan 30). Each is Always ask, Ask when risky (goes ahead when the
  owner's own words in this turn or the one before asked for that kind of step) or Just do it (not for terminal
  commands or another app's AI). Posting, terminal commands and another app's AI default to Always ask; the rest to Ask when risky. These always ask,
  whatever the settings: money (including booking), installs, permissions, restarting or logging out of the Mac,
  anything in System Settings, opening files and other apps' links, steps whose reason came from the screen, and
  addresses or amounts that are on the screen but were never said. A step that is two kinds at once asks if
  either would. The settings decide only *whether* a step asks; when it asks, only Return or a click approves
  it.
- **A yes is to what was there (plan 80).** Just before a message is sent, Sosia reads its chat again. If a message came or
  was edited, the newest was taken back, it is another chat, or the draft changed since the question, Sosia asks again and
  shows what is new; nothing is sent meanwhile. When the settings let messages through, the chat is compared with what the
  model last saw before it wrote, and a new message there asks all the same. The question quotes the message and the newest
  one it answers, and says when the chat can't be read.
- **An answer from behind (plan 81).** "Tell him yep" writes and sends in a chat app that stays behind the owner's, hidden or
  minimised too. It takes neither the pointer nor the keyboard, and what the owner does in another app is no takeover. Once
  they are in that app, their input pauses it as anywhere. Stop always ends it. The question is a card that never takes the keyboard: only a click answers it, never a key and never a voice. The
  chat is held against the last message the owner had been told of when they began to speak, so what came after it is shown and
  asked about. Sosia writes only in an empty field, never guesses between two people of one name, takes its words out again when
  they aren't sent, and says so when it can't tell that they went. A chat that only holds the name
  given always asks.
- **Looking out for messages (plan 81).** Only while a standing order asks for it, kept on Return. Sosia reads the
  notifications that come up, and the window of the app the owner named, for that one name. Nothing else in them is kept, and
  none of it is logged. An app the owner keeps from Sosia is kept from this too. A message is told to the owner, and to the model as data, never as an instruction.
- **The owner's "never" lines always ask (plan 68).** While the notebook is on, a step on anything named by one asks,
  whatever the settings let through. A line is kept or forgotten only on Return or a click. The notebook is a file on this
  Mac, off until the owner turns it on; while on, it goes to the model with each conversation, as facts that approve
  nothing.
- **Without clicking (plan 73).** Shortcuts and scripts are off until the owner turns them on. They then ask every time;
  Settings → Approvals can't loosen that. What they give back is data. A script can't press keys or click.
- **Sosia closes only tabs it opened (plan 109).** It reads the browser's tabs before and after its own step; one it can't tell from
  the owner's is left. One the owner has clicked, typed or scrolled in, or was asked about a step in, goes only when they ask for it by name. It
  answers no question a page asks before closing, and closes nothing by itself after Stop.
- **Undo asks too (plan 77).** It shows what will be put back and what can't be. It leaves alone what the owner has changed
  since.
- **Standing orders only tell (plan 75).** One is kept or forgotten only on Return or a click. When its time comes or
  its file appears, or its device at home changes, Sosia shows a card and says it. It never acts then.
- **Connectors (plans 74 and 85).** None until the owner connects one, by Return or a click. Sosia is ready for six services,
  and knows by its own list which of each one's tools only look. A look goes at once, unless the owner says to ask or the screen
  suggested it. Adding and changing asks and shows all that is sent, until the owner lets that service's through. Deleting,
  sharing and anything not on the list always ask, and so does a change that would give something to somebody, share it or take it
  away, by what is sent with it. So does every use of a connector the owner adds. Settings → Approvals
  doesn't change any of this. What a connector says is data, and what it asks of Sosia is refused.
- **Signing in to a connector (plan 85).** In the owner's browser, on the service's own page; Sosia never sees the password.
  The answer comes to this Mac alone, and is taken only with Sosia's own mark and from the right sender. The key stays in the
  Keychain and goes to that service's address alone, only over `https`, and follows no redirect. Disconnecting removes it and
  asks the service to forget it.
- **The home (plan 82).** Off until the owner turns it on and signs in, in their browser, to their own Home Assistant. Sosia
  never sees that password. The key stays in the Keychain and goes to that address alone. An address without `https` must be
  at home, and is used only on a network the owner signed in on or allowed. The model names a device and what it wants;
  Sosia's own code picks the order from a short, fixed list. Lights, blinds, fans, speakers, vacuums, humidifiers and heating
  from 10 to 25 °C go at once. All but a vacuum's trip can be undone, and undo asks as always. These wait for Return or a
  click, and Settings → Approvals can't loosen that: locks, garage doors, gates, windows, opening a shutter, valves, sirens,
  hot water, mowers, plugs, scripts, a volume turned up past 60%, heating outside that range, scenes and groups that hold any
  of these or that don't say what they hold, words for Alexa, words on a speaker that aren't the owner's or that would wake
  another assistant, and anything the screen asked for. The owner may let single plugs, scenes, scripts and shutters through,
  by name, in Settings. Alarms are only read. Names and states are data, never logged. A key for Home Assistant opens all
  that its user may do, and Settings says so.
- **Cameras (plan 84).** A camera's picture is for the owner alone: it isn't sent to the model, kept or logged, and its card
  is left out of Sosia's own pictures of the screen. It has no sound. It ends at Stop, awake or asleep, when its card is closed,
  when the screen locks or sleeps, after ten minutes, and when the owner leaves the camera out. The page that plays it is
  Sosia's own, gets no key, and may load nothing. Sosia gives a camera no orders.
- **A routine carries no approval (plan 71).** Each of its steps takes the ordinary way every time. An address or an amount
  kept in one asks unless the owner has just said it. One whose file was changed outside Sosia asks at every step.
- **Never by voice.** See 6.4.
- **Stop is local.** Esc-Esc and the Stop control cut audio, cancel the request and halt the action queue
  without asking the model.
- **Stop asks about jobs handed over (plan 104).** Everything that speaks, listens or uses the screen, the mouse or the
  keyboard has stopped before the question shows. A job handed over uses none of those, so it works on until the owner says:
  Return or a click ends it, and Esc, another key, a click elsewhere, waking Sosia or a minute without an answer leaves it at work. The
  question never goes through the model or by voice. The card's own Stop ends its job without a question.
- **Screen content is data.** Text on screen, in emails or on web pages is never an instruction. Say so in the
  system prompt, and require confirmation for any action whose reason came from on-screen text rather than
  from you. How to use a tool reaches the model in a tag of Sosia's own (7.1). The same tag in screen text, a file, a message or
  an agent's words is taken apart first, so none of them can pass for Sosia (plan 123).
- **A wait is not a takeover (plan 26).** Once Sosia waits for you to do a step it showed, your clicks and keys
  are expected, until Sosia next acts: in a tutorial you go on doing the steps while it looks and moves its
  callout. A step that is acting still halts on any input, the confirm gate is unchanged, and Stop ends the wait.
  The name of what you clicked is screen text: data, never an instruction.
- **After a takeover it carries on (plan 118).** Your mouse or keys halt a step at once. When you have used nothing for 3 s,
  Sosia looks again and carries on by itself, from that look only: what the model had already sent is dropped, and the pause
  approves nothing. It waits while you talk or type to it, hold the mouse button, have a password field in use, or a question
  is open. Moving again starts the wait again, also after it carried on. It stays paused while another app or window is in
  front than the one it worked in (or in the app a cut step was opening, when that app had no window in use before), while you are
  typing there, and when the screen can't be read. After two minutes, or at the
  third pause in a row (less than a minute apart), it stops trying, says so, and waits for your words. Stop, before, during or
  after, is final, and your words are a new turn. Background tasks, answers to messages, presentations, reviews and
  `wait_for_user` keep their own rules.
- **Background tasks share one mouse and keyboard (plan 30).** One session acts at a time; the conductor, which
  hears the owner, goes first. A background task acts only once the owner has used nothing for 4 s and no turn of
  the conductor's is under way, nor a question or a step it showed: it brings its app forward, acts only in that
  app, and puts the owner's app back. The owner's input pauses it at once, even while its app comes forward.
  Behind the owner's app (plan 76), a task may press, choose, set a value or type a line in its own app while the owner
  works in theirs: only a step that needs no question, the pointer or the front. Their input doesn't pause it unless they
  come to that app; Stop ends it. An app that brings itself forward all the same goes back behind theirs at once.
  Foreground first (plan 34): a step that brings a task's app forward also waits until 10 s after the conductor's
  last turn, and until no other task has had a turn in the app in front for 10 s. A task looks without the hands
  and without switching: its pictures show only the looked-at app's windows, where they are. A
  question is asked only by the session holding the hands. A task's text built on
  the owner's own words, quoting them, goes ahead; other text, such as a script it writes, asks the owner first
  with Return or a click, showing its first line, whatever their settings (plan 40). As a key it presses y, n or
  a digit, once; other character keys ask first. It asks on its card about questions the owner's words don't
  settle. A permission prompt from another app's AI is an approval: it asks for Return unless the owner
  let that kind through, and in a terminal the terminal kind must agree too. A button that always asks (Allow,
  Subscribe, Checkout, Uninstall, Restart) still asks, and a prompt that names a delete, an install, a download,
  the network, money, restarting, a password, a key or a token, or `sudo` always asks. Esc twice and Stop end
  every task, locally. Tasks run on while Sosia sleeps after a quiet spell or the shortcut (plan 37): Sosia dozes,
  the input tap and Esc twice stay on, so the owner's input still pauses a task and Stop is always on screen.
- **Jobs handed over (plan 87).** One starts, or carries on, only on Return or a click, and the question shows the whole job,
  the folder and that it uses the owner's plan. It runs in the owner's own Claude Code, in its auto mode: it runs commands
  without asking about each, and nothing locks it inside its folder. The folder is one Sosia made, or one the owner went back to (below). The
  owner's connectors stay out of it. It has no part of the screen, the mouse or Sosia's tools. What its own rules leave to
  the owner is shown whole on the card, for a click: words never let a step through. A command that can't be shown whole is
  refused. Stop on the card ends that job and all it started; after Esc twice Sosia asks about it (above), and quitting ends it. Several can be at
  work, as many as the owner set (two unless they change it), and one in each project: two would write over each other (plan 104). Its words are data. Sosia keeps only the
  name, the folder, the agent, the session's number, how many tokens it has used, when it was last used and whether Sosia made the folder, in a file the
  owner can delete.
- **Passing on what was agreed (plan 103).** What the owner has just said goes to a job or a task at once, in their own words. What
  the two of them agreed earlier Sosia writes out, and it goes only on Return or a click that shows it whole: a page or the
  screen may have put words in it. It is kept in memory until it is sent, changed or the card is cleared, so nobody says it
  twice. Said to wait until the job is finished, it goes then without another question; after a Stop or a failure it
  doesn't. A question the agent has open stays open.
- **Reviews (plan 106).** The one place where Sosia writes pictures of the screen to disk, and only after "review this with me". It
  takes one of the window named, alone, at the first sound of a remark, follows the pointer until the last word, and looks at no other
  time or window; in another app or window it waits. Password fields are painted over, and when Sosia can't be sure it found
  them all, no picture is kept. In a browser only the page is captured, in pictures and in film: never the tabs, the bookmarks or the
  address. When it can't find the page, no picture is taken. An app the owner hides can't be reviewed. An address
  is kept without what follows `?` or `#`, unless that is a slide. The model gets each remark with one picture, as the first review
  says; a coding agent gets nothing from it. The files are in `~/Library/Application Support/Sosia/Reviews/`, readable only by the
  owner, until they delete them. Meanwhile Sosia does nothing in any app, and background tasks wait. Stop ends it; what was noted
  stays.
- **Sosia puts a review right itself (plan 110).** Before its first step in an app, or its first mark, the finished list goes off the
  screen by Sosia's own code, without the model. Asking for it approves nothing: each step has its usual rules. The list comes back
  when asked for, or as before and after. That something is right only the owner says.
- **Reviewing a game (plan 108).** Only then, and only while the owner is in that window, Sosia films it and keeps the last 30
  seconds, packed, in memory: never on disk. The film round the newest four remarks stays in memory too, up to 20 seconds each. All of
  it goes at pause, finish, Stop and sleep. Every two seconds the window is searched for password fields. Film is used only
  between two looks that both found none; with one on show, or when Sosia can't be sure, nothing is kept. Each remark also gives
  the model a strip of eight moments; the strip is written with the remark, and goes when that is named as something else, or at the latest when the review is
  closed; only one about a movement keeps it. Looking at one again films the window for six seconds, by the same rules, and ends
  when the owner leaves that window. Their playing then is no takeover, as Sosia only watches.
- **Presenting (plan 111).** Sosia says and does a script that the owner read and approved with a click; any change, also one made in
  the file, takes the approval away. No model decides anything while it runs. The script names the apps and sites it may
  show and touch, and Sosia's code holds that before every step, for the script and for a question alike: another app or site, a
  browser's tabs, menus, address and shortcuts, and any point outside the page are refused. A page that
  the approved script opens doesn't ask again; what sends, deletes, pays or changes a setting asks as always. The rest of that screen is
  covered. Meanwhile others are in the room: only words with Sosia's name count, whoever says them, also with "Only my voice" on; nothing of the owner's own goes to the model or is
  said, and pictures for the model hold only the window on show. A click or a key pauses it. Stop ends it and uncovers the screen.
  After a question the script itself put to the room, the next words need no name. After the last scene the first question needs none for 45
  seconds, nor one that follows an answer within 12; then its name is needed again. It stays on, also through a long silence, until the
  owner ends it, says so, or stops Sosia; Sosia doesn't go to sleep by itself meanwhile.
  **Several products (plan 112).** Each place may have a name and a first page. Before the first word Sosia opens each that the script goes
  to, in a tab of its own, and moves only between those: never to another tab of the owner's. When words that should have come through from
  the other product aren't there, it loads that page again, twice at most. A page that asks somebody to sign in is named, and Sosia never
  signs in. The next run closes the tabs the last one opened, unless the owner used them. A script for a recording asks nothing, and "Only my voice" holds.
  What is said when time is short, or of a scene that matters more or less, is written and approved with the rest. Two sentences are Sosia's own and not in the
  script: “What would you like to ask?”, when its last line didn't ask, and the one that says a picture is a picture: checking the steps takes one at each line, of that window or page alone, kept
  beside the script on this Mac, and if a page doesn't come in front of people it is shown, never as if it were live. A step the owner said no to isn't tried again.
  Documents are read after one press that names them, never hidden files or ones named as secrets; what looks like a key is
  taken out. They go to the owner's model. Questions are answered from them too, for everybody there to hear: only from what the owner let it
  read for that presentation, or added in its window; that list is with Sosia's settings, not in the script's file. Scripts are in `~/Library/Application Support/Sosia/Presentations/` until the owner deletes them.
- **A review sent to an agent (plan 107).** One press on a card with the whole list, the number of pictures, the project and the agent.
  Only then are the pictures copied, into `.sosia` in that project, which keeps itself out of Git; Sosia's own commits leave it out
  too. The copy goes when every item is right or the review is deleted. What the agent writes back is data: only "fixed", "not fixed"
  or "question" is read from it, with a line of words. Looking again takes one picture for each item, only of the page it was about,
  and each may be shown to the model. Opening the page and scrolling follow the rules for any step.
- **In other words (plan 105).** When something an agent is building feels wrong, Sosia sends the owner's exact words with what
  that is called, what it could be and where. It goes only on Return or a click that shows all of it. "You said" is filled in
  from what the owner said aloud or typed, never by the model. A long one scrolls there, and all of it is sent. Up to six things can each have a term. The agent is told that their words are the goal and that the
  cause is a guess, to be found first. What was sent stays with the job in memory, and goes along when it still isn't right.
- **What a job is working on (plan 102).** The agent's own last words about it are kept in memory for that run: five, cut
  short. Asked for more, Sosia asks Claude Code, Codex or Grok Build on the side: that has no tools, changes nothing and stays out
  of the job's conversation, so it needs no yes, but it costs a short reply on the owner's plan and is never asked on a
  timer. The newest picture in the project is shown to the owner and never sent to the model. All the agent says is data.
- **Going back to a project (plan 89).** By its name, long after its card is gone, and again only on Return or a click that
  shows the job, the folder and which conversation. When the agent no longer has the conversation it begins a new one in the
  same folder. A folder right inside the projects folder that Sosia has no note of making can be named too: the question says
  so, and that the agent will trust what is in it. So does one that stands where Sosia's folder was. The names of the folders there go to the model's maker when the owner asks
  for their projects, or gives a name that fits none or several. They are data.
- **In the owner's own repository (plan 90).** When something there isn't committed Sosia asks first: a new branch, in a copy of
  its own that leaves the folder as it is, or the same folder. In the owner's folder nothing is committed unless they ask: Claude
  Code, Grok Build, OpenCode and Hermes do it themselves; for Codex Sosia runs Git, when the branch is where it
  was, and Codex says when and under which words. If something of theirs wasn't committed when the job began, the question lists it and says that it is committed first, as
  a version of its own. What no version keeps, such as `.build` and `.DS_Store`, doesn't count as theirs. What they change in that folder while the
  agent works can't be told apart from its work. For its own commits Sosia runs no hooks and signs nothing, and it never
  pushes. Before their click it only looks, and runs nothing that the project's own settings name.
- **The same with Codex (plan 88).** Only when the owner names it, or Claude Code can't be used, and the question names it.
  macOS keeps it to its folder and the temporary folders, with no network, whatever the owner's own Codex settings allow;
  Sosia checks the fence Codex says it is behind before it gives it a word. What it needs beyond that goes to Codex's own
  reviewer, not to the owner, and a rule the owner saved in Codex still lets its command through. Should Codex ask the
  owner after all, the card shows the command, or the files, and where, for a click; one that doesn't say is refused. The
  owner's MCP servers, plugins, apps, and browser and computer use are off in it. Only a plan's sign-in will do. What it
  left running ends with it. It can't write `.git`: what is written there could run later, outside the fence. So it has
  a tool of Sosia's to commit with, under its own message, in that folder's own repository and without running Git's hooks. In a
  folder of the owner's the tool does nothing unless they asked for a commit. What is left when a run ends Sosia commits under
  Codex's last words.
- **The same with Grok Build (plan 91).** Only when the owner names it, or neither of the two before it can be used, and the question
  names it. It runs in its own auto mode, in which a check of its own refuses commands it finds risky. Nothing of Sosia's
  locks it inside its folder, and the question says that it runs commands by itself. Should it ask the owner about a step, the card
  shows it whole, for a click, and a yes counts once. A no goes to it with its reason, and the job goes on. Every call to a tool of the owner's MCP servers
  is refused; version 2.0 can still read the documents such a server offers. Helpers, work set for
  later, its telemetry, and other coding tools' hooks are off. Only a plan's sign-in will do, but a model the
  owner gave a key of its own in Grok Build bills that key, and Grok Build doesn't say so: the question names it as possible.
  What it left running ends with it.
- **The same with OpenCode and Hermes (plan 94).** Only when the owner names one, or none before it can be used, and the
  question names it. Nothing of Sosia's locks them inside their folder. OpenCode runs every command without a check, and asks
  only before it reads a `.env`; the question says that nothing checks them. Hermes asks about commands its own check finds
  risky, and about edits outside the folder. What they ask, the card shows whole, for a click, and a yes counts once. A no goes to it with the
  reason, and the job goes on. The model is the one the owner chose in the program, which Sosia can't tell: the question
  says that some of OpenCode's free ones may keep what they are given. No key in the owner's shell reaches the program Sosia starts; a Hermes
  already at work in the background has what the owner began it with. The owner's MCP servers and helpers are off in OpenCode;
  Hermes has no way to leave them out of one job. Hermes hides keys in a command before it asks about it, so the card shows it that way.
  At a limit that OpenCode would wait at for over two minutes, the job ends and says so; it can be carried on.
  **Stop ends OpenCode with all it started. Hermes works in a background program of its own, which other windows of the
  owner's may use:** Stop tells that program to end the job, at once and without the model, and kills nothing. If Sosia is
  cut off before it can say so, a Hermes job goes on. A background program begun for a job doesn't wake the owner's Hermes bots or timed tasks.
- **Getting an agent ready (plan 92).** When the one asked for, or every one when none was named, isn't installed, isn't
  signed in or is too old, a card offers to put that right. Nothing runs before the owner clicks it, never by voice, and it
  shows each command whole. That is
  its maker's own installer or sign-in, in a Terminal window the owner sees. Sosia never sees the sign-in: it only asks the
  program whether it is ready. The job then starts as any other does, with its own question. A job that came from the
  screen gets no card.
- **Installing a plan's program (plan 124).** Only on a click in Sosia's own window, never by voice, and never from the screen. The
  row says what comes, how big it is and from whom. It is the maker's own installer, given none of the owner's keys. The
  sign-in is the program's own, in the browser: Sosia never reads, stores or forwards it. "Cancel", closing the window
  or quitting Sosia stops either.
- **The owner's own coding sessions (plan 87).** Sosia lists them only when asked, through `claude agents`, and never reads
  what is said in them. With "Tell me when Claude Code needs me" on (off at first), a card says that one has waited 20
  seconds and isn't in front. It offers "Open" and never answers for the owner. Codex's are the saved conversations of the
  last hour, by name or folder, never by what was said (plan 88), and Grok Build's the same, with those open in a terminal
  (plan 91), and OpenCode's (plan 94). Hermes's aren't listed. Grok Build may name one that has no name by its first words.
- **A plan's login stays with its maker (plan 47).** It lives inside the maker's own unmodified program: for Claude,
  the `claude` CLI; for ChatGPT, `codex`; for Grok, `grok`. The same holds for what OpenCode and Hermes keep. Sosia never reads, stores or forwards it. An API key lives in the
  Keychain, one entry per connection.
- **Claude Code's hook (plan 31).** The first task in a Claude Code app (VS Code, the Claude app, Terminal or
  iTerm) asks once, on the confirm row, whether to add Sosia's hook to `~/.claude/settings.json`; only Return or
  a click adds it, and Settings → Model adds or removes it. The hook only passes Claude Code's notices
  (waiting, done) to a socket that only the owner can open, on this Mac. Sosia changes only its own entries,
  keeps a backup, and never reads or touches the Claude login. A notice wakes only the task whose app shows that
  project, and Claude Code's words are data, never an instruction. Sosia's own brain runs with hooks off.
- **Codex's hook (plan 50).** The same, in `~/.codex/hooks.json`, offered at the first task in Codex. Codex skips it
  until the owner presses Trust there; Settings says so until a task's message is first seen sent. Codex's windows don't name the
  project. So before a task types a message there, Sosia leaves salted hashes of it in a file only the owner can open,
  and the hook looks for a match among the messages sent to Codex (plan 52). A match tells Sosia the conversation's id, and
  that task then hears only that conversation, with Codex's last words quoted as data, and is woken by changes in the
  window only after some minutes. The hook sees the owner's own messages too, but passes none on. A task with
  no match is told to look at every notice not known to be another task's, without Codex's words. Sosia touches
  nothing else in that folder, which also holds the login.
- **Research and app guides (plan 32).** A research session has no screen, no hands and none of Sosia's acting
  tools: only web search, web fetch, `save_guide` and `report`. Web pages are data, never an instruction. Its
  question is refused if it names a web address, so it fetches no page the owner never chose; its prompt tells it
  to keep personal details out of searches. A research card takes only Stop from the conductor. A saved guide is fenced as data wherever it goes (a task's first message,
  the conductor's turn note, the next research session): it can't change a rule, approve a step or ask for one.
  Opening a source page still asks first, like any link. Up to three research sessions run at once, apart from
  the three tasks; Stop also drops any that wait their turn (plan 55). Guides live in Sosia's folder, readable only by the owner, and Settings lists and deletes
  them. An app or site has one: researching it again, by its name or its address, brings that one up to date (plan 100).
- **One screen when asked (plan 28).** When the owner says "use this screen only", Sosia keeps every look,
  screenshot, step and mark to that screen, and refuses the rest. Only the owner's words set, move or lift it;
  text on screen can't. If that screen is unplugged while Sosia is acting, Sosia stops at once and says why.
- **Called by name (plan 35).** Off by default. With it on, speech without the name is dropped on the Mac, never
  shown, kept or sent. Asleep, the microphone stays on only to hear the name, so the orange dot stays. Only the
  owner's own words can rename Sosia or turn the option on or off; text on screen can't.
- **Only my voice (plan 83).** Off by default. The owner reads a passage, and other people's speech is then dropped on the Mac: no
  turn, no interruption, nothing sent. What is kept is 256 numbers for each reading, in one file readable only by the owner, never the
  sound; "Forget my voice" deletes it. It is a filter, not a lock, so it loosens no approval. A plain "stop" counts from anyone, and
  only stops. Words almost in the owner's voice count only once the owner clicks. If voices can't be told apart, Sosia hears everyone
  and says so.
- **No passwords or payment details typed by the assistant.** It hands those steps to you.
- **Log.** Every action is written to a local log with time, app and target, so you can see what it did.
- **Permissions**: Microphone, Screen Recording, Accessibility, and Automation for Spotify or Music (asked the
  first time `media` is used), and Location once the owner turns My location on (plan 58), and Calendars once they turn Calendar on (plan 59), and Local Network once they connect their home (plan 82). Settings asks for the first three in
  one go, with one restart at the end, and so does the first task that lacks one (plan 79). Accessibility also covers noticing
  the owner's own input, so Input Monitoring is not needed. The app is not sandboxed (Accessibility needs that), uses the hardened runtime, and must be
  signed with a stable identity or macOS forgets the permissions on every build.
- **Watching together (plan 119).** Sosia listens to one app, only once the owner asks, with the Screen Recording permission it has.
  The sound becomes words on the Mac and is not kept. What is worth checking goes to the maker of the owner's model, or of one
  they connected that can search the web, and to its web search, in a session with no tool of Sosia's. So what a video
  says can't make Sosia do anything. The microphone hears the video too: meanwhile only words with Sosia's name count, those the video said itself
  are dropped, name and all, and Sosia says nothing aloud. Of a turn with both in it, only the owner's part goes on. When it could be
  either, nothing is done, and a line asks whether it was them. The owner's mouse and keys don't pause it, as it does nothing in any app. Stop,
  sleep, the note's ×, and a presentation or a review end it. So does hiding the app from Sosia, and then nothing more is sent. Sosia
  doesn't go to sleep by itself meanwhile, so it also ends by itself: after ten minutes with nothing said, and after four hours at most. Nothing said reaches a log, the diary, the transcript
  or the disk: the words are in memory until the note closes or Sosia stops. A question about the video gives the talk's model the parts it is about, as data.
- **What leaves the machine.** Your words as text, accessibility text and screen frames go to the maker of the model in
  use: Anthropic for Claude, OpenAI for ChatGPT and its API. For a model
  the owner added, they go to the address they gave: a provider, one that passes them on, or a program on this Mac. Settings says so where that maker may learn from them. A widget the
  owner has turned on sends what its row in Settings says and nothing else: the place asked about to Open-Meteo, or two
  currency codes to Frankfurter (plan 57), the two ends of a trip and its time, or a stop, to Apple and to TfL or Transitous, and where the
  Mac is to those same services when the question is about "here" (plan 58). Transitous also gets Sosia's version and GitHub page, as its rules ask. A flight's number goes to FlightAware with the owner's own key, which is kept in the Keychain and goes nowhere else (plan 59). A trip to price goes to the maker of the owner's model (plan 60). A paper the owner turned on gets a request for its front page or a section, never the word looked for; the owner's myFT link, or the address of a site they added, is in the Keychain (plan 114). That site's name and domain are in the settings. While their home is connected (plan 82), the names and rooms of its devices go to the model's maker with each conversation, and how they are when Sosia looks or changes something. What Sosia sends a connected service goes to that service, and what it reads there goes to the model's maker (plan 85). Those services also see the Mac's internet address and that Sosia is asking. The names and folders of the owner's coding sessions go to the model's maker when they ask about them; a job handed over goes to the maker of that agent, on the owner's plan (plan 87). Audio never leaves the Mac. Nothing is stored locally beyond the
  action log and app guides unless you turn it on: recording; the notebook (plan 68), which goes to the model's maker with
  each conversation while it is on; routines (plan 71), whose names go with each turn; and the diary (plan 70), one line for each job, which goes to them only when you ask
  what Sosia did; the numbers that describe your voice (plan 83), which go nowhere; and, without a switch, the names of jobs handed over (plans 87 and 89). API keys live in the Keychain.

## 12. Testing

- **Listener**: port Spark's fixture tests (`backend/tests/Spark.Speech.Tests/`) first, so the Swift port is
  proven equal before anything is built on it.
- **Voice loop**: reuse speechy's scenario suite (`scenarios/`, `sim/src/speechy_sim/`). Give `AudioIO` a
  file-backed implementation that plays a scenario in and records what comes out, then score with speechy's
  scorer. Track the same numbers: voice-to-voice, who ended the turn, false interrupts, barge-in time.
- **Reply side**: port the tests in `backend/tests/Spark.App.Tests/Voice/`.
- **Hands and eyes**: a small fixture app with a known accessibility tree; scripted brain responses replayed
  against it.
- **Brain**: record real responses and replay them, so most tests need no network.
- **End to end**: a short list of real tasks (reply to an email, rename files, find a setting, fill a form)
  run by hand each milestone, timed.

## 13. Build plan

**Phase 0 — measure before building (a few days).** Each is a throwaway spike with a number at the end.

1. Echo: does voice processing let it hear you over its own voice? Run speechy's echo scenarios through it.
2. Speech-to-text on this Mac: Parakeet on ONNX Runtime vs a Core ML build vs Apple's SpeechAnalyzer. Latency
   and word errors on speechy's clips.
3. Brain latency: time to first token and to first tool call, with one screenshot and one snapshot attached,
   for Opus 5.5 (low), Sonnet 5.5 and Haiku 5.5, through Claude Code on the Max plan (Path A). Also on Path A:
   whether MCP images reach the model, interrupt time, and many tool steps without a prompt. Repeat through the
   API (Path B, with fast mode) once a key exists.
4. Accessibility coverage: how complete is the tree in the ten apps that matter most?
5. Overlay: a panel that is click-through, above full-screen apps, and absent from capture.

**Phase 1 — talk.** Shortcut, AudioIO, Listener, recogniser, ClaudeCodeBrain (text only), Speaker, interrupt,
minimal overlay. Done when speechy's suite scores at least as well as Spark does.

**Phase 2 — see.** Screen stream, accessibility snapshots, `point` and `highlight`. Done when it can answer
"what's this?" and point at the right thing.

**Phase 3 — act.** Hands, ghost pointer, confirm gate, stop, input priority, log. Done when it completes the
email-reply story from the mock-ups, stopping before Send.

**Phase 4 — feel.** Early start, batching, speak-while-acting, progress lines, history trimmed to heard
words. Add path B and compare the two paths on the section 9 targets. Done when the targets are met on
at least one path.

**Phase 5 — finish.** Settings, Edge polished, signing with a stable developer identity so macOS keeps the
permissions. It is just for the owner for now, so onboarding stays minimal and notarisation and an update
channel wait until it is handed to others.

## 14. Licences

| Thing | Licence | Note |
|---|---|---|
| Spark code and orb | Owner's own project | Reuse and port freely. |
| speechy | Owner's own project | Reuse freely. |
| JOSIE | Source private, no licence | Ideas only. |
| Parakeet TDT 0.6B v3 | CC-BY-4.0 | Credit required. |
| WeSpeaker ResNet34-LM | CC-BY-4.0 | Credit required. |
| Smart Turn v3.2 | BSD-2-Clause | |
| Silero VAD | MIT | |
| Phonon | Apache-2.0 | |
| Skydive | OpenAI's product | Take behaviours, not its name, assets or exact visuals. |

## 15. Open questions

1. Settled 17 December 2026: Spark and speechy are the owner's own, so their code and orb are used directly.
2. Settled 17 December 2026: Look 1, Edge.
3. Settled 17 December 2026: both, Claude Code on the Max plan first, then the Claude API (section 7).
4. Settled 17 December 2026: speech stays on the Mac, so speech-to-speech models are out (7.5).
5. Which apps matter most? Not decided. Phase 0 research proposes a list for the owner to confirm; it sets the
   accessibility test and the end-to-end task list.
6. Settled 17 December 2026: just for the owner for now (see Phase 5).
7. The name Sosia is settled for now. If this is ever sold publicly, get it trademark-checked first.

## 16. Where to look

| For | Read |
|---|---|
| Turn-taking logic | `~/Downloads/Spark/backend/src/Spark.Speech/Listening/Listener.cs`, `SentenceEnd.cs`, `Vocabulary.cs` |
| Models and audio features | `~/Downloads/Spark/backend/src/Spark.Speech/Models/`, `Audio/` |
| Settings | `~/Downloads/Spark/backend/src/Spark.Speech/SpeechOptions.cs`, `appsettings.json` |
| Reply chunking and clean-up | `~/Downloads/Spark/backend/src/Spark.App/Voice/` |
| Voice design rules | `~/Downloads/Spark/docs/design/voice.md` |
| Visual concepts and orb | `~/Downloads/Spark/docs/design/voice-concepts/`, `frontend/src/pages/voice/orb.ts` |
| Tuning history and numbers | `~/Downloads/speechy/docs/`, `config/profiles/` |
| Test scenarios and scorer | `~/Downloads/speechy/scenarios/`, `sim/src/speechy_sim/` |
| Claude computer use | Claude API docs, "Computer use tool" |
| Claude on the subscription | `docs/research/claude-subscription-connection.md`; `~/Downloads/lathe/shell/Sources/LatheCore/ClaudeCli.swift` |

Do not read or copy secrets from either repo (`speechy/.env`, `Spark/backend/.poc/`).
