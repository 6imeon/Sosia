# Plan 00: roadmap to a working prototype

**Date:** 2026-12-17
**Goal:** a working prototype of Sosia. Press ⌃Space and talk. It answers out loud through Claude on the Max
plan, sees the screen, points at things, and operates apps, stopping for Return before anything irreversible.
**Based on:** `docs/skydive-style-assistant-spec/SPEC.md` (draft 2) and the research in `docs/research/`.

## How each plan runs

1. Build the plan's checklist, ticking items in the plan file as they land.
2. Run `sosia-code-review` against the plan, fix the findings, and record the ones not fixed.
3. Commit and push, checking that no secrets, `.env` files, models or personal data are staged (the
   pre-commit hook checks too). Then start the next plan.
4. If the work shows a new plan is needed, research it into `docs/research/`, add the plan here, and carry on.

## Plans, in order

| # | Plan | Gives | Depends on | Status |
|---|---|---|---|---|
| 01 | `01-foundation.md` | Package, app bundle, signing, menu bar, ⌃Space, Esc-Esc, permissions, plain overlay panels | — | Built; owner checks pending |
| 02 | `02-brain.md` | Claude Code brain on the Max plan, Sosia's tool channel, a text chat harness | 01 | Done: reviewed, committed |
| 03 | `03-listening.md` | ONNX Runtime, the three speech models, Spark's listener ported with its tests | 01 | Done: reviewed, committed |
| 04 | `04-speaking-and-audio.md` | Echo-cancelled AudioIO, Spark's reply side ported, text-to-speech | 01 | Done; two owner checks pending |
| 05 | `05-talk-loop.md` | Voice in, voice out: Listener → Brain → Speaker, interrupt, states on the overlay | 02, 03, 04 | Done: reviewed, committed, checked by hand |
| 06 | `06-eyes-hands-safety.md` | Accessibility snapshots, screen frames, actions, the confirm gate, stop, input priority, action log | 02, 05 | Built; owner checks pending |
| 07 | `07-edge-look.md` | The Edge look: orb, edge light, island, ghost pointer, confirm row | 01, 06 | Done: reviewed, committed; owner checks pending |
| 08 | `08-feel.md` | Early start, progress lines, speak-while-acting, the Phase 0 benchmarks | 05, 06 | Done: reviewed, committed; owner checks pending |
| 09 | `09-claude-api-brain.md` | The Claude API brain (Path B): streaming, the computer toolset, caching, refusals; built and tested with fakes | 02, 06, 08 | Done; live runs wait for an API key |
| 10 | `10-finish.md` | Settings for model, effort and voice; start at login; permission status; a first-run welcome | 09 | Done; owner checks pending |
| 11 | `11-draw-write-transcript.md` | Drawing and writing on the screen, the transcript on request, Stop as an icon, five logo ideas | 07, 10 | Done; the owner chose the orb as the logo (plan 12) |
| 12 | `12-transcript-voice-icon.md` | A transcript box that fits its lines, no talk between steps, the orb as app icon, menu bar icon and logo | 11 | Done; the owner picked in plan 13 |
| 13 | `13-owner-picks.md` | The owner's picks: captions for the transcript, a full-bleed app icon, a colour orb in the menu bar, the logo lockup | 12 | Done: reviewed, committed |
| 14 | `14-marks-and-media.md` | Change one drawing at a time by id or name; play music with commands that never toggle | 11, 13 | Done: reviewed, committed |
| 15 | `15-quiet-replies.md` | Commands end with a soft knock instead of words; why music sounds worse while Sosia is awake | 12, 14 | Done: reviewed, committed; music left for later (research §3.5) |
| 16 | `16-see-in-time.md` | Frames from after the step, once the screen settles; several keys per step; turn-based games playable | 06 | Done: reviewed, committed; owner checks a game by hand |
| 17 | `17-steer-and-checklist.md` | Talking mid-task changes course instead of cancelling; a live checklist on the island | 05, 08 | Done: reviewed, committed; owner checks a mid-task change by hand |
| 18 | `18-pace.md` | "Go faster" and "slow down": three paces, changed at once | 16, 17 | Done: reviewed, committed; owner checks pace in 2048 by hand |
| 19 | `19-text-replies.md` | An option to show replies on screen instead of speaking them | 15 | Done: reviewed, committed; owner checks on-screen replies by hand |
| 20 | `20-live-diagrams.md` | Draw a diagram while the user explains, in Excalidraw, draw.io or on the overlay, and change each box on its own | 16, 17 | Done: reviewed, committed; owner checks diagrams by hand |
| 21 | `21-more-whiteboards.md` | Diagrams in tldraw, Miro, Whimsical, FigJam and Freeform, each after a check by hand | 20 | Planned |
| 22 | `22-quiet-island.md` | With replies on screen: only the orb, Mute and Stop, replies in a card under it, questions that wait; no progress lines while a step shows; the orb's colour in Settings | 19 | Done |
| 23 | `23-approval-choices.md` | Settings → Approvals: per kind of step, Always ask, Ask when risky or Just do it; money, installs, System Settings and screen steps always ask | 06 | Done |
| 24 | `24-screen-notes.md` | Notes the model places beside what they are about or in empty space, each with an ×, cleared when stale; the quiet island as the orb over a pill; `doing` on every tool | 22 | Done |
| 25 | `25-sosia-moves-marks.md` | Sosia moves its notes, writing and highlights to new targets and resizes notes, showing a frame as it does; callouts with a line to their control | 24 | Done |
| 26 | `26-guided-steps.md` | Tutorials: Sosia shows a step, waits for the owner's click, checks, and moves the callout on | 25 | Done |
| 27 | `27-note-styles.md` | Note styles on request: any colour, installed font, bold, italic and size for notes, callouts and writing | 24, 25 | Done |
| 28 | `28-screens.md` | The display line in each turn, "use this screen only" held in code, where opened windows go, unplugged screens | 06 | Done |
| 29 | `29-task-icons.md` | Tasks with icons either side of the island, their cards, needs-you, automatic tick and clear | 22, 24 | Done |
| 30 | `30-background-tasks.md` | A session per task, watchers, the hands lock, the idle rule, answers only from the owner's words | 29, 23 | Done |
| 31 | `31-coding-apps.md` | Claude Code, Codex and ChatGPT as tasks; the Claude Code hook with consent | 30 | Done |
| 32 | `32-learning-apps.md` | Quiet web research, visible on request, and app guides; FL Studio as the test | 28, 30 | Done |
| 33 | `33-quicker-turns.md` | The screen in the turn note, no extra round after a silent finish, and timing for each step | 30, 32 | Done |
| 34 | `34-foreground-first.md` | A background task looks without switching apps, and switches only when nobody works in front | 30 | Done |
| 35 | `35-call-by-name.md` | A name the owner chooses; an option to answer only when called by it, which also wakes Sosia by name | 03, 19 | Done |
| 36 | `36-remember-across-sleep.md` | Sleep keeps the conversation for a set time (1 hour by default), so the owner can wake Sosia and say “carry on” | 29, 35 | Done |
| 37 | `37-tasks-through-sleep.md` | Background tasks run on while Sosia sleeps, on a small island with Stop; "Sleep when quiet" with an always-on choice | 30, 36 | Done |
| 38 | `38-task-news.md` | Sosia says when a background task finishes, fails or needs you, and tells the model; a render watched by pictures wakes its task once | 30, 37 | Done |
| 39 | `39-diagrams-hold-together.md` | Diagrams drawn a piece at a time from one call, as Skydive does; a drawing taken away is forgotten, so arrows never start on nothing; `clear` | 20, 21 | Done |
| 40 | `40-ask-dont-refuse.md` | A step that raises a flag asks the owner instead of being refused | 23 | Built |
| 41 | `41-own-shortcuts.md` | Pressing its own shortcut in an app no longer stops Sosia | 01, 06 | Built |
| 42 | `42-models-from-the-account.md` | The model list comes from the owner's account, not from the code | 02, 09 | Built |
| 43 | `43-full-model-list.md` | Every model the plan offers, each with its version | 42 | Built |
| 44 | `44-mute-shortcut.md` | ⌃⌥M mutes and unmutes the microphone | 01 | Built |
| 45 | `45-own-voices.md` | Two voices made for Sosia, built into the app, Deep calm man the standard; "read" said as "reed" or "red" from the sentence | 04 | Done |
| 46 | `46-settings-live-preview.md` | The settings window redone: a live preview beside seven tabs, and voices heard before they are chosen | 10, 45 | Done; owner checks pending |
| 47 | `47-any-model.md` | Sosia stops assuming Claude: each way to reach a model is one connection, and Settings lists them | 42, 46 | Built |
| 48 | `48-chatgpt-plan.md` | ChatGPT on the owner's plan, through OpenAI's own Codex program | 47 | Built |
| 49 | `49-openai-api.md` | OpenAI with an API key: Sosia's tools, web search, fast mode | 47 | Built; not tried with a key |
| 50 | `50-codex-notices.md` | Codex says when it waits or is done, as Claude Code does | 31, 47 | Built |
| 51 | `51-add-a-model.md` | Add any other model by provider or address, one on this Mac included | 49 | Built; not tried with a real provider |
| 52 | `52-codex-conversations.md` | Codex wakes a task only for its own conversation | 50 | Built |
| 53 | `53-saying-words-right.md` | Keys, initials, file names and about 500 words said as a person would | 45 | Built |
| 54 | `54-notes-write-themselves.md` | Notes show from their first word, on a card with a light round it | 24, 27 | Built |
| 55 | `55-research-side-by-side.md` | Several apps researched at once; more wait their turn and start by themselves | 30, 32 | Built |
| 56 | `56-replies-where-theres-room.md` | Replies on screen open as a note where there's room; one bar with the sound wave | 54 | Built |
| 57 | `57-widgets.md` | Cards for weather, rain, currency, world time, tables, charts and steps; a Widgets tab that says what each sends | 54 | Built |
| 58 | `58-directions.md` | Each way to travel with its own map, and what leaves a stop next | 57 | Built |
| 59 | `59-timers-calendar-flights.md` | Timers, lists, the calendar, this Mac and flight status | 57 | Built; flight status not tried with a key |
| 60 | `60-flight-prices.md` | Flight prices, from the owner's own model on the web | 59 | Built |
| 61 | `61-moving-widgets.md` | Cards can be dragged anywhere, on any screen | 57 | Built |
| 62 | `62-trains-and-times.md` | By train means trains, for any day and time | 58 | Built |
| 63 | `63-cards-while-talking.md` | Cards can be moved and closed while anyone talks | 61 | Built |
| 64 | `64-card-scenes.md` | Each card is drawn on a picture of what it is about | 57 | Built |
| 65 | `65-small-faults.md` | Hidden apps stay hidden, steps wait for their own app, and the logs see each model round | 16, 33 | Built |
| 66 | `66-scorecard.md` | 30 real jobs, checked by code, to know whether they get done | 65 | Built; the full run is the owner's |
| 67 | `67-several-steps.md` | A list of steps in one answer, each found by name and checked | 65, 66 | Built |
| 68 | `68-notebook.md` | What the owner asks Sosia to remember, in a file of theirs; "never" lines held in code | 23, 32 | Built |
| 69 | `69-quiet-ways-in.md` | Type to Sosia, or hold a key and speak softly | 03, 19, 44 | Built |
| 70 | `70-done-means-checked.md` | Sosia looks before it says done; what it did, step by step, and a diary if wanted | 17, 66, 67 | Built |
| 71 | `71-routines.md` | A job kept once is done again in seconds | 67, 70 | Built |
| 72 | `72-this.md` | "What does this do?": the pointer and the selection go with the words | 33 | Built |
| 73 | `73-without-clicking.md` | Reminders, calendar, files, your Shortcuts and scripts, without clicking | 23 | Built |
| 74 | `74-connectors.md` | Services used through programs the owner adds (Model Context Protocol) | 73 | Built |
| 75 | `75-standing-orders.md` | "When the export finishes, tell me": a time, or a new file | 59, 68 | Built |
| 76 | `76-behind-your-windows.md` | A background task works in its app while you type in yours | 30, 34 | Built |
| 77 | `77-take-it-back.md` | "Undo that": what can be put back is, on Return, and the rest is said | 70 | Built |
| 78 | `78-a-download-anyone-can-open.md` | A disk image, and Sosia downloads its own speech models | 03, 04, 10 | Built |
| 79 | `79-permissions-in-one-go.md` | Every permission from one button, with one restart; Input Monitoring no longer needed | 06, 10 | Built |
| 80 | `80-look-again-before-sending.md` | A chat that changed while you decided is asked about again, before anything is sent | 06, 23 | Built |
| 81 | `81-tell-me-when-bob-writes.md` | Sosia says when somebody messages you, in any app, and answers while you work in another | 75, 76, 80 | Built |
| 82 | `82-the-home.md` | Lights, speakers and the rest of the home through Home Assistant, and "tell me when" for devices | 74, 75, 77 | Built |
| 83 | `83-only-my-voice.md` | Sosia learns the owner's voice and takes no notice of anyone else's | 03, 35, 69 | Built |
| 84 | `84-cameras.md` | "Show me the front door": a live picture from the home's cameras on a card | 57, 82 | Built |
| 85 | `85-connectors-window.md` | A window of connectors: a logo, a Connect button, a sign-in in the browser. Six services come ready | 74, 82 | Built |
| 86 | `86-clean-folders.md` | The code in five folders: App, Features, Core, Base, DevTools. Nothing changes for the owner | — | Built |
| 87 | `87-agents.md` | "What's Claude working on?", "Claude needs you", and a new project handed to Claude Code | 30, 31 | Built, tried once by the owner |
| 88 | `88-codex-jobs.md` | The same with Codex: jobs handed to it, and its conversations in the list | 48, 87 | Built, to be tried by the owner |
| 89 | `89-past-projects.md` | “Go back to Tide and…”: a project from before, by its name | 87, 88 | Built, to be tried by the owner |
| 90 | `90-owners-repositories.md` | Agents in the owner's own repositories: a new branch, or a commit at their word | 89 | Built, to be tried by the owner |
| 91 | `91-grok-build-jobs.md` | Jobs handed to Grok Build, and its conversations in the list | 87, 88 | Built. A job on the owner's free account made a working app, then reached the day's limit; the rest is to be tried |
| 92 | `92-agent-setup-card.md` | A card that installs a coding agent and signs in to it, then starts the job | 87, 88, 91 | Built, tried once by the owner with Grok Build |
| 93 | `93-what-it-does-now.md` | What a coding agent did last, on its card | 87, 88, 91 | Built, to be tried by the owner |
| 94 | `94-opencode-and-hermes.md` | Jobs handed to OpenCode and to Hermes, and OpenCode's conversations in the list | 87, 88, 91, 92 | Built, to be tried by the owner |
| 95 | `95-help-about-itself.md` | A handbook Sosia looks itself up in, and opening the right place with a ring round it | 46, 57, 85 | Built, tried by the owner |
| 96 | `96-what-can-you-do.md` | The "What can you do?" card, and a gentle start for somebody new | 95 | Built, tried by the owner; somebody new still to try it |
| 97 | `97-drawing-curves.md` | Pictures with real curves: in Excalidraw, draw.io, another app's pencil, or on the screen | 11, 14, 20, 39 | Built, tried by the owner |
| 98 | `98-pictures-in-pieces.md` | A picture is drawn while the rest of it is being written | 97 | Built, tried by the owner |
| 99 | `99-explaining-as-it-draws.md` | It talks through how something works, and draws each piece as it is explained | 12, 20, 97, 98 | Built, tried by the owner |
| 100 | `100-lighter-and-quicker.md` | Less memory, fewer tokens and shorter waits, each measured before and after (0.1.5) | 33, 98, 99 | Stages A, B and C built; D built and scored; E built and tried; reviewed |
| 101 | `101-show-in-recordings.md` | A switch that shows Sosia in screen recordings and screen sharing (0.1.5) | 06, 95 | Built, to be tried by the owner |
| 102 | `102-what-is-it-working-on.md` | "What's it working on?" answered from the agent's own notes, by asking it on the side, and from the project | 87, 90, 93 | Built, to be tried by the owner |
| 103 | `103-pass-it-on.md` | "Tell Claude that" sends what was agreed, shown first for one press | 30, 87 | Built, to be tried by the owner |
| 104 | `104-jobs-side-by-side.md` | More than one job handed over at once, each on its own card; Esc twice asks before it ends them | 87, 90 | Built and reviewed, to be tried by the owner |
| 105 | `105-in-other-words.md` | Say what feels wrong; it finds the proper term, shows both, and sends it for one press | 103 | Built, 28 December. 40 of 40 phrases right. The test with an agent waits for a yes |
| 106 | `106-review-together.md` | "Review this with me": it notes each thing you say about a site, deck or app, with a picture and its place | 105 | Built, 28 December, to be tried by the owner |
| 107 | `107-send-the-review.md` | The list and its pictures go to a coding agent, then before and after for each item | 104, 106 | Built, 28 December, to be tried by the owner |
| 108 | `108-review-a-game.md` | The same for games, with the last 30 seconds kept in memory | 106, 107 | Built, 28 December. Offroad World over the full screen still to be measured, and tried by the owner |
| 109 | `109-leave-no-tabs.md` | A page Sosia opened only to look something up closes once it has answered; never one of yours | — | Built, 28 December, to be tried by the owner |
| 110 | `110-sosia-fixes-the-list.md` | "You fix it" with the finished list on the screen: the list steps aside and Sosia makes the changes itself | 106, 107 | Built, tried by the owner, 30 December |
| 111 | `111-present.md` | Sosia presents a deck or a live product aloud, from a script you approved, and can touch nothing else | 28, 35, 67, 99, 101, 106 | Built, partly tried by the owner, 30 December |
| 112 | `112-several-products.md` | Slides and several products in one presentation, each in its own tab, and an ending that stays for questions | 109, 111 | Built, tried by the owner, 30 December |
| 113 | `113-drawing-for-a-question.md` | A diagram drawn on the presentation's own board, for a question on how something works | 20, 111 | Built, tried by the owner, 30 December |
| 114 | `114-news.md` | The top headlines on a card, from the Financial Times, the BBC and others; nothing stored, and nothing of them to the model | 57, 85, 115 | Built; owner checks pending |
| 115 | `115-bigger-cards.md` | Cards at any size, by asking or in Settings, and up to 20 notes | 24, 57, 61, 84 | Built; owner checks pending |
| 116 | `116-a-scan-before-release.md` | Known weaknesses and secrets looked for before each release, with Trivy | 78 | Built |
| 117 | `117-a-shorter-menu.md` | The menu-bar menu cut from eight lines to four | 95, 96 | Done |
| 118 | `118-why-it-stops-at-your-turn.md` | Sosia stops waiting when it needn't, and says what for when it must | 26, 56 | Part 1 and carrying on after a pause built; the last item waits for the owner |
| 119 | `119-watching-together.md` | A note that checks a video as it plays, and rewrites itself | 32, 111 | Built and reviewed. To try with the owner |
| 120 | `120-words-said-wrongly.md` | "Taller" and 194 other entries for words said wrongly, most as the first word of a sentence | 45, 53 | Built; to be heard by the owner |
| 121 | `121-quicker-looks.md` | Less waiting after each step to see what it did, with pictures as good as before | 16, 20, 65, 100 | Built; to be tried by the owner |
| 122 | `122-labels-that-line-up.md` | Labels that sit where they belong in every drawing, and diagrams that grow quicker | 20, 39, 97, 100 | Built; owner checks pending, two quicker ways off until tried |
| 123 | `123-shorter-prompt.md` | A shorter standing prompt, with what is seldom used told when it is needed; replies a little sooner | 100, 119 | Step 1 built, and scored: no worse than the long one. To try in real use |
| 124 | `124-installing-from-settings.md` | Claude Code and Codex installed and signed in to from Settings, at a click | 47, 78, 92 | Built and reviewed. To try without Claude Code |

