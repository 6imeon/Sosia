# Plan 86: folders that say what is where

**Date:** 2026-12-25
**Goal:** Somebody new opens the repo and finds what they want by the folder names. Sosia behaves exactly as before.
**Based on:** `docs/research/architecture.md`, and the owner's sketch.
**State:** built, 25 December. `main` as it was before is kept in the branch `main-before-clean-folders`.

## Design

| Decision | Choice | Why |
|---|---|---|
| Layout | `App`, `Features`, `Core`, `Base`, `DevTools` | The owner's sketch |
| The rule | A folder uses what is below it, never what is above | Without it the folders are only labels |
| Modules | `Core` and `Base` stay libraries. `App/SosiaApp` and `Features` stay one target | It builds today without touching a Swift file. Modules can come later |
| Who keeps the rule | The compiler for `Core` and `Base`; a test for `Features`, with a list of exceptions that only gets shorter | |
| Behaviour | None changes. No wording, setting, prompt or tool | Any difference is a bug |
| Commits | Moves apart from edits to the moved files. Each step builds and passes the tests on its own | History stays readable, and one step can be undone alone |
| Where | A branch, `clean-folders` | `main` stays as it is until the owner is happy |

Each step can be the last one. After step 1 the repo looks like the sketch.

## Checklist

### Step 1: move the folders
- [x] The moves, and paths in `Package.swift`, `ConnectionTests`, `.gitignore`, `check-staged.sh`, `fetch-models.sh`,
      `bench.py`, `bench2.py`, `bench_fares.py`. Not `bench_notes.py`: it reads an old commit
- [x] The `Widgets` library renamed `WidgetFacts`, in a commit of its own (36 files import it)
- [x] `SosiaAppTests` in folders named after the ones they test; mend the path in `ConnectionTests`
- [x] A map of the folders in the README, one line each; SPEC §5; the paths and the rule in `CLAUDE.md`
- [x] Checks: a clean build, all 12 test groups, lint, the models' check, a package with the same files as before

### Step 2: point the arrows one way
- [x] `Features/Shared` and `Features/Routines`, and the file moves in the research, §7
- [x] A test that fails when a feature names something from `App`, with today's exceptions listed
- [x] The eight names cut, and the list of exceptions empty. In one commit: they were smaller than thought

### Step 3: take the big files apart
- [x] `SosiaToolHost` (4,140 lines) in one file for each group of tools: looking, acting, drawing, tasks, chats, approvals
- [x] `Overlay` (1,621): marks and notes, and the asking row, in files of their own. `Talk` (1,096): its brains
- [x] `Conversation` (1,764) and `SettingsModel` (1,044) left whole, see below
- [x] The safety checks move whole. Review reads those line by line

### Then
- [x] Review, and its fixes
- [x] A trial package; the owner used it and all seemed to work, so it went to `main` the same day

## What turned out differently

| Planned | Done | Why |
|---|---|---|
| Split `Conversation` | Left whole | It is one actor with some 100 private values that change together. Two files would open 118 of them to the whole app |
| Split `SettingsModel` | Left whole | Its pages share their stored values, which have to stay in one file. Moving 270 lines would open 25 names, and let other files set what only the model sets now |
| `TaskPlan` split for `Shared` | Moved whole to `Shared` | The step list and the words for a tool's failure both need it |
| Tools' files beside the others | `Tools/Host` holds `SosiaToolHost` and all it does, `Tools` the rest | 41 files in one folder is what this plan is against |
| `TalkWords` hands its words to `WidgetHost` | The one sentence moved into `WidgetHost` | Nothing else used it |
| Nothing about the repo's root | `tools/sim` is now `scripts/sim` | The owner's question: it was the only thing in `tools` |
| `private` kept | Opened where another file needs it, and nowhere else: the compiler was asked for each name | A part of a type in another file can't see `private` |

**The check that nothing changed:** every line of `Sources` on `main` was compared with every line here, leaving out order,
imports, comments and `private`. What differs is the eight cuts, the names they gave new homes, and no safety rule.

## Risks

| Risk | Step | How big |
|---|---|---|
| A path missed in a script | 1 | Small: they are listed, and the trial ran them |
| Another clone lacks the speech models | 1 | Small: `fetch-models.sh` |
| A cut changes behaviour | 2 | Medium: small edits to working code, each tested |
| A safety check lost while splitting | 3 | The one to watch. Moves only, no rewriting in the same commit |

## Not in this plan

Each feature as its own module (research, §8). New features. Tidying code that merely looks old.

## Code review — 2026-12-25, against `main`

No change in behaviour and no weaker safety rule was found.

### Fixes
- [x] [Correctness, Spec] The new test blanked whole texts, so a link inside `"\( )"` got by: three of those cut were of that
      kind. It reads the code inside them now. Tried by putting one back: it fails
- [x] [Correctness] A file loose in `Features` wasn't looked at: it fails the test now. `public` types count too
- [x] [Standards, Spec] The tool halves of `Doors` and `Undo` are in `Tools/Host` as well
- [x] [Standards, Spec] The tests of `Shared` files are in `Shared`
- [x] [Standards] `settle`, `logAfter`, `liveFrame`, `isDeclined`, `terminalTools` and `primaryHeight` sit beside what uses them
- [x] [Standards] `TaskTools` listed no tools: it is `SessionHost`. Comments on four types; headings that repeated the file's name
      and imports not needed are gone
- [x] [Spec] Three sentences in this plan that weren't quite right

### Not fixing
- `Step.run` can be called from any file without the gate — so it could before this plan, and nothing does. Closing it changes
  how steps are made, which isn't a move
- The test doesn't see a member that the app adds to a type below it, nor functions outside any type — only the compiler could,
  with each feature a module (research, §8)
- `Doors.connectorsInUse` only passes a value on — it is used in several places and reads better
