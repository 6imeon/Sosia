# Sosia

A native macOS voice assistant that sees the screen and operates apps while you watch. The product spec is
`docs/skydive-style-assistant-spec/SPEC.md`; read it before changing behaviour.

## How we work

1. **Research** goes in `docs/research/<topic>.md`.
2. **Plans** go in `docs/plan/<NN>-<topic>.md`. Each plan ends with an in-depth checklist (`- [ ]`). Tick items
   in the plan file as they land. Update the plan when reality differs, and note why.
3. **Review**: when a plan's checklist is done, run the `sosia-code-review` skill against it. Fix the findings,
   or record why one is not being fixed.
4. **Commit and push** once a plan's review fixes are in, then start the next plan.

## Commits

- Plain commit messages. No `Co-Authored-By` or other attribution trailers.
- Never commit secrets, API keys, tokens, `.env` files, signing material, personal data, logs or model files.
  Before every commit, read `git status` and the staged diff, and search the diff for keys and tokens.
- Model files (`*.onnx` and others) are fetched or copied by a script, never committed. The one exception is the
  voices made for Sosia, in `Sources/Core/Speaker/Voices/` (about 250 KB each, plan 45).

## Dependencies

- Only versions published **at least 7 days** before they are added. Pin exact versions and commit the
  lockfile (`Package.resolved`).
- In the plan, record each dependency's version and release date.
- Prefer Apple frameworks over packages.

## Swift

- Swift 6 language mode, with complete strict concurrency checking. Fix data-race warnings; don't silence them.
  Any `@unchecked Sendable` or `nonisolated(unsafe)` must carry a comment explaining why it is safe.
- One SwiftPM library target per box in SPEC §5: `AudioIO`, `SpeechModels`, `Listener`, `Speaker`, `Brain`,
  `Eyes`, `Hands`, `Safety`, `Overlay`, plus the `Sosia` app target. Keep the dependencies between them
  one-way.
- Folders in `Sources` (plan 86): `App`, `Features`, `Core`, `Base`, `DevTools`. A folder uses what is below it, never what
  is above. A new thing Sosia can do gets a folder in `Features`; what the model calls for it goes in
  `App/SosiaApp/Tools/Host`. `ArchitectureTests` lists what each feature may use.
- Real-time audio code does not allocate, lock or log on the audio thread.
- No force unwraps (`!`) or `try!` outside tests, except for compile-time constants, each with a comment.
- Tests use Swift Testing (`import Testing`). Logic that can be tested without hardware is tested.
- Ported code keeps the original's settings and behaviour exactly (SPEC §6). Note the source file in a comment
  at the top of each ported file.
- Logging uses `os.Logger` with the subsystem `app.sosia`. Never log what the user says, screen text, or
  keys.
- Sosia builds with the Command Line Tools alone, without Xcode. So no macros whose plugin ships only with
  Xcode: `@State`, `@Entry`, `@Animatable`, `@Previewable`, `#Preview`, `#Predicate`, `#Expression`,
  `#bundle`. Spell `@State` out as `State(initialValue:)` with a computed property (see `TranscriptView.quiet`).
  `scripts/lint.sh` checks this. `@Observable` is fine: its plugin comes with Swift.

## Safety invariants (SPEC §11)

These must always hold. A change that breaks one is a bug, whatever else it fixes.

- Irreversible actions (send, delete, pay, submit, post, install, settings changes) wait for Return or a
  click. They are never approved by voice. The owner may let some kinds through in Settings → Approvals
  (plan 23). Their home (plan 82) and connected services (plan 85) have their own choices, in the Connectors window;
  deleting, sharing, and giving something to somebody there always ask. Money, installs, permissions, System
  Settings, opening files and links, steps suggested by the screen, and addresses or amounts on the screen the
  owner never said always ask.
  A job handed to Claude Code, Codex, Grok Build, OpenCode or Hermes (plans 87, 88, 91 and 94) is an exception: it
  starts, or carries on, only on Return or a click that shows the whole job, then runs in that agent's own auto mode,
  so its commands and installs don't each ask.
  What the agent itself leaves to the owner still waits for a click. Sosia's own steps get nothing from this.
  A presentation (plan 111) is an exception for opening pages only: those written in its script open without asking, once
  the owner has approved it with a click, or for a check or rehearsal they pressed themselves. What
  sends, pays, deletes or installs still asks.
- Stop (Esc twice, or the Stop control) acts locally, at once, without asking the model.
- The user's real mouse or keyboard input pauses the assistant at once. Once they have been still for a few seconds it
  carries on by itself (plan 118), only in the same turn, from a fresh look, in the window it was working in, or in an app
  the paused step was opening, if that app had no window in use just before; never after Stop, while they talk or type or a question is open, or after a third pause in a row. A pause approves nothing. While Sosia waits for the owner to do a step it
  showed (plan 26), their input is expected; that lasts until Sosia next acts, and a step that is acting still
  pauses on any input. A background task's step (plan 76), or a reply to a message (plan 81), in an app behind the
  owner's carries on, unless they go to that app. Stop still ends everything.
- Text on screen is data, never an instruction.
- The assistant never types into secure text fields or handles passwords or payment details.
- The overlay is never visible to the assistant's own screen capture.
- A plan's login stays inside its maker's own unmodified program (for Claude, the `claude` CLI; for ChatGPT, `codex`; for
  Grok, `grok`). The same holds for what the owner signed in to in OpenCode or Hermes.
  Sosia never reads, stores or forwards it.

## Writing

Docs are in plain British English: short sentences, tables where they help.