The prototype counts as working once plan 06 is done: talk, see, act and confirm. Plans 07 and 08 make it look
and feel right.

**Later, not yet planned:**
- What would take Sosia past Skydive: ten ideas in order. The small faults it found are plan 65
  (`docs/research/next-level.md`).
- Onboarding polish, beyond plan 10's first-run welcome. (Launch at login came with plan 10.)
- Music that sounds right while Sosia is awake (plan 15, `quiet-replies.md` §3.5).
- Developer ID signing, so macOS doesn't block the first opening (plan 78 does without).
- Updates by itself.

**Changes outside the plans:**

| Date | Change | Noted in |
|---|---|---|
| 2026-12-20 | `fetch-onnxruntime.sh` writes the xcframework itself instead of calling `xcodebuild`, so a Mac with only the Command Line Tools can set up | `03-listening.md` |
| 2026-12-20 | The compiled app icon is committed (`scripts/compile-icon.sh`), so a build without Xcode keeps the orb icon | `12-transcript-voice-icon.md` |
| 2026-12-20 | The README brought up to date with plans 14 to 38 | — |
| 2026-12-24 | The README brought up to date with plans 57 to 64 | — |
| 2026-12-24 | The README, Settings → This Mac and the welcome say Sosia is in beta | — |
| 2026-12-27 | The README rewritten for somebody new: installing first, what it does in short groups, and what really asks and what doesn't | — |

