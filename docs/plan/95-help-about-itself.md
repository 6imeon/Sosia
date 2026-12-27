# Plan 95: the handbook, and "where is it?"

Sosia can't answer questions about itself today: its model isn't told what Sosia has, where its settings are or what is on. And
Sosia can't see its own windows. This plan gives it a handbook to look things up in, and a way to open the right place and point.
The research is in `docs/research/help-about-itself.md`. The "What can you do?" card and the first days are plan 96.

## What it does

| The owner says | Sosia does |
|---|---|
| "Where do I turn on flight prices?" | Says where, and that it is off. Opens the place if they want it |
| "Show me" | Opens Settings at Widgets, brings the row into view and puts a ring of light round it for some seconds. They click |
| "How do I make you stop talking?" | Says how |
| "Which model are you on?", "What version is this?" | Says it, from how things are now |
| "Can you book me a taxi through Uber?" | Not in the handbook: it says so, and may offer to try it in the app or on the site |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Who changes a setting | The owner, with a click. Sosia opens the place and points | The owner's choice, 26 December 2026. Its own controls stay theirs (SPEC §11). What already changes by voice (voice, pace, name, replies, captions, screens) still does |
| Where the knowledge is | A handbook in the app, looked up by a tool, `help` | True for this version, works offline, and costs nothing until asked |
| How things are now | Read as the question comes | Written down, it would go stale |
| What goes to the model | At most four entries, each with whether it is on | No keys, addresses, names of the owner's things, or file contents. A model the owner added is told by its own name, but not by its address |
| How entries are found | By their words, on the Mac: rare words count for more, and the title for most | No model and no download. The model can ask again in other words |
| The ring | Drawn by Sosia in its own window | It leaves itself out of what it sees, so it can't point there from outside |
| A place that isn't there now, such as Fast mode on a model without it | The tab opens; Sosia is told that there may be nothing to ring | Rare, and honest |
| Keeping it up | Tests fail when a settings tab, a row, a widget, a service, a coding agent or a tool has no entry | Otherwise it is forgotten |
| Dependencies | None | |

## Checklist

- [x] `Features/Help`: `HelpTopic`, `HelpEntry`, `Handbook` (entries, and finding them), `HelpPlace`
- [x] `SettingsPlace` goes to `Features/Shared`, so that an entry can name a tab
- [x] How each thing is now (`HelpNow`), from the settings, the permissions, the shortcuts and the model
- [x] The tool `help`: look up, the overview with no words, and show. Show waits for the turn, and does nothing after Stop
- [x] The rule for the model in `system.md`: look it up; not there, say so; never guess at a setting's name
- [x] Settings opens at a tab and a row, brings it into view and puts the ring round it. Still with Reduce Motion
- [x] Tests: 60 questions in plain and clumsy words, the right entry in the first three for at least 55.
  68 were written, and all are found. As I wrote both, 120 more came from somebody who hadn't seen the handbook: 105 were found in the
  first four. With some of their words added it is 116, but those are no longer blind
- [x] Tests: every tab, row, widget, service, agent and tool has an entry
- [x] Tests: the tool itself, and that no key or address is in what it gives
- [x] SPEC, README, CHANGELOG and the roadmap
- [x] Review with `sosia-code-review`, and its fixes
- [x] Tried by the owner: "Where do I turn on flight prices?", then "show me". It works, but Settings could open behind the app in use
- [x] Sosia's windows come to the front when it opens them (`Features/Shared/ComeForward.swift`). macOS ignores `activate()` from an
  app that isn't in use, so the window is put in front without it, and Launch Services then gives it the keyboard. The Connectors
  window had the same fault. Tried in a small app that had been in the background for five seconds: the old way left its window second,
  without the keyboard; the new one put it first, with it
- [ ] The windows coming to the front, tried by the owner

## Code review — 2026-12-27, against 7f4b376

### Fixes
- [x] [Correctness] "Show me" took the front while a task might be typing or asking — it waits its turn for the hands, as connectors do
- [x] [Correctness] An added model's address could go to the model — it is told as "a connection the user added"
- [x] [Correctness] Pace, screens, replies and the model were the settings, not what holds now — read live; a model changed while awake says "from the next wake"
- [x] [Correctness] Shortcuts that didn't register were still offered — each says so
- [x] [Correctness] A home or service switched off was called "not connected" — told apart
- [x] [Correctness] "[fares, off]" could be copied whole into show — now "[fares] (off)"
- [x] [Correctness] "type" didn't find "typing" — the ending goes from short words too
- [x] [Correctness] The new rule in `system.md` clashed with "do the job another way" — it holds only when there is no other way
- [x] [Correctness] A note could be placed by a map from before the window opened; Stop could come just before it opened — both put right
- [x] [Correctness] Every guide was read only to be counted — now their names are counted
- [x] [Spec] Wrong or misleading entries: "Go to sleep", what "stop" stops, what asks first, sending messages, whose plan pays, Calendar, My location, the microphone asleep, what goes to the model, Input Monitoring, which agents say that they wait — each put right against the code
- [x] [Spec] Learning the voice, starting at login, and being told of messages had no true state — they have
- [x] [Spec] The notebook, routines and standing orders turn on by asking — their state says so
- [x] [Spec] Getting Sosia ready had no entry — it has, and what is left is among the problems
- [x] [Spec] Only one row of an entry could be ringed — the others are named to the model, and `show` takes a row
- [x] [Standards] Groups and widget kinds were matched by hand in several places — `HelpTopic.group` and `HelpTopic.widget`

### Not fixing
- `helpFacts` stays in the app delegate, which holds the shortcuts, the windows and the talk it asks — moving it would only pass them all on
- The version is read from the bundle in four places — older than this plan, and one line each
- Two coding apps' small hook files are read on the main thread at each question — Settings does the same whenever it opens
- An owner's Shortcut or app named just like a row would get a ring too — very rare, and harmless
