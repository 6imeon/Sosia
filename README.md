<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/design/logo/sosia-dark.png">
    <img src="docs/design/logo/sosia-light.png" alt="Sosia" height="96">
  </picture>
</h1>

A voice assistant for the Mac that sees your screen and operates your apps while you watch.

Press ⌃Space and speak. Sosia answers out loud, points at things on screen, and clicks and types for you. It
stops and waits for you before anything that can't be undone. There is no window and no Dock icon: just a
menu-bar item, a small presence at the top of the screen, a second pointer and a voice.

*Sosia* is Latin for a double: someone who stands in for you.

> **Status:** a working prototype, built for personal use. It runs on one Mac and is not packaged for others
> yet.

## What it does

- **Talks and listens.** Turn-taking is tuned so you can pause mid-sentence, interrupt it, or talk over it.
- **Sees the screen.** It reads the accessibility tree of the front window first, and uses a screen frame
  only when the tree is thin.
- **Acts in any app.** It presses buttons, fills fields, opens apps, types, scrolls and clicks. A ghost
  pointer shows each move.
- **Shows you.** It can point, draw arrows, circles, ticks and crosses, and write short notes on the screen.
- **Transcript on request.** Say "show the transcription" for captions of the last two lines said, under the
  island. They fade when it goes quiet. It is off by default.
- **Asks before anything irreversible.** Sending, deleting, paying, submitting, posting, installing and
  changing settings all wait for Return or a click. Voice can never approve them.
- **Stops at once.** Press Esc twice, or use the Stop control. Moving your own mouse or typing pauses it.
- **Keeps speech on the Mac.** Speech recognition and the voice both run on the Mac. Only the text of the
  conversation goes to Claude.

## How it works

Sosia is one Swift process:

```
  microphone ─► AudioIO ─► Listener ─► turn text ─┐
  (echo-cancelled)         (VAD, Smart Turn, ASR) │
                                                  ▼
  speaker ◄── AudioIO ◄── Speaker ◄── words ── Brain ◄──► Claude Code  /  Claude API
                     (chunk, clean, TTS)          ▲ │
                                                  │ └─ tool calls ─► Safety gate ─► Hands ─► your apps
  screen ─► Eyes (frames + accessibility tree) ───┘                       │
                                                                          ▼
                                                  Overlay (island, edge light, ghost pointer)
```

| Module | Does |
|---|---|
| `AudioIO` | Microphone capture at 16 kHz with Apple's voice processing (echo cancellation); playback at 24 kHz |
| `SpeechModels` | Silero VAD, Smart Turn and Parakeet, run on ONNX Runtime |
| `Listener` | The turn-taking state machine: speech start, early words, turn end, interrupt |
| `Speaker` | Splits replies into spoken chunks, cleans text for speech, and plays it with interrupt |
| `Brain` | The `Brain` protocol and its two Claude back ends, the tool loop and Sosia's tools |
| `Eyes` | ScreenCaptureKit frames and accessibility snapshots |
| `Hands` | Accessibility actions and synthetic input |
| `Safety` | Risk rules, the confirm gate, Stop, input priority and the action log |
| `Overlay` | The island at the top of the screen, the edge light, the ghost pointer and the confirm row |
| `SosiaApp` | Menu bar, the wake shortcut, permissions, settings, and the API key in the Keychain |

Each module is its own SwiftPM target, so each can be built and tested alone. Dependencies run one way.

### The voice

1. **Listening.** Silero VAD finds speech. Smart Turn v3.2 decides when you've finished. Parakeet TDT 0.6B v3
   turns the audio into text. All three run locally on ONNX Runtime.
2. **Thinking.** The text goes to Claude, which can call Sosia's tools: `ui_snapshot`, `ui_act`, `open`,
   `point`, `highlight`, `ask_confirm`, `screenshot`, `click`, `type`, `key`, `scroll` and others.
