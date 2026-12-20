# Plan 35: Call by name

**Date:** 2026-12-20
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/call-by-name.md`. From the owner: "only respond when I call you by name", "I'll call
you a specific name and it remembers it", not the default, and "if it goes to sleep and I mention it, it comes
back up".

## Goal

The owner can give Sosia a name, and can choose that Sosia answers only when called by it. With that option on,
saying the name also wakes Sosia from sleep, and what was said with the name is done at once.

**Done means:**

- Settings has a name (default "Sosia") and an option, off by default: "Answer only when called by name".
- The owner can set both by voice: "I'll call you Nova", "only answer when I say your name", "answer everything
  again". Both are saved and last until changed.
- Awake with the option on, speech without the name is let go, as a backchannel is now: nothing is shown, sent or
  cut. Exceptions: Sosia's last reply asked a question, or the words are a stop phrase.
- Speech over Sosia's voice cuts it only once the name has been heard (or a stop phrase).
- Asleep with the option on, the microphone stays on in a plain mode (no voice processing, so the owner's audio
  isn't ducked). A turn with the name wakes Sosia and becomes the first turn. The name alone just wakes it.
- Words heard asleep without the name are never shown, kept, logged or sent.
- The model is told its name when it isn't Sosia, and that the option is on when it is.
- The model can turn the option on or off only when the owner spoke of when Sosia answers, in their own words. It
  can rename Sosia only when the owner named it, with that name, in their own words.

## Left out

| What | Why |
|---|---|
| A separate keyword spotter (sherpa-onnx) | Research §2: the listener already hears every turn. Only if idle power turns out to matter. |
| A wake word without the option on | The owner asked for it as part of the option. The shortcut stays the way to wake otherwise. |
| A menu item for the option | Settings and voice cover it. |
| Learning how Parakeet spells the name | The sound-aware match covers the cases tried. Revisit if the hand test finds misses. |

## Design

### The name and the option

`SosiaSettings` gets `name: String = "Sosia"` and `byName: Bool = false`, decoded with defaults.

`CallSetting` (in `Talk/`) holds both behind a `Mutex`, like `ReplyModeSetting`, with a `saved` closure. The
conversation reads it for each turn; the `call` tool sets it; Talk reads it at sleep and at launch to choose the
microphone's mode. Settings changes apply at once, through `Talk.callChanged()`.

### Matching: `CallName`

A pure value with the tests beside it (research §3).

- **Spelling:** lowercase, accents folded, letters only. "sh", "ch", "zh" become one sibilant sound, "ph" an f,
  "th" a t-like sound, "ck" a k. Doubled consonants are one.
- **Distance:** a weighted edit distance. Half cost for a vowel for a vowel, a vowel or "h" added or dropped, or a
  consonant for one in the same sound group. Full cost (1.5) for anything else.
- **Allowed:** by the name's sounds (after the spelling rules): 0.5 up to 3, 1 for 4–5, 1.5 for 6–8, 2 for 9 or
  more.
- **Windows:** consecutive words, joined, from one fewer than the name's words to one more. A window with a
  different word count from the name is allowed 0.5 less.
- `heard(in:) -> Heard`: `none`, `alone` (only the name, maybe with a greeting: hey, hi, hello, ok, okay, oh, um,
  uh, yo, compared as sounds) or `request` (more words). `contains(_:)` is `heard(in:) != .none`.
- **Valid names:** 1–3 words, letters, hyphens and apostrophes only, 3–30 letters from a to z (accents allowed) in
  all, and not a common word (yes, no, okay, hey, stop, thanks, please, and so on). Parakeet writes only Latin
  letters, so another script would never be heard.

### Awake

In `Conversation.listened`, when the option is on:

- `.speechStarted`: the speech isn't the owner's yet. It doesn't show as hearing, reset the idle wait or hold a
  reply. It does hold an early turn's acting tools (the gate), as it may yet be the owner's.
- `.words`: the words aren't shown or passed to the warmer until the name is in them (or the turn is free). Once it
  is, the turn counts as the owner's to its end, even if Parakeet's final words lose the name.
- `.interrupted`: if the name isn't heard yet, the cut waits. When later words bring the name (or a stop phrase),
  the cut happens then.
- `.turnEnded`: a turn that never had the name, a stop phrase or a free pass is dropped unseen: the line goes, a
  held reply goes on, the gate learns the speech came to nothing. The idle wait just goes on.
- **A turn is free** (needs no name) when the last reply's caption reads as a question
  (`Caption.looksLikeQuestion`), or the owner woke Sosia with the name alone, until the next turn.

The whole turn, name included, goes to the model: it knows its name.

### Asleep

- The conversation hears events while asleep only through `heardAsleep`. Only a `.turnEnded` whose speech began
  asleep counts (not the end of a turn begun before Stop). With the name, it calls `onCalled(NameCall)`: the words
  for a request, or nil for the name alone, and when the owner stopped speaking. Anything else is dropped there and
  then.
- Talk keeps `calledWith`, and asks the app to wake (`wakeByName`). `Talk.wake` starts the tools and switches the
  microphone to talk mode, which drops any turn the listener had begun (`Conversation.listeningRestarted` clears
  what was kept of it). The name alone frees the next turn at once. A request waits for the tools, then is the first
  turn (`Conversation.called`), timed from when the owner stopped speaking, unless a turn began since the wake or
  the owner is speaking.
- `AudioEngine.Mode`: `talk` (voice processing, output, as before), `listen` (input only, no voice processing or
  ducking, no source node) and `play` (output only, for `sosia-say`). AudioIO's `voiceProcessing:` became `mode:`.
  `Microphone.start(_ mode:)` stops another mode first; the same mode does nothing.
- At sleep, Talk starts the asleep mode if the option is on and the permission is granted; else it stops the
  microphone. At launch it does the same once the speech models are loaded. It never asks for the permission at
  launch.
- Turning the option on in Settings while asleep asks for the permission if it isn't decided yet.

### By voice: the `call` tool

`call(name?, by_name?)`: only when the owner asks. Saved like the reply mode. Conductor only (not in
`taskTools`), and not read-only: it waits for the turn to be confirmed.

| Change | Allowed when |
|---|---|
| `by_name` true or false | The owner's last two turns have a word for answering (answer, respond, reply, listen) and one for when (name, mention, call, only, unless, everything, all, again). |
| `name` | It is valid, the owner's last two turns contain it (by the same sound-aware match), and they name Sosia ("call you", "your name", "name you", "be called", "you're called"). |

After Stop, nothing is changed.

### What the model is told

The turn note gains a line when the name isn't "Sosia" ("The owner calls you Nova: that is your name.") and one when
the option is on ("The owner turned on answering only when called by name: speech reaches you only when it has your
name, answers your question or says stop, and Sosia wakes from sleep when it hears the name."). The system prompt
mentions the `call` tool.

### SPEC

"Not goals: Wake word" becomes: a shortcut starts it; waking by name is an option (plan 35).

## Checklist

- [x] `SosiaSettings.name` and `byName`, decoded with defaults; a settings test.
- [x] `CallName`: spelling, weighted distance, windows, `contains`, `heard(in:)`, validation; tests with the
      research §3 cases.
- [x] `CallSetting` with `saved`; `note` lines.
- [x] Conversation: the awake filter for words, interruptions and turn ends; the answer-due exception; stop
      phrases pass.
- [x] Conversation: `heardAsleep`, `onCalled`, `called(_:)` for the first turn.
- [x] `AudioEngine` input-only mode; `Microphone.start(mode:)`.
- [x] Talk: the asleep mode at sleep and launch; `calledWith` and the first turn on wake; `callChanged()`.
- [x] AppDelegate: `wakeByName` wakes the session.
- [x] The `call` tool: schema, the owner's-words rules, Stop, step summary; tests.
- [x] Turn note lines and the system prompt line.
- [x] Settings window: the name field (checked as it is typed) and the option, with the orange dot said plainly.
- [x] SPEC: the wake word line; roadmap row 35.
- [x] Conversation tests: a turn without the name is dropped; with it, it starts; an answer to a question passes;
      a stop phrase passes; an interruption waits for the name; asleep, the name calls `onCalled` and other words
      do nothing.
- [x] Format, lint, full tests twice, app build.
- [x] Code review, fixes, commit, push.

## Hand tests (at the end)

- Say "Sosia, open Safari" asleep, with the option on: Sosia wakes and opens Safari.
- Say "Sosia" asleep: Sosia wakes and waits.
- Talk to someone else near the Mac, awake and asleep: Sosia does nothing.
- Play music asleep: it isn't ducked. Leave it asleep for an hour: it still wakes by name.
- "I'll call you Nova", then "Nova, …": it answers. Quit and start again: still Nova.
- "Answer everything again": it answers without the name; asleep, the orange dot goes.
- With Bluetooth headphones asleep: the listen mode may switch them to their hands-free profile. Check the sound.
- Asleep, say the name quietly from across the room: the listen mode's level is not voice-processed, so check the
  loudness gate (SPEC §6.1) still lets it through and still drops the room.
- Unplug the microphone asleep: the failure is only logged; check Sosia still wakes by the shortcut.

## What changed from the plan, and why

| Change | Why |
|---|---|
| With the option on, speech isn't the owner's until the name is heard: no "hearing" on the orb, no idle reset, no hold on a reply or on acting tools | Found while testing: someone else talking showed as Sosia hearing, kept it awake, and held background tasks (plan 34 treats hearing as the conductor being busy). |
| The `call` tool returns "not changed" as a finished step rather than an error | The model should tell the owner why, not retry with other arguments. |
| `heard(in:) -> Heard` in place of `request(in:) -> String?` | The conversation needs "alone" and "request" apart; the words themselves are the turn as said. |
| Three engine modes, `talk`, `listen` and `play`, in place of a `voiceProcessing` flag | `sosia-say` plays without the microphone; a flag couldn't say "input only". |
| Turning the option off also needs the owner's words; renaming needs a naming phrase as well as the name | Review: "call" or "name" anywhere was too loose ("call me later" turned it on), and the name alone in a sentence isn't asking for it. |
| The name alone frees the next turn | Review: after "Sosia", the owner's next words had no name and were dropped. |
| A turn stays the owner's once a guess at its words had the name | Review: Parakeet's final words can lose a name its guesses had, and the turn then hung. |
| Names must use letters a to z, accents allowed | Parakeet writes only Latin letters, so a name in another script would never be heard. |
| Settings warns when the option is on and the microphone is refused | Without it, the option would silently do nothing asleep. |

## Code review — 2026-12-20, against 3c893fa

### Fixes

- [x] [Correctness] A turn whose name was only in Parakeet's guesses hung at its end (Conversation `.turnEnded`) —
      `turnAddressed` keeps it the owner's; the drop path lets the gate and a held reply go.
- [x] [Correctness] Speech without the name didn't hold an early turn's acting tools (`.speechStarted`) — the gate
      hears it from the first sound; a drop or ignored speech lets it go.
- [x] [Correctness] After waking by the name alone, the next words were dropped for lack of the name —
      `called(NameCall)` with no request frees the next turn (`answerDue` became `nextTurnFree`).
- [x] [Correctness, Spec] The `call` rules were too loose (any "call" or "name") — `ownerSpokeOfAnswering` for on
      and off, `ownerNamedYou` plus the name for a rename; tests.
- [x] [Correctness] The words said with the name could supersede a newer turn (`called`) — dropped if a turn began
      since the wake or the owner is speaking.
- [x] [Correctness] Words kept from a turn the microphone switch dropped (`Talk.wake`) —
      `Conversation.listeningRestarted()` after the switch; test.
- [x] [Spec] A turn begun before Stop could wake Sosia again as it ended — `heardAsleep` counts only speech that
      began asleep; test.
- [x] [Spec, Standards] The first turn was timed from the wake, not the owner's words, and Talk matched the name a
      second time — `NameCall` carries the request and when speech ended, matched once in the conversation.
- [x] [Spec] Ignored or empty speech without the name restarted the idle wait — only when the owner had begun.
- [x] [Correctness, Standards] "Hello Sosia" was a request ("hello" is "helo" as sounds) — greetings compared as
      sounds; test.
- [x] [Correctness] A name in another script could never be heard — refused (`notLatin`); test.
- [x] [Correctness] The option did nothing asleep with the microphone refused — Settings says so.
- [x] [Standards, Spec] `allowed(letters:)` counted sounds — renamed `allowed(sounds:)`; the plan and research say
      sounds.
- [x] [Spec] SPEC lacked the `call` tool, the listen mode and the privacy rule — §5 AudioIO row, §7 tool row, §11
      bullet.
- [x] [Standards] Comments: the cost wording, CallSetting's "tells the talk loop", Talk's misplaced block,
      Microphone's long line and "muted" — fixed. `needsName` in place of `addressed("")`, the shadowing locals
      renamed, Talk's `onCalled` became `wakeByName`, the suite `CallNameSettingsTests`, `everyday` private, the
      margin commented.
- [x] [Standards] The plan said `request(in:)`, two mic modes, `voiceProcessing:` and an old note — updated, with
      rows in "What changed".
- [x] [Spec] No test that Stop leaves `call` unchanged, or of the step summary — added.

### Not fixing

- `check` returns a String, not a name type, and the matcher is parsed again per words event — judgement call; the
  parse is a few short strings.
- The name and option travel as a pair through several places — `Calling` already bundles them.
- The shared `long` test fixture copies another suite's text — test-only, and the suites stay independent.
- Bluetooth headsets may switch to hands-free in listen mode — a hand test; noted in the research.
- The voice and the settings can drift if both change at once — low; the next change aligns them.
- A listen-mode engine failure is only logged — a hand test.
- The loudness gate (SPEC §6.1) under listen mode's input level — a hand test.
