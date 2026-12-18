# Plan 14: change one drawing at a time, and play music without pausing it

**Date:** 2026-12-18
**Status:** done.
**Based on:** `docs/research/marks-and-media.md`; the owner's report of 18 December 2026.

## Goal

The user can say "draw a clock", then "make it Roman numerals", then "make them blue", and only what they named
changes. With "hello" written and a clock drawn, each can be changed or removed on its own. "Play my playlist in
Spotify" plays it and leaves it playing.

**Done means:**

- `highlight`, `draw` and `write` return an id (`m4`) and take an optional `name`;
- `change_marks` recolours, rewrites, resizes, moves, pins or removes marks by id or name, all or nothing, and
  lists what is on screen;
- a changed mark swaps in place with a short fade; nothing else on screen is touched;
- `media` plays, pauses, skips and reads the state of Spotify or Music without toggling;
- the prompt tells the model to change marks in place and never to press play twice;
- SPEC §7.4 lists the two new tools.

## Left out

See research §1.5 and §2.4.

## Dependencies

None added. `osascript` comes with macOS.

## Steps

1. Overlay: `MarkTag` (id and name) on `Drawing`, `Writing` and highlights; `Mark` keeps its tag and what it is.
2. Overlay: `MarkChange` and a pure `MarkEditor` that applies a list of changes to the marks, or reports the ids
   and names it can't find; `Overlay.changeMarks`.
3. `MarksView`: a kept serial whose mark changed gets a new layer with a fade.
4. Timers remove a mark only if it is still not sticky; un-pinning starts a new timer.
5. Tool host: ids counted for the session; `name` on the three tools; results carry the id; `change_marks`.
6. Safety: `ActionKind.media`; allowed unless the reason came from the screen.
7. Hands: `MediaControl`, running `osascript` with fixed scripts and arguments, a 30 s limit, and errors in plain
   words (not running, not allowed, not found).
8. Tool host: the `media` tool as an acting step.
9. App: the Apple Events entitlement and usage description.
10. Prompt and SPEC §7.4.
11. Tests: the editor, the view's swap rule, the new tools' arguments and results, the risk rule, the URI check
    and the media scripts' arguments.

## Checklist

- [x] `MarkTag` on drawings, writings and highlights; `Mark` keeps it
- [x] `MarkChange` and `MarkEditor`: colour, text, size, move, sticky, remove; by id or name; all or nothing
- [x] `Overlay.changeMarks` (no separate `markList`: `change_marks` with no changes lists what is on screen)
- [x] `MarksView` swaps a changed mark with a fade, and leaves the rest alone
- [x] Timers respect a mark made sticky later; un-pinning fades it as usual
- [x] Tool host: session ids, `name`, results with the id
- [x] `change_marks` tool, schema and summary
- [x] `ActionKind.media` and its risk rule
- [x] `MediaControl` with fixed scripts, arguments, the URI check, a time limit and plain errors
- [x] `media` tool, schema and summary
- [x] Entitlement and `NSAppleEventsUsageDescription`
- [x] Prompt: names, change in place, sticky, toggles, `media`
- [x] SPEC §7.4 and the roadmap
- [x] Tests for the editor, the view rule, the tools, the risk rule and the media arguments
- [x] `swift format`, `scripts/lint.sh`, `swift test` (twice) and `scripts/build-app.sh` pass
- [x] Code review against `c0b4abe`; findings fixed or recorded
- [x] Commit and push

## Code review — 2026-12-18, against c0b4abe

Three reviewers: Standards (with the smell baseline), Spec and Correctness. Format, lint, `swift test` twice and
`scripts/build-app.sh` pass after the fixes.

### Fixes

- [x] [Correctness] A playlist name starting with `-` was read by `osascript` as another line of script, which
  could run a shell command (`MediaControl.swift`, the process arguments). `--` now goes before the arguments;
  `MediaControl.Script.commandLine` builds them, with a test.
