# Plan 86: folders that say what is where

**Date:** 2026-12-25
**Goal:** Somebody new opens the repo and finds what they want by the folder names. Sosia behaves exactly as before.
**Based on:** `docs/research/architecture.md`, and the owner's sketch.
**State:** being built on the branch `clean-folders`, since 25 December.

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
- [ ] The moves, and paths in `Package.swift`, `ConnectionTests`, `.gitignore`, `check-staged.sh`, `fetch-models.sh`,
      `bench.py`, `bench2.py`, `bench_fares.py`. Not `bench_notes.py`: it reads an old commit
- [ ] The `Widgets` library renamed `WidgetFacts`, in a commit of its own (36 files import it)
- [ ] `SosiaAppTests` in folders named after the ones they test; mend the path in `ConnectionTests`
- [ ] A map of the folders in the README, one line each; SPEC §5; the paths and the rule in `CLAUDE.md`
- [ ] Checks: a clean build, all 12 test groups, lint, the models' check, a package with the same files as before

### Step 2: point the arrows one way
- [ ] `Features/Shared` and `Features/Routines`, and the file moves in the research, §7
- [ ] A test that fails when a feature names something from `App`, with today's exceptions listed
- [ ] The eight names cut, one commit each, and the list of exceptions empty

### Step 3: take the big files apart
- [ ] `SosiaToolHost` (4,140 lines) in one file for each group of tools: looking, acting, drawing, tasks, chats, approvals
- [ ] `Conversation` (1,764), `Overlay` (1,621), `Talk` (1,096) and `SettingsModel` (1,044), where there is a natural seam
- [ ] The safety checks move whole. Review reads those line by line

### Then
- [ ] Review, and its fixes
- [ ] A trial package; the owner uses it for a day before it goes to `main`

## Risks

| Risk | Step | How big |
|---|---|---|
| A path missed in a script | 1 | Small: they are listed, and the trial ran them |
| Another clone lacks the speech models | 1 | Small: `fetch-models.sh` |
| A cut changes behaviour | 2 | Medium: small edits to working code, each tested |
| A safety check lost while splitting | 3 | The one to watch. Moves only, no rewriting in the same commit |

## Not in this plan

Each feature as its own module (research, §8). New features. Tidying code that merely looks old.
