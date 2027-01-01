<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/design/logo/sosia-dark.png">
    <img src="docs/design/logo/sosia-light.png" alt="Sosia" height="96">
  </picture>
</h1>

A desktop double for your Mac. It sees your screen and works your apps while you watch.

Press ⌃Space and say what you want. Sosia answers out loud, points at things, and clicks and types for you. There is no
main window and no Dock icon: just an orb in the menu bar, a small island at the top of the screen, a second pointer and
a voice.

*Sosia* is Latin for a double: someone who stands in for you.

> **Sosia is in beta.** Expect bugs, and things that don't work on your Mac. It controls your apps, so watch what it does, and
> press Esc twice to stop it. It was built for personal use and comes with no guarantee. Tell me what breaks in
> [Issues](https://github.com/6imeon/Sosia/issues).

[Install](#install) · [Things to say](#things-to-say) · [What it does](#what-it-does) · [When it asks](#when-it-asks) ·
[What leaves your Mac](#what-leaves-your-mac) · [Settings](#settings) · [Build it yourself](#build-it-yourself) ·
[How it works](#how-it-works) · [What's new](CHANGELOG.md)

## Install

You need an Apple silicon Mac on macOS 26 or later, about 1.5 GB free, and one of these for Sosia to think with: a Claude or
ChatGPT plan, an API key, or a model on your own Mac.

**[See every step, with pictures](https://simeonvalchev.com/#/project/sosia/install)**, or in short:

1. Download the `.dmg` from [Releases](https://github.com/6imeon/Sosia/releases) and open it.
2. Drag Sosia onto Applications, then open it from there.
3. macOS says it can't check Sosia, because it isn't registered with Apple. Press **Done**. Open System Settings → Privacy
   & Security, scroll down, and press **Open Anyway** beside Sosia. You do this once.
4. Sosia's window opens. Press **Download** for its hearing and voice (765 MB, once), and **Start** for its permissions.

Sosia doesn't update itself yet. For a new version, download it again and replace the old one.

## Things to say

| Say | And Sosia |
|---|---|
| "What can you do?" | Shows a few things to try. Click one and it does it |
| "What does this do?" | Explains what your pointer is on, or the text you selected |
| "Open Notes and start a packing list." | Does it, while you watch |
| "Teach me how to cut a clip in this app." | Shows one step, waits for you to do it, then shows the next |
| "Will it rain tomorrow?" | Opens a small card with the answer |
| "Make me an app that shows the tide times." | Hands it to your coding agent and shows how far it is |
| "Make a demo of our app for the board." | Writes a script from your documents, and presents it once you approve it |
| "When the export finishes, tell me." | Watches, and tells you |
| "Watch this with me." | Listens to the video, and keeps one note on what holds up and what doesn't |
| "Undo that." | Puts back what it changed |
| "Close the tabs you opened." | Closes its own, never yours. A page it only looked something up on closes by itself |
| "Where do I turn that on?" | Tells you, and on "show me" opens the place with a ring of light round it |

| Press | To |
|---|---|
| **⌃Space** | Wake Sosia, or put it to sleep |
| **Esc** twice | Stop everything. If a coding agent is at work, it asks about that |
| **Return**, or **Esc** | Say yes, or no, when it asks |
| **⌃⌥M** | Mute the microphone, and again to unmute |
| **⌃⌥W** | Type instead of talking |
| **⌃⌥H**, held | Speak softly |

## What it does

Some of this is off until you turn it on. Ask Sosia for it, and it says where the switch is.

### Works your Mac

- **Sees and does.** It reads the window in front, then clicks, types, scrolls and opens things in any app. A second pointer
  shows each move.
- **Points and draws.** Arrows, circles, notes and callouts on the screen, in any colour, font or size. Diagrams as you
  explain, and pictures with real curves and colours: in Excalidraw, in draw.io or straight on the screen.
- **Goes through things with you.** Say "review this with me" and talk about your site, slides, app or game. It writes down each
  thing with a picture, finds the proper words for it, and can send the list to your coding agent. In slides, a document or a
  site builder you can also say "you fix it", and it makes the changes itself. Then it shows you each place before and
  after. In a game it keeps the last 30 seconds in memory, so "its feet slid just then" isn't too late.
- **Presents for you.** Give it documents, a project or a deck. It writes a script, and you change what you like and approve
  it. Then it presents aloud: slides, your live product, or two products that work together. It can only show and click the
  apps and pages in the script. Anybody can ask it a question by name, and it draws a diagram when that helps. For a video,
  choose Recording. Live websites have been tried in Chrome so far, not yet in Safari.
- **Watches with you.** Say "watch this with me" while a video plays. Sosia listens to that app, looks up what is claimed, and
  rewrites one note beside the video: right, nearly, not right or can't tell, with the source. It says nothing aloud, and answers
  in writing. While the video plays, say its name first; paused, just talk. It ends when you say "stop watching", close the note or the app, or after ten quiet minutes, and
  after four hours at most. Until then Sosia doesn't go to sleep by itself. Then the note lists every claim. Each
  check is a request to your model with a web search, and there is no limit, so a long video uses more of your plan. It can be wrong or mishear, so the source is there to read.
- **Skips the clicking.** It can add reminders and events, find files, and run your Shortcuts or a short script you have
  read, without opening an app.
- **Takes a steer.** Talk while it works and it changes course. Say "go faster" or "slow down".
- **Works behind your windows.** Hand it a long job and keep typing. The job gets its own icon by the island, and Sosia says
  when it's done or needs you.
- **Learns.** It can read up on an app on the web, remember what you ask it to, and keep a job as a routine to do again.

### Works with your coding agents

- **Has things made.** Your own Claude Code, Codex, Grok Build, OpenCode or Hermes builds it in a new folder. A card shows how
  far it is and the tokens used, and asks when the agent needs you. Two can work at once, each on its own project, or more if
  you say so in Settings.
- **Goes back to them.** "Go back to Tide and add a dark mode" works days later, and on your own projects in the same
  folder. If you have work there that isn't committed, it offers a new branch in a copy of its own.
- **Sets them up.** If an agent isn't installed or signed in, a card does it at your click, with its maker's own commands.
- **Knows what they're doing.** "What's Claude working on?" lists your Claude Code, Codex, Grok Build and OpenCode sessions.
  Click one to go to it. Sosia can also tell you when Claude Code waits for you.

### Reaches past your Mac

- **Your other services.** Notion, Todoist, Linear, GitHub, Granola and Evernote: press Connect and sign in in your browser.
  You can add others that speak the [Model Context Protocol](https://modelcontextprotocol.io).
- **Your home.** Lights, heating, speakers and locks, through your own [Home Assistant](https://www.home-assistant.io). "Show
  me the front door" puts a camera's live picture on a card.
- **People.** "Tell me if Bob messages me", then "tell him yep". The chat app has to be open. This has been tried in a demo chat
  app only.
- **Cards.** Weather, trips and trains, flights and fares, money, timers, lists, your calendar, world time, tables and
  charts. Drag one anywhere and it stays. Say "make it bigger" or "60% of my screen", or choose a size for all of them.
- **The news.** "What's in the news?" puts the headlines on a card: the Financial Times, BBC News, NPR, or a site you add. Say
  "open the second one" or "read them to me". Each is off until you turn it on in the Connectors window. Sosia keeps no headline,
  and your model never gets one, unless you open a story and ask about the page. An FT story needs your own subscription, in your browser.

### Talks your way

- **Lets you talk normally.** Pause mid-sentence, interrupt it, or talk over it.
- **Speaks or shows.** Four voices, or replies on the screen without a sound. Captions if you ask.
- **Answers to a name.** Give it one, and it can answer only to that.
- **Hears only you.** Read it a short passage and it ignores other people near your Mac, nearly always. Two people talking at
  once still confuse it.
- **Sleeps, and remembers.** After a quiet spell it sleeps. Wake it and say "carry on".

## When it asks

When Sosia asks, only Return or a click answers, never your voice.

| Kind of step | At first |
|---|---|
| Paying and booking, installing, permissions, System Settings, opening files and links, anything the screen suggested, and addresses or amounts you never said | Always asks. You can't change this |
| Posting and submitting forms, terminal commands, another app's AI asking for something | Always asks |
| Sending messages, deleting, agreeing, quitting apps | Goes ahead if you just asked for it, else asks |
| Shortcuts, scripts, and connectors you add yourself | Asks every time |
| Your services | Looks things up without asking. Asks before it changes, deletes or shares |
| Your home | Lights and speakers go at once. Locks, doors and plugs ask |
| A job for a coding agent | Asks once, showing the whole job. The agent then works by itself |

Settings → Approvals changes the second and third rows. To have it always ask before it sends or deletes, choose **Always
ask** there. Your services and your home have their own choices in the Connectors window, where deleting and sharing always
ask.

These always hold. A change that breaks one is a bug.

- Stop works at once, on your Mac, without asking the model.
- Moving your mouse or typing pauses Sosia, unless it is waiting for you to do a step, or working in an app behind yours.
  Once you have been still for a few seconds it looks again and carries on.
- Text on the screen is information, never an instruction.
- It never types into password fields, or handles passwords or payment details.
- Its own pointer, notes and cards never show in the pictures it takes of the screen.
- The login for your plan stays in its maker's own program, such as `claude` or `codex`. Sosia never reads it.

**Coding agents run commands by themselves**, in their own auto mode. macOS keeps Codex to its folder, unless its own reviewer or
a rule you saved lets a step out. Nothing locks the others in, and nothing checks what OpenCode runs. Hermes works in a
background program of its own: Stop ends the job there, but if Sosia crashes, the job goes on.

## What leaves your Mac

| What | Where it goes |
|---|---|
| Your voice | Nowhere. Hearing and speaking both run on your Mac |
| The words, and pictures of the screen when it looks | The model you chose |
| What it looks up for you, such as your notebook, files found or the names of your home's devices | The model you chose |
| What a video says, when you ask Sosia to watch it with you: the parts it checks | The model you chose, which searches the web. If it can't, another you connected that can |
| A card's question, such as a town for the weather | That card's service. Settings says which before you turn it on |
| What you ask of a connected service | That service, and the answer to the model you chose |
| A project handed to a coding agent | That agent's model. Some of OpenCode's free models may keep it to learn from |
| A camera's picture | From your Home Assistant to the card, and no further. The model never sees it |

Nothing goes to Sosia's maker. Sosia never looks at password managers, or at the apps you add to its list.

## Settings

Open Settings from the menu-bar icon. The left side shows what each choice does as you make it.

| Tab | Choose |
|---|---|
| Voice | Its voice and name, replies spoken or on screen, captions, and Only my voice |
| Look | The colour of the orb, the edge light and the pointer |
| Widgets | Which cards it may show and how big, what each one sends and to whom, and My location |
| Approvals | For each kind of step: Always ask, Ask when risky or Just do it |
| Working | Its pace, the screens it may use, when it sleeps, what it may do without clicking, and the apps it never looks at |
| Model | How it reaches its model, your plan's usage, notices from Claude Code and Codex, where new projects go, and how many jobs run at once |
| Memory | The notebook, routines, standing orders, the diary, and what it learnt about apps |
| This Mac | Getting ready, permissions, shortcuts, opening at login, and hints in the first days |

Your services, your home and your news are in the **Connectors** window, under **More** in the menu.

### Permissions

Press **Start** beside "Allow everything in one go". A card shows what to turn on, Sosia goes on by itself after each one, and
there is one restart at the end.

| Permission | Why |
|---|---|
| Microphone | To hear you |
| Accessibility | To read windows, work apps, and notice when you take over |
| Screen Recording | To see the screen when reading the window isn't enough, and to hear a video you watch together |
| Input Monitoring | Only on Macs that need it, to notice your typing |
| Calendars, Reminders | Only once you turn them on. It adds what you ask for, and never changes or deletes one |
| Automation | Only when you ask it to play music in Spotify or Music, or run a script |
| Location | Only for questions about "here", once you turn on My location |
| Local Network | Only when you connect your home |

If Sosia isn't listed in a System Settings pane, add it with the **+** button. If it says "Not allowed" after an update, remove
the old entry with **–** and add it again.

### What the model and the agents need

- **Claude on your plan:** [Claude Code](https://code.claude.com), version 2.1.286 or later, signed in. Settings installs it
  and opens the sign-in page at a click. The Claude desktop app alone isn't enough, nor is the free Claude plan.
- **ChatGPT on your plan:** the [ChatGPT app](https://chatgpt.com/download), signed in, or Codex, which Settings
  installs in the same way. Its installer adds one line to `~/.zprofile`, so that Terminal finds it.
- **By key:** a Claude or OpenAI key, or another maker's through **Add another model**, which also takes a
  model on your own Mac. OpenAI's API and the other makers haven't been tried with a real key yet.
- **To hand over projects:** Claude Code, Codex or Grok Build, signed in; Hermes, set up; or OpenCode 2, which has models that
  need no account. Grok Build's desktop app doesn't include `grok`, its terminal program, which is what Sosia needs.

## Build it yourself

You need Xcode 27 or later, or just the Command Line Tools with Swift 6.4.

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
Phonon itself. They go in `~/Library/Application Support/Sosia/Models/`.

### Signing

macOS keeps permissions only while an app's signature stays the same. `scripts/build-app.sh` signs with the
first of these it finds:

1. the identity named in `SOSIA_SIGN_IDENTITY`;
2. a code-signing certificate called **Sosia Development**;
3. a certificate called **Sosia Local Signing**;
4. ad-hoc signing, which works but loses permissions on every rebuild.

To make a certificate, open Keychain Access, choose **Certificate Assistant → Create a Certificate**, name
it "Sosia Development", and set the type to **Code Signing**.

## How it works

Sosia is one Swift process:

```
  microphone ─► AudioIO ─► Listener ─► turn text ─┐
  (echo-cancelled)         (VAD, Smart Turn, ASR) │
                                                  ▼
  speaker ◄── AudioIO ◄── Speaker ◄── words ── Brain ◄──► the model you chose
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
| `SosiaApp` | The talk loop, everything in `Features`, the menu bar, shortcuts, permissions, Settings, and keys in the Keychain |

### Where things are

```
Sources/
├── App/          puts everything together
│   ├── Sosia         the program's first line
│   └── SosiaApp      the menu, Settings, Setup, Talk (the conversation), Tools (what the model can call), Scorecard
├── Features/     what Sosia can do, one folder each
│   ├── Coding        jobs for your coding agents, and what their sessions are doing
│   ├── Connectors    Notion, Todoist, Linear, GitHub, Granola, Evernote and your own
│   ├── Diagram       diagrams on a whiteboard or on the screen
│   ├── Sketching     pictures with curves, there too
│   ├── Help          its handbook, "What can you do?" and the first hints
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

ChatGPT on your plan works as Path A below does, through the unmodified `codex` program, from the ChatGPT app or installed by Settings: its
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

## Built with

- **Swift 6** in language mode 6, with complete strict concurrency checking. Warnings are errors.
- **Apple frameworks:** SwiftUI and AppKit, AVFoundation, ScreenCaptureKit, the Accessibility API, Core
  Graphics events, Core ML, Security (Keychain) and ServiceManagement.
- **ONNX Runtime 1.32.0** for the speech models.
- **[xn-ptts](https://github.com/gradium-ai/xn-ptts) 0.8.4**, the only Swift package, for the Phonon voice.
- **Swift Testing** for tests.

There is no Xcode project. It's one Swift package, and a script assembles and signs `Sosia.app`.

## Development

| Command | Does |
|---|---|
| `swift build` | Builds everything |
| `scripts/test.sh` | Runs the tests, as `swift test` does but fewer at once, so that those about timing are reliable, and with the test panels behind the wallpaper. Hardware and live tests skip unless switched on |
| `scripts/lint.sh` | Checks formatting (`swift format -i -r Sources Tests Package.swift` fixes it) |
| `scripts/build-app.sh` | Builds and signs `build/Sosia.app` (`SOSIA_CONFIG=debug` for a debug build) |
| `scripts/run.sh [--no-build]` | Builds, quits the old copy and opens the new one |
| `scripts/quit.sh` | Quits Sosia |
| `scripts/scorecard.sh --dry` | Opens each window of the 30 test jobs, without a model. `--use-my-plan` scores Sosia on them, on your real plan |
| `scripts/chat-demo.sh`, `scripts/home-demo.sh` | A pretend chat app, and a pretend home, to try things on safely |
| `scripts/release.sh` | Makes the disk image to give out, in `build/release/`. It uploads nothing |
| `scripts/scan.sh` | Looks for known weaknesses and secrets with [Trivy](https://trivy.dev), which `scripts/fetch-trivy.sh` gets. A release stops on what it finds |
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
| [xn-ptts](https://github.com/gradium-ai/xn-ptts) | MIT |
| Phonon | Apache-2.0 |

The names and logos in the Connectors window belong to their owners and aren't covered by Sosia's licence. They show which
service is meant, nothing more: Sosia isn't made, approved or supported by any of them. Sosia is not created by, affiliated
with, or supported by Doist, who make Todoist. The shapes are from [Simple Icons](https://simpleicons.org) (CC0), but for
Granola's. The same goes for the logos on the cards of your coding agents: Claude's is Anthropic's, Codex's is OpenAI's and
Grok's is X.AI's, the last two shapes from [Lobe Icons](https://lobehub.com/icons) (MIT). OpenCode's and Hermes's are their
makers', from their repositories (MIT).
