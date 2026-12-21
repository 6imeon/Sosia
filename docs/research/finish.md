# Research: finish (SPEC §13 Phase 5)

**Date:** 2026-12-18

Phase 5 is "settings, Edge polished, signing with a stable developer identity". Sosia is for the owner only, so
onboarding stays minimal, and notarisation and updates wait. Edge was polished in plan 07. Signing needs the
owner's certificate (plan 01's owner checks), which the agent doesn't create. This leaves the settings, launch
at login and a first-run welcome.

## 1. What the settings window has now

| Setting | Where | Applies |
|---|---|---|
| Which brain | Window (plan 09) | Next wake |
| Claude API key | Window, Keychain | Next request |
| Fast mode | Window | Next wake |
| Model, effort | `SosiaSettings`, no control | Next wake (the brain is remade) |
| Voice | `SosiaSettings`, no control | Only at launch: `Talk` makes the voice once |
| Wake shortcut | `SosiaSettings`, no control | Only at launch |

## 2. Model and effort

The model setting is shared by both paths and must be a full id (`ClaudeCli.isFullModelID`).

| Model | Path A (Claude Code) | Path B (API) |
|---|---|---|
| `claude-opus-5-5` | Yes | Yes. Fast mode, computer toolset, `fallbacks: "default"`, thinking `updates` |
| `claude-sonnet-5-5` | Yes | Yes. Computer toolset, `fallbacks: "default"`, thinking `updates`. No fast mode |
| `claude-haiku-5-5` | Yes | Not offered: refusals have no server-side fallback, so `fallbacks` would need to go, and the request would differ by model |

So the window offers Opus 5.5 (the default) and Sonnet 5.5. Fast mode is sent only with Opus 5.5: `speed:
"fast"` on another model is an error.

**Changed by plan 42.** The window now offers the account's own models on each path, and the request steps down
for a model that refuses fast mode, fallbacks, progress updates or the computer toolset (model-list.md). This
table is how it stood in plan 10.

Effort: low, medium and high. Low is Sosia's default (plan 02, SPEC §9). Higher levels think longer, and
Sosia is spoken, so `xhigh` and `max` aren't offered.

## 3. Voice

`Talk` makes the voice once at launch, and the speaker queue holds it. Swapping it mid-run would mean a new
queue while Conversation holds the old one. The window says "Applies when Sosia next starts". Cheaper than
rebuilding the talk loop, and the owner rarely changes voice.

## 4. Launch at login

`SMAppService.mainApp` (ServiceManagement, macOS 13 and later) registers the running app as a login item.

- `register()` and `unregister()` throw on failure. `status` is `.enabled`, `.requiresApproval`,
  `.notRegistered` or `.notFound`.
- `.requiresApproval`: the owner must turn it on in System Settings, Login Items.
  `SMAppService.openSystemSettingsLoginItems()` opens that pane.
- The item records the app's path. Sosia runs from `build/Sosia.app`, so a rebuild in place keeps it. Ad-hoc
  signed builds can lose the registration between builds; it holds once the stable "Sosia Development"
  identity signs the app (plan 01).
- The window reads `status` each time it appears and after each change, and shows it as it is. It never
  assumes a register worked.

Sources: Apple's `SMAppService` and `register()` documentation; Apple developer forum threads 719862 and
713830; LaunchAtLogin issue 100.

## 5. First-run welcome

On the first launch (no `welcomed` flag in the settings), Sosia opens the settings window with a short welcome:
the wake shortcut that really works (or the menu-bar icon, when the system takes ⌃Space), and Esc twice to stop.
The same window lists the four permissions with why each is needed, their state, and an "Open" button for each
refused. A permission never asked has no button: System Settings doesn't list Sosia until it asks. Screen
Recording and Input Monitoring often report a change only after Sosia restarts. Permissions are still asked for when first needed (plan 01, 06), so
the welcome asks for nothing itself.

## 6. Out of scope

- Changing the wake shortcut in the window: a shortcut recorder is a real piece of UI. ⌃Space stays.
- Notarisation, updates, Developer ID: only if Sosia is handed to others.
