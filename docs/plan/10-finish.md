# Plan 10: finish

**Date:** 2026-12-18
**Status:** done. Changed by plan 42: `ModelChoice` is gone, and the window offers the account's own models.
**Based on:** `docs/research/finish.md`; SPEC §13 Phase 5.

## Goal

The settings window covers what the owner changes, Sosia can start at login, and the first launch says how to
begin.

**Done means:**

- the window sets model (Opus 5.5, Sonnet 5.5), effort (low, medium, high) and voice, besides plan 09's brain,
  key and fast mode;
- fast mode is sent only with Opus 5.5;
- a launch-at-login switch shows the real login item status;
- the window lists the four permissions, each with why it is needed, its state, and a way to open its System
  Settings pane when it was refused;
- the first launch opens the window with a welcome, once, naming the wake shortcut that really works.

## Left out

| What | Why |
|---|---|
| Signing with a stable identity (SPEC §13 Phase 5) | It needs the owner's "Sosia Development" certificate (plan 01's owner checks). The scripts already use it once it exists |
| Changing the wake shortcut in the window (SPEC §10) | A shortcut recorder is a real piece of UI. ⌃Space stays; the welcome and the menu say when it isn't working |
| Onboarding beyond the welcome | Sosia is for the owner only (SPEC §13 Phase 5). Permissions are still asked for when first needed |

## Design

| Part | Where | What |
|---|---|---|
| Choices | `Settings.swift` | `ModelChoice` and effort lists; `welcomed` flag, decoded with a default |
| Fast mode rule | `Talk.makeBrain` | `fast` only when the model is Opus 5.5 |
| Login item | `SosiaApp/LoginItem.swift` | A protocol over `SMAppService.mainApp`, so the model is tested with a fake |
| Window | `SettingsWindow.swift` | New sections: Claude (model, effort), Voice, Start at login, Permissions, a welcome line |
| First run | `AppDelegate` | Opens the window when `welcomed` is false, then sets it |

Voice applies at the next start of Sosia; the window says so.

## Dependencies

None. ServiceManagement is an Apple framework.

## Checklist

- [x] Settings: `welcomed`, decoded with a default; model and effort choices
- [x] Fast mode only with Opus 5.5, with a test
- [x] `LoginItem` over `SMAppService.mainApp`, and a fake
- [x] Settings model: model, effort, voice, login item and permission rows, each tested
- [x] Settings view: the new sections and the welcome
- [x] First launch opens the window once
- [x] Format, lint, all tests, app build
- [x] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push

## Owner checks

- Open Settings: check it looks right, scrolls on a small screen, and each control saves.
- Turn on "Start at login", log out and in: Sosia starts. If it says it needs approval, allow it in System
  Settings, Login Items.
- First launch: delete the settings (`defaults delete app.sosia.Sosia settings.v1`), start Sosia, and check the
  welcome shows once.

## Code review — 2026-12-18, against e73b3bd

### Fixes

- [x] [Correctness][Spec] The welcome says ⌃Space even when the system takes it, `SettingsWindow.swift:156` — name
      the working shortcut, or the menu-bar icon when there is none
- [x] [Correctness][Spec] The welcome shows again each time Settings opens in the first run,
      `SettingsWindow.swift:47` — the model marks it seen when made, and drops it when the window is shown again
- [x] [Correctness] Every picker write remakes the brain, even with the same value, `SettingsWindow.swift:19-31`
      — save and tell only when the value changed
- [x] [Correctness] A register that fails but needs approval shows two contradicting lines, and a success wipes
      other messages, `SettingsWindow.swift:91-99` — no error when approval is pending; leave other messages
- [x] [Correctness][Spec] Permission rows: "Open" for a never-asked permission leads to a pane without Sosia;
      some states only change after a restart; no reason shown — show the reason, "Asked when first needed"
      without a button, and a footnote about restarting
- [x] [Correctness] The window can be taller than a small screen, `SettingsWindow.swift:239` — a fixed height
      with the form scrolling, and a resizable window
- [x] [Standards] "Only Opus has fast mode" is written twice — one `ModelChoice.hasFastMode`
- [x] [Standards] The efforts list sits on `ModelChoice` as strings — `ClaudeCli.Effort` values on the settings
- [x] [Standards] The voice fallback is written twice — `SosiaSettings.voiceChoice`
- [x] [Standards] Six tests repeat the model setup — one helper
- [x] [Standards] The first-launch decision is untested in `AppDelegate` — it now lives in the model, tested
- [x] [Spec] No test decodes old settings without `welcomed` — assert it in the missing-keys test
- [x] [Spec] The plan doesn't say signing and the shortcut recorder are left out — add "Left out"; align the
      permissions line with the research

### Not fixing

- `makeBrain` passing `fastApplies` isn't tested directly — the brain's configuration is private, and the one
  line is read in review.
- A saved model outside the list (such as Haiku 5.5) stays selectable — it is the owner's own value; the window
  only offers the two.
- A window that macOS won't bring forward still counts as the welcome — rare, and the welcome is also in
  Settings' first opening.
- Voice labels inline in the view, and anonymous tuples for rows — small, and clear in place.
- `## Owner checks` after the checklist — as plan 09.
