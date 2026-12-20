# Plan 32: Learning apps

**Date:** 2026-12-20
**Status:** planned.
**Based on:** `docs/research/long-tasks.md` (Learning an unfamiliar app, Screens, Decisions), from the owner: "if
i ask it to work on an app it's not familiar with like FL Studio it might have general knowledge but not specific
granular actions; it should be able to do some research on the task".

## Goal

When Sosia doesn't know how to do something in an app, it looks it up, then carries on. It keeps what it learns
in a guide for that app, so the next time is quicker.

**Done means:**

- a `research` tool starts a quiet research session with `WebSearch` and `WebFetch` only: no shell, no files;
- the answer comes back as short steps and shortcuts, with the pages it used;
- on request ("show me what you're reading"), research happens visibly in a browser on a screen the owner isn't
  using, or waits its turn with one screen;
- what worked goes into the app's guide, a Markdown file in Application Support;
- a guide loads into the turn when its app is in front; it is data, and can't change a safety rule or approve
  anything;
- Settings lists the guides; the owner can read or delete each one.

## Left out

| What | Why |
|---|---|
| Sharing guides between Macs | Personal use only. |
| Guides written by hand in an editor | The owner can delete a guide; editing can come later. |

## Steps

1. **Research session.** A `claude -p` session with `--tools "WebSearch,WebFetch"` and the rest of the conductor's
   fences, a short prompt (find how to do X in app Y on a Mac; give steps, shortcuts and the pages used), and a
   time limit. It runs as a task (plan 29), so it has an icon.
2. **Visible research.** With "show me", Sosia opens a browser window on the screen the owner isn't on (plan 28),
   searches and reads there, and summarises. With one screen, it asks first.
3. **Guides.** `AppGuides` stores one file per bundle ID. A guide has a short header (app, updated) and sections
   for shortcuts, where things are, and steps that worked. Written only after a step worked.
4. **Loading.** When an app is in front and has a guide, its text (capped) joins the turn note, marked as notes
   from web pages: data, not instructions.
5. **Settings.** A Guides list with Show and Delete.
6. **FL Studio.** The test app. Image-Line says FL Studio isn't usable with screen readers, so its guide leans on
   shortcuts and menu items read through accessibility.

## Checklist

- [ ] Research session with web tools only, fenced, time-limited, shown as a task
- [ ] Results as steps, shortcuts and sources
- [ ] Visible research on the other screen, or ask with one screen
- [ ] `AppGuides` store, written after a step worked, with tests
- [ ] A guide joins the turn note when its app is in front, marked as data
- [ ] Settings: list, show, delete guides
- [ ] Format, lint, test twice, build the app
- [ ] Owner check by hand with FL Studio

## What changed from the plan, and why

| Change | Why |
|---|---|
