# Plan 12: a better transcript box, shorter replies, and the orb as the icon

**Date:** 2026-12-18
**Status:** done.
**Based on:** `docs/research/transcript-voice-icon.md`; the owner's requests of 18 December 2026.

## Goal

The transcript box fits what is said and reads like a conversation. Sosia stops talking between steps. The orb
is the app icon, the menu bar icon and the logo.

**Done means:**

- the box is as tall as its lines, up to 280 pt; your words sit in a tinted bubble on the right, Sosia's on the
  left after the orb's dot; new lines rise in; once full, the top fades (design A);
- words between tool calls are neither said nor shown; words before the first tool and after the last are;
  reply segments are joined with a space;
- the prompt forbids ids, coordinates, sizes, tool names and "how I found it" in replies;
- the app has the orb icon on macOS 26, built from an Icon Composer file by `build-app.sh`;
- the menu bar shows a one-colour orb in place of the waveform;
- the README carries the orb as its logo;
- the three transcript designs and the icon options are on a design canvas for the owner to choose from.

## Left out

| What | Why |
|---|---|
| Designs B and C in the app | Wait for the owner's choice; A is built because it fixes the empty box directly |
| A live, animated orb in the menu bar | A template image is what macOS expects there; the island already shows the live orb |
| Rewriting the authors of past commits | Needs a force push; only if the owner asks |

## Dependencies

None added. `actool` comes with Xcode, which the toolchain already is; without it `build-app.sh` warns and the
app keeps the plain icon.

Changed on 2026-12-20: a Mac with only the Command Line Tools had no `actool`, so its build had the plain icon.
`scripts/compile-icon.sh` now compiles the icon once, on a Mac with Xcode, into `Resources/app/AppIcon-built/`,
which is committed with the SHA-256 of its source. `build-app.sh` copies that in and no longer runs `actool`, so
every Mac gets the same icon. If `AppIcon.icon` changes and isn't recompiled, the build warns and uses the old
icon. `Assets.car` is 3.2 MB, the one file `check-staged.sh` lets past its 2 MB limit. `actool` writes a slightly
different `Assets.car` each run, which is another reason to compile it only when the source changes.

## Steps

1. Design canvas: three animated transcript designs, and the orb as app icon, menu bar icon and logo.
2. `Conversation`: hold words after a tool as narration; drop them when the next tool starts; say them at the
   end of the reply, or once they pass 160 characters. A space between messages.
3. `system.md`: the new reply rule.
4. `TranscriptView`: design A.
5. Orb artwork: `OrbArtTests`, run by `scripts/render-orb.sh`, renders the icon's and the logo's orb.
6. `Resources/app/AppIcon.icon` (Icon Composer), compiled by `build-app.sh` with `actool`; Info.plist names it.
7. `StatusIcon`: the menu bar's template orb.
8. Docs: SPEC §6.2 and §9.5, the roadmap, the README, the logo research.

## Checklist

- [x] Canvas with designs A, B and C, animated, night and day
- [x] Canvas with four app icon options, three menu bar options and the logo
- [x] Words between tool calls are dropped (`Conversation.narration`)
- [x] Words after the last tool are said when the reply ends
- [x] Held words past `narrationLimit` (160) are said as they come
- [x] A space between a tool's following words and the words before
- [x] Test: talk between tools is dropped and the last words are said
- [x] Test: a long answer after a tool is said before the reply ends
- [x] `system.md`: no ids, coordinates, sizes or tool names; "There." or "Done." after a mark
- [x] Transcript box fits its lines (`onGeometryChange`), up to 280 pt
- [x] Bubbles for the user, dot for Sosia, provisional words fainter
- [x] Lines rise in with a spring; no motion with Reduce Motion
- [x] Top fade only when full
- [x] Each line reads "You: …" or "Sosia: …" to VoiceOver
- [x] Looked at the box off screen, night and day, short and full
- [x] `OrbArtTests` and `scripts/render-orb.sh`; renders are the same each run
- [x] Temporary orb render test removed
- [x] `AppIcon.icon` with the orb on deep navy; compiles with `actool`
- [x] `build-app.sh` compiles the icon into `Assets.car` and `AppIcon.icns`
- [x] Info.plist: `CFBundleIconFile` and `CFBundleIconName`
- [x] `StatusIcon` template orb in the menu bar, with a test
- [x] Narration rules in their own type, `Narration`, tested without the conversation (from the review)
- [x] Tests that waited on the voice but not the line now wait for the line too
- [x] SPEC, roadmap, README and logo research updated
- [x] `swift format`, `scripts/lint.sh`, `swift test` and `scripts/build-app.sh` pass
- [x] Code review and fixes
- [x] Commit and push

## Code review — 2026-12-18, against f6eae97

Three reviewers: Standards, Spec and Correctness. None found a break of the safety rules in SPEC §11.

### Fixes

- [x] [Correctness] A cut-in while words were held left no cut-off note, so the model took a held answer as heard
  (`Conversation.cutReply`) — held words now count as unheard. Test: `aCutInWhileWordsAreHeldSaysTheyWereNotHeard`.
- [x] [Correctness] After saying held words at `.done`, a cut-in could let the refusal or failure words rewrite
  the cut line — the reply is checked again after that wait.
- [x] [Correctness] Brain words after a progress line or the slow words had no space in the transcript —
  `Narration.sosiaSpoke()` asks for one.
- [x] [Correctness] The first-word time and `saidAnything` counted held words that were never said — both moved
  into `sayWords`.
- [x] [Correctness, Standards] `build-app.sh` hid `actool`'s errors and a failure stopped the build — its output
  is kept and shown on failure, the build goes on with the plain icon, and a `trap` removes the folder.
- [x] [Correctness, Spec] The box's height snapped while a new line rose in, and flashed small on first show —
  the height now grows with the same spring, and the box stays hidden until measured.
- [x] [Spec] Held words were said before refusal or failure words — they are said only when the reply
  completed. Test: `aRefusalDropsHeldWords`.
- [x] [Spec] `logo.md` claimed every step was followed — it now says the clear and tinted looks are unchecked.
- [x] [Standards] Data clump of `afterTool`, `narration` and `newMessage`, with duplicated take-and-clear — one
  `Narration` type, with `NarrationTests`.
- [x] [Standards] Names: `full` is now `overflows`; the two width shares are named constants.

### Not fixing

- [Spec, Standards] SPEC §6.2 says to port the chunker exactly, and this changes when words are said — the
  owner asked for it ("it still does very long explanations"). The flush itself is unchanged; only words after
  a tool are held. The SPEC records the change.
- [Correctness] Words before a step that waits for Return are dropped when they come after another tool — the
  confirm card and the spoken prompt carry the step's own summary, and the prompt asks for `ask_confirm` with
  a summary before anything irreversible. The gate itself is untouched.
- [Standards] `OrbArtTests` is a build step shaped as a test — chosen on purpose: it reaches the renderer
  without making it public, and it runs only when `SOSIA_ORB_OUT` is set.
- [Standards] Other inline layout numbers in `TranscriptView.row` (radii, insets, dot size) — each is used once,
  and the file names what is shared.
- [Spec] The canvas, the off-screen look and repeatable renders can't be seen in the diff — the canvas is the
  artifact "Sosia transcript and orb icon designs"; the renders gave identical bytes twice.
