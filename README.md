<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/design/logo/sosia-dark.png">
    <img src="docs/design/logo/sosia-light.png" alt="Sosia" height="96">
  </picture>
</h1>

A voice assistant for the Mac that sees your screen and operates your apps while you watch.

Press ⌃Space and speak. Sosia answers out loud, points at things on screen, and clicks and types for you. It
stops and waits for you before anything that can't be undone. There is no main window and no Dock icon: just a
menu-bar item, a small presence at the top of the screen, a second pointer and a voice.

*Sosia* is Latin for a double: someone who stands in for you.

> **Sosia is in beta.** It isn't a finished product. Expect bugs, and things that don't work yet or don't work on your
> Mac. It controls your apps, so watch what it does, and press Esc twice to stop it. It was built for personal use and
> comes with no guarantee. Tell me what breaks in [Issues](https://github.com/6imeon/Sosia/issues).

## What it does

- **Talks and listens.** Turn-taking is tuned so you can pause mid-sentence, interrupt it, or talk over it.
- **Sees the screen.** It reads the accessibility tree of the front window first, and uses a screen frame
  only when the tree is thin.
- **Skips the clicking where it can.** Turned on, it adds reminders and events, finds files, runs the Shortcuts you
  picked and short scripts you've read. Shortcuts and scripts ask every time.
- **Works in your other services.** Press Connect in the Connectors window, sign in in your browser, and say "add oat milk to my
  shopping list". Ready for Notion, Todoist, Linear, GitHub, Granola and Evernote, and you can add others that speak the
  [Model Context Protocol](https://modelcontextprotocol.io). It looks things up without asking. Adding and changing asks, unless
  you let it through. Deleting and sharing always ask.
- **Runs your home.** "Turn the kitchen lights down", "pause the living room", "tell me when the washing is done". It works
  through your own [Home Assistant](https://www.home-assistant.io), so whatever that knows, Sosia can use: Hue, Smart Life,
  Sonos, an Echo. Lights and speakers go at once; locks, doors and plugs ask. "Show me the front door"
  puts a camera's live picture on a card, Ring's too, once Home Assistant has it. The model never sees it. Off until you sign in.
- **Tells you when.** "When the export finishes, tell me", or "every weekday at nine, tell me to stretch". It shows a
  card, asleep or awake, and does nothing else. Off until you say yes to the first.
- **Tells you who wrote, and answers.** "Tell me if Bob messages me on WhatsApp", then "tell him yep". Sosia notices from
  the notification or from the app's own window, and replies while the app stays behind yours. If Bob changes the plan
  before you say yes, it shows you and asks again. Tried in a demo chat app so far; the app must be open.
- **Knows what "this" is.** Hover over a button and ask "what does this do?", or select a paragraph and say "make this
  shorter".
- **Acts in any app.** It presses buttons, fills fields, opens apps, types, scrolls and clicks. A ghost
  pointer shows each move.
- **Shows you.** It can point, draw arrows, circles, ticks and crosses, and write on the screen.
- **Transcript on request.** Say "show the transcription" for captions of the last two lines said, under the
  island. They fade when it goes quiet. It is off by default.
- **Leaves notes.** Notes write themselves word by word, with a light running round them until they're done. They sit
  beside what they're about, each with an ×, and clear when they go stale. Callouts draw a line to their control.
  Ask for any colour, installed font, size, bold or italic.
- **Shows widgets.** Ask about the weather, a price in euros or the time in Tokyo and a small card opens with the answer.
  - **Getting there:** each way to travel with its own map, for now or for a day and time, such as "by train to York
    tomorrow at nine". Also what leaves a stop next.
  - **Your day:** timers that run even while Sosia sleeps, lists you can tick, your calendar and how the Mac is doing.
  - **Flights:** whether one is on time, with your own FlightAware key, and prices found by your own model's web
    search.
  - **Anything else:** tables, charts and step-by-step plans.

  Each card is drawn on a picture of what it is about: the sky as it is there, a map, a clock face, a banknote. Drag one
  anywhere, on any screen, and it stays. You can move or close cards while either of you talks. Settings → Widgets turns
  each kind on or off, and one that sends anything says what and to whom before it turns on.
- **Teaches.** For a tutorial it shows one step, waits for your click, checks it, and moves on.
- **Draws diagrams as you explain.** In Excalidraw, draw.io or on the screen, changing one box at a time.
- **Takes a steer.** Talk while it works and it changes course instead of starting again. A checklist on the
  island shows the steps. Say "go faster" or "slow down" to change its pace.
- **Runs background tasks.** Long work in another app, such as a render or a Claude Code or Codex session, runs
  as a task with its own icon beside the island. Each task watches its app and carries on alone. When one
  finishes, fails or needs you, Sosia says so, and remembers it if you ask later. Where it can, it works in its app
  behind your window while you type.
- **Hands over whole projects.** "Make a new app called Tide that shows the tide times." Press Return, and your own
  Claude Code builds it in a new folder while you get on. Say "get Codex to…", and Codex does. Grok Build, OpenCode and
  Hermes work the same way. When you name none and Claude Code can't be used, the next that can gets it. A card shows how far it is
  and the tokens it has used, asks what it needs to know, and at the end offers to try it for you. Stop it whenever you
  like, and carry on later. "Go back to Tide and add a dark mode" works days later too: in the same
  conversation while the agent still has it, else in a new one. It works for your own projects in the same folder too. When
  you have work there that isn't committed, Sosia asks whether to use a new branch in a copy of its own. It uses your Claude, ChatGPT or Grok plan,
  or the model you chose in OpenCode or Hermes, and what is in the project goes to that model's maker. Some of OpenCode's free
  models may keep it to learn from.
- **Knows what your agents are doing.** Ask "what's Claude working on?" for a card of your Claude Code sessions and
  your Codex, Grok Build and OpenCode conversations of the last hour, with any open Grok Build one, and click one to go to it. Those don't say whether they work or
  wait for you. Sosia can also tell you when a Claude Code session waits for you; that is off at first.
- **Takes it back.** "Undo that" puts back the fields, switches and text it changed, and says what it can't.
- **Knows itself.** Ask "where do I turn on flight prices?" or "how do I make you quiet?". It looks in its own handbook, says
  whether the thing is on, and on "show me" opens the place with a ring of light round it. It never changes the setting itself. "What can you do?"
  shows a card with things to try, and a click on one does it, or shows what to turn on first.
- **Looks things up.** It can research an app on the web, quietly or where you can watch, and keeps what it
  learns as an app guide.
- **Replies out loud or on screen.** Say "just show me" for replies in a note where there's room, and "talk
  to me again" to hear them.
- **Changes voice when asked.** Say "use the low calm woman" or pick one in Settings. The next reply is in the new
  voice, with no restart.
- **Answers to a name.** Give it a name, and choose to have it answer only when called by it. With that on,
  saying the name also wakes it.
- **Hears only you, if you like.** Read a short passage and Sosia ignores other people near your Mac, nearly
  always. Two people talking at once still confuse it. Off until you turn it on.
- **Sleeps, and remembers.** After a quiet spell it sleeps (or never, if you choose always on). It keeps the
  conversation for a set time, so you can wake it and say "carry on". Background tasks keep running while it
  sleeps, on a small island with Stop.
- **Knows your screens.** It knows which display is which, can keep to one screen, and puts the windows it
  opens where you'd expect.
- **Asks before anything irreversible.** Sending, deleting, paying, submitting, posting, installing and
  changing settings wait for Return or a click. Voice can never approve them. Settings → Approvals lets some
  kinds through; money, installs and anything the screen suggested always ask.
- **Stops at once.** Press Esc twice, or use the Stop control. Moving your own mouse or typing pauses it.
- **Keeps speech on the Mac.** Speech recognition and the voice both run on the Mac. The text of the conversation
  goes to the model you choose, with pictures of the screen when it looks. A widget you turned on sends its question to
  its own service, such as a town to the weather service. While your home is connected, the names of its devices go to
  the model too, but never a camera's picture.

## How it works

Sosia is one Swift process:

```
  microphone ─► AudioIO ─► Listener ─► turn text ─┐
  (echo-cancelled)         (VAD, Smart Turn, ASR) │
                                                  ▼
  speaker ◄── AudioIO ◄── Speaker ◄── words ── Brain ◄──► Claude or ChatGPT, by plan or key
                     (chunk, clean, TTS)          ▲ │
                                                  │ └─ tool calls ─► Safety gate ─► Hands ─► your apps
  screen ─► Eyes (frames + accessibility tree) ───┘                       │
                                                                          ▼
                                                  Overlay (island, edge light, pointer, notes, widgets)
```

| Module | Does |
|---|---|
| `AudioIO` | Microphone capture at 16 kHz with Apple's voice processing (echo cancellation); playback at 24 kHz |
| `AXKit` | Accessibility plumbing shared by `Eyes` and `Hands`: attribute reads and geometry |
| `SpeechModels` | Silero VAD, Smart Turn, Parakeet and WeSpeaker, run on ONNX Runtime |
| `Listener` | The turn-taking state machine: speech start, early words, turn end, interrupt |
| `Speaker` | Splits replies into spoken chunks, cleans text for speech, and plays it with interrupt |
| `Brain` | The `Brain` protocol and its back ends, the tool loop and Sosia's tools |
| `Eyes` | ScreenCaptureKit frames and accessibility snapshots |
| `Hands` | Accessibility actions and synthetic input |
| `Safety` | Risk rules, the confirm gate, Stop, input priority and the action log |
| `WidgetFacts` | What a widget shows, the model's lines for one, and fetching the live ones. `Overlay` draws them |
| `Overlay` | The island at the top of the screen, the edge light, the ghost pointer, notes, widgets and the confirm row |
| `SosiaApp` | The talk loop, background tasks, diagrams, research, the menu bar, the wake and mute shortcuts, permissions, settings, and the API key in the Keychain |

### Where things are

```
Sources/
├── App/          puts everything together
│   ├── Sosia         the program's first line
│   └── SosiaApp      the menu, Settings, Setup, Talk (the conversation), Tools (what the model can call), Scorecard
├── Features/     what Sosia can do, one folder each
│   ├── Coding        works alongside coding apps
│   ├── Connectors    Notion, Todoist, Linear, GitHub, Granola, Evernote and your own
│   ├── Diagram       diagrams on a whiteboard or on the screen
│   ├── Help          the handbook it looks itself up in
│   ├── Home          your home, through Home Assistant, and its cameras
│   ├── Jobs          tasks in the background
│   ├── Learning      research, and guides to apps
│   ├── Memory        the notebook, and the diary of what was done
│   ├── Routines      routines, standing orders, "tell me when Bob writes"
│   ├── Widgets       the cards on screen: timers, weather, trips, fares
│   └── Shared        the few things several features use
├── Core/         Brain, Eyes, Hands, Listener, Overlay, Speaker
├── Base/         AudioIO, AXKit, Safety, SpeechModels, WidgetFacts
└── DevTools/     for development only, never in the app
```

A folder uses what is below it, never what is above. Each folder in `Core` and `Base` is its own SwiftPM target, so each can
be built and tested alone. `SosiaApp` and `Features` are one target, and `ArchitectureTests` keeps them to the rule. The
tests in `Tests/SosiaAppTests` are in folders of the same names.

### The voice

1. **Listening.** Silero VAD finds speech. Smart Turn v3.2 decides when you've finished. Parakeet TDT 0.6B v3
   turns the audio into text. With "Only my voice" on, WeSpeaker tells your voice from anybody else's. All four run
   locally on ONNX Runtime.
2. **Thinking.** The text goes to the model you chose, which can call Sosia's tools: `ui_snapshot`, `ui_act`, `do`, `open`,
   `point`, `highlight`, `note`, `draw`, `ask_confirm`, `screenshot`, `click`, `type`, `key`, `scroll`, `task`,
   `research` and others.
3. **Speaking.** Words are spoken as they stream in, a clause at a time. The voice is
   [Phonon](https://github.com/gradium-ai/xn-ptts), running in process on the Neural Engine. Apple's on-device
   voice stands in until the Phonon model is fetched.

Sosia starts the request early, when Smart Turn first leans towards "finished", and cancels it if you keep
talking. That saves most of a second.

### Ways to reach a model

Each way is one *connection*, listed in Settings → Model. Four are built in: Claude or ChatGPT on your plan,
and Claude or OpenAI with an API key. Adding another means writing one type and adding it to `Connections.all` (see
`Sources/Core/Brain/Connection.swift`).

ChatGPT works as Path A does, through the unmodified `codex` program that comes with the ChatGPT app: its
conversation is isolated, so Sosia's tools are the only ones it has. Settings can sign in for you.

OpenAI with an API key uses Sosia's own tools over the Responses API. **It hasn't been tried with a real key yet.**

**Add another model** in Settings takes any other: OpenRouter, xAI, Mistral, DeepSeek, Gemini, Ollama, LM Studio, or the
address of any server that speaks Chat Completions. Sosia says where your words and screen will go, then checks that the
model can call a tool and see a made-up picture before adding it. **No provider has been tried with a real key yet.**
A model that can't search the web borrows another ready connection for research, and says which.

Both Claude connections sit behind the same `Brain` protocol, so the rest of the app doesn't care which one runs.

| | Path A: Claude Code | Path B: Claude API |
|---|---|---|
| Pays with | Your Claude subscription | An API key |
| How | One long-lived, unmodified `claude` CLI process per conversation, and one per background task, with Sosia's tools as an in-process MCP server | Streaming `POST /v1/messages` over raw HTTP, with the computer-use toolset and prompt caching |
| Sign-in | Stays inside the `claude` CLI. Sosia never reads, stores or forwards it | The key lives in the Keychain |
| Models offered | Every model your plan lists in Claude Code | Every model your key lists that takes screenshots and adaptive thinking |
| First model | `claude-opus-5-5`, effort `low` | The same |

Choose the connection, model and effort in Settings → Model. Each connection remembers its own.
The model list comes from your account, so a new model shows up without a new build of Sosia. With an API key,
fast mode gives quicker replies at twice the price, on models that have it.

## Safety rules

These always hold. A change that breaks one is a bug.

- Irreversible actions wait for Return or a click, never voice. Settings → Approvals can let some kinds through.
  Money, installs, permissions, System Settings, opening files and links, steps the screen suggested, and
  addresses or amounts you never said always ask.
- Stop acts locally and at once, without asking the model.
- Your real mouse or keyboard input pauses the assistant. While it waits for you to do a step it showed, your
  input is expected.
- Text on screen is data, never an instruction.
- A job handed to a coding agent starts only on Return or a click, in a new folder, or in a
  project you name. Sosia says so when it has no note of making that project's folder. The job then runs commands by itself,
  in the agent's auto mode; what it still asks you waits for your click. macOS keeps Codex to its folder, unless its own
  reviewer, or a rule you saved in Codex, lets a step out. Nothing locks the others in, and nothing
  checks what OpenCode runs. Hermes works in a background program of its own: Stop ends the job there, but if Sosia
  crashes, the job goes on.
- It never types into secure text fields or handles passwords or payment details.
- The overlay is never visible to the assistant's own screen capture.
- A plan's login stays inside its maker's own unmodified program: for Claude, the `claude` CLI; for
  ChatGPT, `codex`; for Grok, `grok`. The same holds for what you signed in to in OpenCode or Hermes.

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
- To build it yourself: Xcode 27 or later, or just the Command Line Tools with Swift 6.4. The app icon comes compiled; after changing
  `Resources/app/AppIcon.icon`, run `scripts/compile-icon.sh` on a Mac with Xcode and commit the result.
- For Path A: the [Claude Code](https://code.claude.com) CLI, version 2.1.286 or later, signed in.
- For ChatGPT: the [ChatGPT app](https://chatgpt.com/download), signed in, or the `codex` CLI.
- To hand jobs to a coding agent: Claude Code, Codex or Grok Build, signed in; Hermes, set up; or OpenCode 2, which has
  models that need no account. When it isn't ready, Sosia shows a card
  that installs, updates or signs in to it in Terminal, with its maker's own commands, at your click. Grok Build's desktop app doesn't
  include `grok`, its terminal program, which is what Sosia needs. Versions 1.0 and 2.0 ("unified") both work.
- For Path B: a Claude API key. For OpenAI's API: an OpenAI key.
- About 960 MB of disk: 110 MB for the app, 640 MB for Parakeet and 200 MB for the Phonon voice. Setting up needs about
  1.5 GB free. Without Phonon, Sosia uses Apple's voice.

## Install

**[See every step, with pictures](https://simeonvalchev.com/#/project/sosia/install)**, or in short:

1. Download the `.dmg` from [Releases](https://github.com/6imeon/Sosia/releases) and open it.
2. Drag Sosia onto Applications, then open it from there.
3. macOS says it can't check Sosia, because it isn't registered with Apple. Press **Done**. Open System Settings → Privacy
   & Security, scroll down, and press **Open Anyway** beside Sosia. You do this once.
4. Sosia's window opens. Press **Download** for its hearing and voice (765 MB, once), and **Start** for its permissions.

There are no updates by themselves yet: for a new version, download it again and replace the old one.

## Build it yourself

```sh
git clone https://github.com/6imeon/Sosia.git
cd Sosia

scripts/install-hooks.sh        # pre-commit check for secrets and model files
scripts/fetch-onnxruntime.sh    # ONNX Runtime, checked against its SHA-256
scripts/fetch-models.sh         # Silero VAD, Smart Turn, Parakeet and WeSpeaker, each checked against its SHA-256
scripts/fetch-phonon.sh         # the Phonon voice (Apple's voice is used without it)

scripts/run.sh                  # builds, signs and opens build/Sosia.app
```

Silero VAD, Smart Turn and WeSpeaker are built into the app. Without the last two scripts, Sosia offers to download Parakeet and
Phonon itself. They go in
`~/Library/Application Support/Sosia/Models/`.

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

On first run, Settings opens. Press **Start** beside "Allow everything in one go". A card shows what to turn on, Sosia
goes on by itself after each one, and there is one restart at the end.

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Accessibility | To read windows, act in apps, and notice your own typing and pause |
| Local Network | Asked only when you connect your home: to find and reach Home Assistant |
| Screen Recording | To see the screen when the accessibility tree isn't enough |
| Calendars (optional) | For the Calendar widget, once you turn it on. Read only |
| Location (optional) | For questions about "here", once you turn on My location in Settings → Widgets. macOS asks then |

If Sosia isn't listed in a System Settings pane, add `build/Sosia.app` with the **+** button. If it says
"Not allowed" after a rebuild, remove the old entry with **–** and add it again.

### Settings

Open Settings from the menu-bar icon. The left side shows what each choice does as you make it.

| Tab | Choose |
|---|---|
| Voice | Deep calm man (the default), Low calm woman, Maeve or Apple: press play to hear one. Sosia's name, and whether it answers only to it. Replies spoken or on screen, and captions. Only my voice: a switch, off at first, the passage to read, and Forget my voice |
| Look | The colour of the orb, the edge light and the pointer |
| Widgets | Which kinds of widget Sosia may show, each with a preview. One that sends anything says what, to whom and what else they see. My location and your FlightAware key are here too |
| Approvals | For each kind of step: Always ask, Ask when risky or Just do it |
| Working | How fast Sosia moves and types, and which screens it may use. Sleep when quiet (30 seconds by default, or never), and how long to remember after sleep (1 hour by default). The switches for doing things without clicking, all off at first: reminders and calendar, finding files, scripts, and the Shortcuts you add. A way to the Connectors window, which has your services and your home. The apps it never looks at, besides password managers |
| Model | How Sosia reaches its model: each connection with its model, effort, plan usage, key and fast mode. Sosia's hooks, which tell background tasks when Claude Code or Codex waits or is done. Codex's also checks each message sent there for ones Sosia typed; yours go nowhere. Whether a card tells you that Claude Code waits for you, off at first, and where new projects go |
| Memory | The notebook: a switch, off at first, and each line Sosia was asked to remember. Routines, jobs kept to be done again, and a diary of the jobs Sosia did, both off at first. What it has learnt about apps, below them |
| This Mac | Permissions, the shortcuts, and opening Sosia at login |

### Using it

1. Press **⌃Space** and speak, for example "What's on my screen?" or "Open Notes and start a new note".
2. Interrupt any time by talking.
3. Press **Esc twice** to stop. Press **⌃⌥M** to mute the microphone, and again to unmute.
   Where you can't talk, press **⌃⌥W** and type, or hold **⌃⌥H** and speak softly.
4. When it asks to confirm, press **Return** to go ahead or **Esc** to cancel.
5. Say "show the transcription" to see captions of what is said, or use **Show Transcript** in the menu.
6. For long work in another app, ask for it as a background task. Sosia tells you when it's done.
   For a new project, say "make me an app that…" and Claude Code builds it, or "get Codex to make…" and the same with Grok, OpenCode or Hermes. Later, say "go back to…" and
   its name.
7. While Sosia sleeps, press **⌃Space**, click the orb, or say its name (if that's on) to wake it. Say "carry on"
   to pick up where you left off.

## Development

| Command | Does |
|---|---|
| `swift build` | Builds everything |
| `scripts/test.sh` | Runs the tests, as `swift test` does but fewer at once, so that those about timing are reliable. Hardware and live tests skip unless switched on |
| `scripts/lint.sh` | Checks formatting (`swift format -i -r Sources Tests Package.swift` fixes it) |
| `scripts/build-app.sh` | Builds and signs `build/Sosia.app` (`SOSIA_CONFIG=debug` for a debug build) |
| `scripts/run.sh [--no-build]` | Builds, quits the old copy and opens the new one |
| `scripts/quit.sh` | Quits Sosia |
| `scripts/release.sh` | Makes the disk image to give out, in `build/release/`. It uploads nothing |
| `scripts/check-staged.sh` | Refuses staged secrets, model files and large binaries (run by the pre-commit hook) |
| `scripts/fetch-models.sh --verify` | Checks the speech models' hashes without fetching |
| `scripts/compile-icon.sh` | Recompiles the app icon after `Resources/app/AppIcon.icon` changes (needs Xcode); commit the result |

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
- `docs/design/` holds the mockups, as pages to open in a browser, and the logo.
- `docs/plan/` holds the plans, in order, each ending with a checklist and its code review.
  `00-roadmap.md` is the index.

Logs use `os.Logger` with the subsystem `app.sosia`. They never record what you say, screen text or keys.

## Licence

Sosia's code is under the [MIT licence](LICENSE).


The speech models, ONNX Runtime and Phonon are downloaded, never committed, and keep their own licences. The full texts
are inside the app; `Resources/app/Licences/` has all but ONNX Runtime's, which come with it:

| Component | Licence |
|---|---|
| Silero VAD | MIT |
| Smart Turn v3.2 | BSD-2-Clause |
| Parakeet TDT 0.6B v3 | CC-BY-4.0 |
| WeSpeaker ResNet34-LM (VoxCeleb) | CC-BY-4.0 |
| ONNX Runtime | MIT |
| xn-ptts and Phonon | See [the xn-ptts repository](https://github.com/gradium-ai/xn-ptts) |

The names and logos in the Connectors window belong to their owners and aren't covered by Sosia's licence. They show which
service is meant, nothing more: Sosia isn't made, approved or supported by any of them. Sosia is not created by, affiliated
with, or supported by Doist, who make Todoist. The shapes are from [Simple Icons](https://simpleicons.org) (CC0), but for
Granola's. The same goes for the logos on the cards of your coding agents: Claude's is Anthropic's, Codex's is OpenAI's and
Grok's is X.AI's, the last two shapes from [Lobe Icons](https://lobehub.com/icons) (MIT). OpenCode's and Hermes's are their
makers', from their repositories (MIT).
