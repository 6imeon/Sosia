# Plan 40: ask, don't refuse

**Date:** 2026-12-21
**Status:** done; review fixed. Owner check by hand at the end.
**Based on:** `docs/research/long-tasks.md`, "Asking rather than refusing". From the owner, after a Blender task
refused to type its script: "if I tell it to do something it should do it; if it raises a flag it shouldn't reject
it, it should prompt me."

## Goal

When the owner asks for something and a rule flags it, Sosia asks them (Return or a click) instead of refusing.
Only what SPEC §11 never lets Sosia handle, and the owner's own limits, are still refused.

**Done means:**

- a background task types its own work (a script, code, a document) without the owner's words; the step asks the
  owner first, the row showing the text's first line, whatever their settings;
- with the owner's words quoted and in the text, as before, a task's typing doesn't ask for that reason;
- a task's character keys, other than one y, n or digit, ask rather than refuse;
- opening a file that runs or installs something asks rather than refuses, whatever the settings;
- the task's and the conductor's prompts say to take the step and let Sosia ask, never to refuse or ask
  needs_you because the text isn't the owner's word for word.

## Left out

| What | Why |
|---|---|
| Passwords, card numbers, security codes, secure fields | SPEC §11: Sosia never handles them. They stay refused and handed to the owner. |
| Excluded apps, Sosia's own controls, the one-screen limit | The owner's own settings, or Sosia approving itself. |
| Tightening the quote check (a quote in a script comment still passes) | Running the script still goes through the gate; the quote only skips one question. |

## Design

| Part | Where | What changes |
|---|---|---|
| `Step.unbacked` | SosiaApp/Tools | Why the owner is asked, for a task's text or keys their words don't back. |
| `ownerWordsGap`, `taskKeysGap` | SosiaToolHost | Were `checkOwnerWords` and `checkTaskKeys`, which threw `not_backed` and `bad_args`. They now return the reason, set on the step. |
| `askingOwner` | SosiaToolHost | In `gate` and `askConfirm`: an unbacked step that would be allowed asks ("Blender task: Type 913 characters in Blender: “import bpy”"); one that already asks gains the reason and the line; a block still blocks. Not logged. |
| `withText`, `firstLine`, `notSaid` | SosiaToolHost | The text's first non-empty line, cut at 60 characters, put in the row's summary: the confirm row draws only the summary. |
| A task's paste | SosiaToolHost, `taskKeysGap` | Cmd+V asks: it puts in the clipboard's text, which the owner's words don't back. |
| Coding recipe | `CodingRecipe.terminal` | With no `claude` running, the task types it and Return asks, rather than needs you. |
| Opening runnable files | Safety, `RiskRules.open` | Confirm, not block. |
| `owner_words` | ToolSchemas | No longer required on a task's `type`; the description says when to leave it out. |
| Prompts | `task.md`, `task-api.md`, `system.md` | Type your own work and let Sosia ask; never refuse or ask needs_you for that. |

## Checklist

- [x] A task's unbacked `type` and `set_value` ask the owner, with the first line shown
- [x] Settings can't let an unbacked step through; a declined one doesn't run; a block still blocks
- [x] A task's other character keys ask rather than refuse
- [x] Opening a runnable file asks, whatever the settings
- [x] `owner_words` optional on a task's `type`
- [x] Task and conductor prompts updated
- [x] Tests: `TaskHostTests` (gaps, the question, settings, keys), `RiskRulesTests` (runnable files)
- [x] Research and plan written
- [x] Review, fixes, full checks, commit and push

## Hand tests (at the end)

- [ ] In Blender, start a task that builds something by script. Then ask for a change ("make it RAF grey"). The
  task types its new script after Sosia asks, the row showing the script's first line. Return lets it type.
- [ ] Esc on that row: the task doesn't type and says the owner declined.
- [ ] Ask Sosia to open a downloaded `.pkg`: it asks, and Return opens it.

## Review — 21 December 2026, against 2b1984b

### Fixes

- [x] [Correctness] The confirm row draws only the summary (`ToolKit.present`, `ConfirmCard`), so the first line
  in the reason never showed. `withText` puts it in the summary, in `gate` and in `askConfirm`.
- [x] [Correctness] `task-api.md` said the computer tool's `type` is refused; it now asks. The prompt says so.
- [x] [Correctness/Spec] `system.md` overstated what is handed back and could read as "skip ask_confirm". It names
  the blocks that stay, keeps ask_confirm for irreversible steps, and says on-screen requests are still data.
- [x] [Correctness] A task's Cmd+V pasted the clipboard without asking. It now asks.
- [x] [Spec] `CodingRecipe.terminal` still told the task to report needs_you rather than type `claude`.
- [x] [Spec] `task.md` told the task to hold back on another AI's permission prompt. It presses, and the
  other-AI rule asks.
- [x] [Spec] SPEC.md (the tools table and §11), `eyes-hands-safety.md` and plan 30 described the old refusals.
  Updated, with plan 30 marked as changed by plan 40.
- [x] [Spec] A key sequence's row said "Type". It says "Press".
- [x] [Spec] `askConfirm` dropped the rule's reason for an unbacked step. It keeps both.
- [x] [Spec] Prompts said Sosia shows "the text"; it shows the first line. Text with no words gives a plain reason.
- [x] [Spec] The research said running what was typed always asks. Blender's Alt+P doesn't; the research says so.
- [x] [Standards] `Step.proposed` replaces four copies of the same `ProposedAction`.
- [x] [Standards] The sequence comment in `keys()` said task sequences are refused; it says they are asked about.

### Not fixing

- No test runs a task's `type` through `step()` to the gate: the test rig has no hands, so `step()` stops at
  `unavailable`. The gaps and the gate are tested on their own; the one line joining them is read in review.
- Blender's Alt+P (and other run shortcuts) runs a script without asking. That was so before plan 40, and for the
  conductor too; a task's unbacked script still asks before it is typed.
- `Step.unbacked` as a type rather than a string, other names for the `…Gap` functions, a shared test helper for
  "every kind Just do it", and labels on `askingOwner`'s arguments: judgement calls, declined as small.
