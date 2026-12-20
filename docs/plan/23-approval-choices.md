# Plan 23: approval choices

**Date:** 2026-12-19
**Status:** done.
**Based on:** `docs/research/approval-choices.md`.

## Goal

Sosia stops asking before every send and delete. The owner chooses, per kind of step, in Settings:

| Level | What happens |
|---|---|
| Always ask | Waits for Return or a click, as now. |
| Ask when risky | Goes ahead when the owner's words in this turn or the one before ask for that kind of step; otherwise asks. |
| Just do it | Goes ahead. Steps that always ask still ask. |

Money, installs, permissions, System Settings, opening files and links, steps from the screen and the provenance
rule always ask. Password and card blocks stay blocks.

**Done means:**

- "send Sam a message saying hi" sends without a confirm row, with the defaults;
- a Return in Messages that the owner didn't ask for still asks;
- "pay", "install", a System Settings change and any `because: screen` step still ask, whatever the settings;
- Settings → Approvals shows six kinds, each with its levels; Terminal has no "Just do it";
- `ask_confirm` doesn't show its row for a kind the settings let through, and the model is told which kinds those
  are each turn;
- SPEC §11 and CLAUDE.md say who chooses which steps ask, and that an approval is still never given by voice.

## Left out

- Spotting a new recipient, a group chat or an attachment. Accessibility doesn't give Sosia the window title or the
  recipients (research §4). Tell the owner.
- Per-app or per-contact rules.

## Dependencies

None added.

## Steps

1. **Safety: the kinds (`Approvals.swift`, new):**
   - `ApprovalKind`: messages, posting, deleting, agreeing, closing, terminal;
   - `ApprovalLevel`: always, whenRisky, never (shown as "Just do it");
   - `Approvals`: a level per kind with the defaults, `Codable` with missing keys falling back;
     `ApprovalKind.levels` leaves out "Just do it" for terminal;
   - each kind's request words, matched as whole words with simple endings (-s, -es, -ed, -d, -ing).
2. **Safety: `SafetyContext`** gains `approvals` (default: all "Always ask", so old callers and
   `wouldConfirmPress` keep today's behaviour) and `recentWords` (the last two turns).
3. **Safety: `RiskRules`:**
   - `RiskTables.kinds` maps each risky word and phrase to a kind, or to none (always asks);
   - the key table and the Return rules name their kind;
   - `SafetyContext.asks(kinds)` decides `.allow` or `.confirm` at each confirm site that has a kind;
   - screen steps, settings, opens, media and provenance never go through it.
4. **SosiaApp: words and settings:**
   - `SpokenWords` keeps each turn apart: `add(_:newTurn:)` and `recent` (the last two turns); a steer adds to the
     current turn;
   - `SosiaSettings.approvals`, decoded with a fallback;
   - `ToolParts` gains `approvals` and `recentWords`; `safetyContext()` passes them.
5. **`ask_confirm`:**
   - `risk` gains post, agree, quit and command;
   - a kind the settings let through, with the owner's words asking for it (or "Just do it"), and an action (if
     given) that the rules allow: no row; it runs the action or answers "go ahead", and logs
     `allowed_by_settings`.
6. **The model:**
   - `host.newTurn()`'s note lists the kinds that go without asking, and how;
   - `system.md`: call `ask_confirm` before anything irreversible, unless the turn's note lets that kind through.
7. **Settings → Approvals:** six rows with a menu each, and a footnote naming what always asks.
8. **SPEC §11 and CLAUDE.md:** the confirm gate asks before the kinds the owner hasn't let through; an approval is
   never given by voice.
9. **Tests:**
   - each default; "Just do it" still asks for a screen step and for money;
   - "Ask when risky" with and without the kind's words, across two turns;
   - the word endings ("texting", "deleted");
   - `Approvals` decoding with missing and unknown keys;
   - `SpokenWords.recent`;
   - `ask_confirm` lets a kind through and still asks for pay.

## What changed from the plan, and why

| Plan said | Done instead | Why |
|---|---|---|
| A `RiskRules.ask(kind, …)` helper | `SafetyContext.asks(kinds)` | The decision needs only the context; each rule passes every kind it sees. |
| `levels(for:)` | `ApprovalKind.levels` | It belongs to the kind. |
| "book" and "restart" ask when risky | Booking, revoking, restarting, shutting down and ⌘⇧Q always ask | Code review: booking often charges; the others act on the whole Mac or on permissions. |
| `ask_confirm` without an action goes ahead when allowed | It always asks | Code review: the model's own label can't be checked. The turn's note asks for the action. |
| Request words matched whole with endings | Also: a word straight after "open", "in", "into" or "from" doesn't count | "open Messages" and "in Mail" name apps, not steps. Found by a test. |
| Each key rule names its kind | Return is judged by where it lands, whatever its modifiers | ⌘Return in a terminal runs a command: it takes the terminal's level, not the messages one. |
| `ask_confirm` logs `allowed_by_settings` | So does any step the rules let through only because of the settings | Every step that went without asking can be traced to the settings in the log. |
| `ToolParts` gains approvals | `SosiaToolHost.Parts` gains `approvals` (an `ApprovalsSetting`) and `recentWords` | That is the type's name. The holder lets Settings change it mid-session. |
| Settings → Approvals | Plus an `approvals` callback from the window to the tools | Same pattern as plan 22's colour. A change applies from the next step. |