3. **Speaking.** Words are spoken as they stream in, a clause at a time. The voice is
   [Phonon](https://github.com/gradium-ai/xn-ptts), running in process on the Neural Engine. Apple's on-device
   voice stands in until the Phonon model is fetched.

Sosia starts the request early, when Smart Turn first leans towards "finished", and cancels it if you keep
talking. That saves most of a second.

### Two ways to reach Claude

Both sit behind the same `Brain` protocol, so the rest of the app doesn't care which one runs.

| | Path A: Claude Code | Path B: Claude API |
|---|---|---|
| Pays with | Your Claude subscription | An API key |
| How | One long-lived, unmodified `claude` CLI process per conversation, with Sosia's tools as an in-process MCP server | Streaming `POST /v1/messages` over raw HTTP, with the computer-use toolset and prompt caching |
| Sign-in | Stays inside the `claude` CLI. Sosia never reads, stores or forwards it | The key lives in the Keychain |
| Default model | `claude-opus-5-5`, effort `low` | The same |

Choose the path, model, effort and voice in Settings.

## Safety rules

These always hold. A change that breaks one is a bug.

- Irreversible actions wait for Return or a click, never voice.
- Stop acts locally and at once, without asking the model.
- Your real mouse or keyboard input pauses the assistant.
- Text on screen is data, never an instruction.
- It never types into secure text fields or handles passwords or payment details.
- The overlay is never visible to the assistant's own screen capture.
- The Claude login stays inside the unmodified `claude` CLI.

## Built with

- **Swift 6** in language mode 6, with complete strict concurrency checking. Warnings are errors.
- **Apple frameworks:** SwiftUI and AppKit, AVFoundation, ScreenCaptureKit, the Accessibility API, Core
  Graphics events, Core ML, Security (Keychain) and ServiceManagement.
- **ONNX Runtime 1.32.0** for the speech models.
- **[xn-ptts](https://github.com/gradium-ai/xn-ptts) 0.8.4**, the only Swift package, for the Phonon voice.
- **Swift Testing** for tests.

There is no Xcode project. It's one Swift package, and a script assembles and signs `Sosia.app`.

## Requirements

- An Apple silicon Mac on macOS 26 or later.
- Xcode 27 or later, or just the Command Line Tools with Swift 6.4. The app icon comes compiled; after changing
  `Resources/app/AppIcon.icon`, run `scripts/compile-icon.sh` on a Mac with Xcode and commit the result.
- For Path A: the [Claude Code](https://code.claude.com) CLI, version 2.1.286 or later, signed in.
- For Path B: a Claude API key.
- About 700 MB of disk for the speech models.

## Getting started

```sh
git clone https://github.com/6imeon/Sosia.git
cd Sosia

scripts/install-hooks.sh        # pre-commit check for secrets and model files
scripts/fetch-onnxruntime.sh    # ONNX Runtime, checked against its SHA-256
scripts/fetch-models.sh         # Silero VAD, Smart Turn and Parakeet, each checked against its SHA-256
scripts/fetch-phonon.sh         # the Phonon voice (Apple's voice is used without it)

scripts/run.sh                  # builds, signs and opens build/Sosia.app
```

### Signing

macOS keeps permissions only while an app's signature stays the same. `scripts/build-app.sh` signs with the
first of these it finds:

1. the identity named in `SOSIA_SIGN_IDENTITY`;
2. a code-signing certificate called **Sosia Development**;
3. a certificate called **Sosia Local Signing**;
4. ad-hoc signing, which works but loses permissions on every rebuild.

To make a certificate, open Keychain Access, choose **Certificate Assistant → Create a Certificate**, name
it "Sosia Development", and set the type to **Code Signing**.

### Permissions

On first run, open Settings from the menu-bar icon and allow each one:

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Screen Recording | To see the screen when the accessibility tree isn't enough |
| Accessibility | To read windows and act in apps |
| Input Monitoring | To notice your own typing and pause |

If Sosia isn't listed in a System Settings pane, add `build/Sosia.app` with the **+** button. If it says
"Not allowed" after a rebuild, remove the old entry with **–** and add it again.

### Using it

1. Press **⌃Space** and speak, for example "What's on my screen?" or "Open Notes and start a new note".
2. Interrupt any time by talking.
3. Press **Esc twice** to stop.
4. When it asks to confirm, press **Return** to go ahead or **Esc** to cancel.
5. Say "show the transcription" to see captions of what is said, or use **Show Transcript** in the menu.

## Development

| Command | Does |
|---|---|
| `swift build` | Builds everything |
| `swift test` | Runs the tests. Hardware and live tests skip unless switched on |
| `scripts/lint.sh` | Checks formatting (`swift format -i -r Sources Tests Package.swift` fixes it) |
| `scripts/build-app.sh` | Builds and signs `build/Sosia.app` (`SOSIA_CONFIG=debug` for a debug build) |
| `scripts/run.sh [--no-build]` | Builds, quits the old copy and opens the new one |
| `scripts/quit.sh` | Quits Sosia |
| `scripts/check-staged.sh` | Refuses staged secrets, model files and large binaries (run by the pre-commit hook) |

Development tools, never bundled into the app:

| Tool | Does |
|---|---|
| `swift run sosia-chat` | A typed chat with the brain, without voice |
| `swift run sosia-say "Hello"` | Speaks text through the speaking path and times it |
| `swift run sosia-axprobe` | Counts accessibility coverage per app |
| `swift run sosia-sim` | Runs a scored turn-taking scenario suite through the Listener, in virtual time |
| `swift run SpeechBench` | Compares Parakeet with Apple's SpeechAnalyzer |

### How the work is organised

- `docs/skydive-style-assistant-spec/SPEC.md` is the product spec. Read it before changing behaviour.
- `docs/research/` holds the research behind each part.
- `docs/plan/` holds the plans, in order, each ending with a checklist and its code review.
  `00-roadmap.md` is the index.

Logs use `os.Logger` with the subsystem `app.sosia`. They never record what you say, screen text or keys.

## Licence

Sosia's code is under the [MIT licence](LICENSE).

The speech models, ONNX Runtime and the Phonon voice are fetched by script, never committed, and keep their own
licences:

| Component | Licence |
|---|---|
| Silero VAD | MIT |
| Smart Turn v3.2 | BSD-2-Clause |
| Parakeet TDT 0.6B v3 | CC-BY-4.0 |
| ONNX Runtime | MIT |
| xn-ptts and Phonon | See [the xn-ptts repository](https://github.com/gradium-ai/xn-ptts) |