- [x] [Correctness] The first-time "Sosia wants to control Spotify" prompt needs a click, which counted as the
  user taking over and killed the step and the prompt with it. Every request now reads the player first; if the
  user takes over during that read, it is left to finish (up to 2 minutes) so the prompt stays up. Nothing that
  changes the player runs until the read is back.
  - First tried with `AEDeterminePermissionToAutomateTarget`. In use it never returned (a `sample` showed it
    waiting on a semaphore with the main thread idle), so "Checking the music" hung, the island kept saying
    "Still checking the music", and every later step waited behind it. Removed.
- [x] [Correctness, Spec] A Spotify link or playlist name on the screen, which the user didn't say, could play
  without asking. `ActionKind.media` now carries what to play; the risk rule asks first when it is on the screen
  and not in the user's words, and the confirm line names it ("Play “…” in Spotify").
- [x] [Correctness] A mark's first fade timer was never cancelled, so pinning then unpinning, or changing a fading
  mark, could remove it early. Each mark now has one timer; a changed mark that fades gets its full time again, and
  a pinned one stops fading. A cancelled timer no longer removes its mark.
- [x] [Correctness, Spec] Re-sized words kept their top left corner and could leave the screen; "3" becoming "III"
  grew off to the right. Words now keep their centre and stay on their screen.
- [x] [Correctness] A change to a mark removed earlier in the same call reported "ok: changed". It now says so.
- [x] [Spec] Both music apps open: Spotify always won, even when Music was the one playing. The one playing is now
  used, else Spotify.
- [x] [Spec] The prompt now says a picture of several parts (a clock, a diagram) is always sticky, and how to start
  a particular Spotify playlist (press its play button once, or pass its link), since plain `media play` only
  resumes.
- [x] [Spec] Track and artist names come back in quotes, and the prompt says they are the app's data.
- [x] [Spec] A labelled highlight's words could not be changed and gave a false note. `text` now changes its tag.
- [x] [Spec] SPEC §11 and the summary table now list Automation among the permissions.
- [x] [Spec] A changed mark blinked (old layer gone at once). The old look now fades out as the new one fades in.
- [x] [Standards] Unused `import Synchronization`; the `@unchecked Sendable` on the script runner was not needed
  and is gone; the script's lines, arguments and app travel as one `MediaControl.Script`; the colour and words of a
  mark are read through `Mark.ink`, `Mark.words`, `recoloured` and `rewritten`, not two switches; a missed target's
  report includes the list; schema constants reused (`pair`, `playlistLimit`).
- [x] [Standards] Tests added for `StepResult.words` with `said`, the media confirm line and button, consent
  codes, the leading-dash argument, the playing-app fallback and the new editor rules.
- [x] Found while testing: the media confirm line said "in Spotify" twice.

### Not fixing

- [Correctness] A sketch moved onto another screen draws itself on there instead of fading in. Cosmetic and rare.
- [Correctness] `newTag` hands out an id before the overlay takes the mark, so a mark the overlay drops (asleep, or
  a drawing with no size) still answers "ok: m4". Tools only run in a turn, when the overlay is awake, and the
  shape checks refuse empty drawings first; a later change to it says `not_found` and lists what is there.
- [Spec] "Make them blue" on numbers that are already blue changes nothing visible. That is the model's choice of
  colour, not the tool's.
- [Spec] The transcript wording ("captions") in the prompt, schema and SPEC catches up with plan 13; kept here.
- [Standards] `made` as a string rather than an enum: it is words for the model, and only `life(of:)` reads it.
- [Standards] A generic `ToolArgs.choice(_:as:)`, `MarkSummary.line`, and splitting `SosiaToolHost.swift` into
  files: worthwhile, but a refactor of older code too; left for a tidy-up plan.
- [Standards] Renames (`start`, `said`, `MarkTag.word`, `made(_:_:)`): the doc comments say what each holds.
- [Standards] No test for the private `Overlay.life(of:)`: it needs a display; it is one line.