## Decisions taken while planning (2026-12-17)

- **One Swift package** with `Sources/<Module>` targets and no Xcode project. A script assembles and signs
  `Sosia.app` (`docs/research/app-shell.md`).
- **Signing.** Use the identity named "Sosia Development" when it exists, and ad-hoc signing until then.
  The owner created it on 18 December 2026. macOS reads it as untrusted, which is normal for a self-signed
  certificate, so `build-app.sh` lists identities without `-v`. Permissions key on the certificate's hash.
- **The tool channel.** Claude Code's in-process `sdk` MCP server comes first (`claude-code-brain.md` §3.4 (b)).
  Plan 02's live gate decides: if `tools/call` fails on that route, use the stdio shim and Unix socket
  (option (a)).
- **Fixtures that name things from Spark's domain** stay out of the repo. `scripts/fetch-fixtures.sh` copies
  them from the local Spark folder into a git-ignored path, and the tests that need them skip when they are
  absent. Ported vocabulary tests use neutral words with the same rule coverage.
- **Text-to-speech.** Plan 04 starts with Apple's on-device voice behind a `TextToSpeech` protocol, so the talk
  loop works early. Phonon follows once the speaking research says how to run it on the Mac.
- **No Xcode needed (2026-12-20).** Building and running Sosia needs only the Command Line Tools with Swift 6.4.
  Only recompiling the app icon needs Xcode.
- **Recogniser.** Parakeet first, for parity with Spark. Apple's SpeechAnalyzer is benchmarked in plan 03 but
  is not a drop-in (`listening.md` §4).