## Checklist

- [x] `Approvals`, `ApprovalKind`, `ApprovalLevel`, request words; tests
- [x] `SafetyContext.approvals` and `recentWords`
- [x] `RiskTables.byKind` and `alwaysAsk`; `SafetyContext.asks` at each confirm site; the always-ask rules untouched; tests
- [x] `SpokenWords` turns; `SosiaSettings.approvals`; `ToolParts` and `safetyContext()`; tests
- [x] `ask_confirm`: new risks; skip the row when allowed; log; tests
- [x] The turn's note and `system.md`
- [x] Settings → Approvals
- [x] SPEC §11 and CLAUDE.md wording
- [x] `swift format`, lint, `swift test` twice, `build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push
- [x] Owner checks by hand: a message sent when asked; one not asked for asks; a delete; pay still asks
      (20 December 2026: all four passed on the Claude Code brain)

## Code review — 2026-12-19, against fcc9815

### Fixes

- [x] [Correctness] Only the first risky word set the kind: "Confirm & Pay" or a "Purchase" extra label went as agreeing (`RiskRules.swift`, `riskyWord`). Gather every risky word in every name; ask when any has no kind or any kind still asks.
- [x] [Correctness] "book" was agreeing, but booking often charges: move it to always ask. Also "revoke" (permissions) and "restart", "shut down" and ⌘⇧Q (the whole Mac).
- [x] [Correctness] Buttons in System Settings (Remove, Turn Off, Restart Now) fell to the kind check: in a settings app the owner's choices don't apply.
- [x] [Correctness, Spec] Request words too broad: "read my messages", "don't send it", "tell me", "log in", "turn the volume up" counted. A word after "my", "the", "this", "last" and the like is a noun, not a request; a word after a negation doesn't count; drop "mail", "tell", "turn", "log", "sign"; add the phrases "turn on", "turn off", "log out", "sign out", "force quit".
- [x] [Correctness] Return took the first match, so a message field whose default button is "Buy" went as a message: gather both.
- [x] [Correctness] The turn's note let the model skip `ask_confirm` on its own judgement, and `ask_confirm` trusted the model's `risk` label: `ask_confirm` now goes without a row only with an action that the rules themselves see as a kind the settings let through. Without an action it always asks. The note tells the model to give the action.
- [x] [Correctness, Spec] `allowed_by_settings` was logged twice, and the step itself without the mark: log it once, on the step.
- [x] [Spec] SPEC §11's confirm-gate bullet and §6.4's "a recogniser error must not send an email" weren't reworded.
- [x] [Spec] The Settings footnote didn't name opening files and links or on-screen addresses, nor say what "Ask when risky" can't see (a new recipient, a group chat, an attachment).
- [x] [Spec] The two-turn window wasn't tested end to end, from `SpokenWords` to the rules.
- [x] [Standards] CLAUDE.md's new wording left out opening files and links, and the provenance rule.
- [x] [Standards] A doc comment sat on `==` instead of `asked(for:in:)`.
- [x] [Standards] The plan named `levels(for:)` and `RiskRules.ask`: update the plan.
- [x] [Standards] `keyKinds` and `kinds` repeated the `keys`, `words` and `phrases` tables: one table each, with the kind beside the entry.
- [x] [Standards] The `risk` values were listed twice (the host and the schema): the schema takes them from the host.
- [x] [Standards] `ApprovalLevel.never` read backwards: rename the cases `alwaysAsk`, `whenRisky` and `justDoIt` (nothing saved yet).
- [x] [Standards] `allowedBySettings` belongs in Safety: `RiskRules.allowedOnlyBySettings`.

### Not fixing

- [Correctness] A mis-heard request word can still let a step of that kind through. This is the trade the owner chose with "Ask when risky"; SPEC §6.4 now says so. Approval itself is still never by voice.
- [Correctness] Existing settings move to the new defaults. Intended: the owner asked for fewer questions. Settings → Approvals can set every kind back to Always ask.
- [Standards] `approvals` and `recentWords` travel together. Two values; a type for them adds little yet.
- [Standards] One more settings callback (the plan 22 pattern). Recorded in plan 22's review; still not worth a rewrite for one more.
- [Standards] `ApprovalsSetting` is a third small `Mutex` holder. The others carry their own behaviour; a generic one doesn't pay off yet.
- [Standards] `title`, `noteName` and `requestWords` are three switches on one enum. Normal for an enum this size.
- [Standards] `docs/research/screen-notes.md` belongs to plan 24: it stays out of this commit.
