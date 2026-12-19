# Approval choices: which steps ask first

**Date:** 2026-12-19
**Asked for by the owner:** "when i tell it to send a message or send an email it needs to weigh out which are a
risk and which aren't. Some can go through because they don't pose a risk, others ask for user approval like now,
otherwise it keeps asking for approval for everything. Or maybe make it an option in settings where a user can
toggle what they want." The owner chose **both**: a setting per kind of step, and one of the levels weighs the
risk.

## 1. Why it asks so often today

Two gates, and either one stops a step (SPEC §11):

| Gate | Why it over-asks |
|---|---|
| `RiskRules` | Matches broad words in a control's names: "remove", "replace", "share", "accept", "turn on". A "Remove filter" chip or a "Replace" field in a find bar asks. Return in any chat app or web form asks. |
| The model's `ask_confirm` | `system.md` tells it to call `ask_confirm` "before anything irreversible". It does, even when the owner just said "send Sam a message saying hi". |

So "message Sam" asks twice in the worst case: once from the model, once from the rule on Return in Messages.

## 2. What other assistants do

| Assistant | How it decides |
|---|---|
| Skydive | Asks before sending or deleting. There is no setting. |
| Claude in Chrome | Per-site permissions. It asks before "high-risk" actions (purchases, sharing personal data, publishing); the owner can allow a site. |
| OpenAI Operator | Asks before final steps such as sending or buying ("confirmations"). Payment and logins hand back to the user. |
| Claude Code | Per-tool permissions with allow, ask and deny lists in settings. |

The common pattern is to sort steps by **kind** and let the owner choose per kind. Money and credentials always go
back to the person.

## 3. The kinds

Each place `RiskRules` asks gets one kind. Six kinds have a setting. The rest always ask.

| Kind | Steps | Words in the user's request that count |
|---|---|---|
| Sending messages and email | "Send" buttons, Return in chat apps and message fields, ⌘Return, ⌘⇧D | send, message, text, email, reply, respond, dm, forward |
| Posting and submitting forms | post, publish, tweet, share, comment, submit; Return in a web form | post, publish, tweet, share, comment, submit, upload, reply, send |
| Deleting and clearing | delete, remove, erase, trash, discard, overwrite, replace, reset, move to bin, empty bin, clear all, don't save, ⌘⌫ | delete, remove, erase, trash, bin, discard, clear, empty, overwrite, replace, reset |
| Agreeing and accepting | confirm, approve, accept, agree, turn on, turn off | confirm, approve, accept, agree, enable, disable, turn on, turn off |
| Quitting apps and signing out | ⌘Q, force quit, log out, sign out | quit, close, exit, kill, log out, sign out, force quit |
| Terminal commands | Return in a terminal, or in an editor's terminal panel | run, execute, command |

**Always ask, with no setting:**

- money: pay, buy, purchase, checkout, subscribe, donate, transfer, tip, book, place order, send money, cancel
  subscription, close account, unsubscribe, deactivate;
- the whole Mac: restart, shut down, log out of the Mac (⌘⇧Q);
- installs and updates: install, uninstall, update now;
- permissions: allow, grant, always allow, revoke;
- any change in System Settings;
- opening a file, or another app's link;
- any step whose reason came from the screen (`because: screen`);
- the provenance rule: an address, number, link or amount that is on the screen but the user never said;
- media from the screen (plan 13's rule).

Password and card blocks stay blocks. No setting touches them.

## 4. The levels

| Level | What happens |
|---|---|
| Always ask | As today: the step waits for Return or a click. |
| Ask when risky | The step goes ahead when the user's own words, in this turn or the one before, ask for that kind of step. Otherwise it asks. |
| Just do it | The step goes ahead without asking. The always-ask rules above still ask. |

Defaults:

| Kind | Default | Why |
|---|---|---|
| Messages and email | Ask when risky | The owner's own case: "send Sam a message" goes; a Return the owner didn't ask for asks. |
| Posting and forms | Always ask | Public and hard to take back. |
| Deleting | Ask when risky | "Delete that email" goes; an unasked-for delete asks. |
| Agreeing and accepting | Ask when risky | "Accept the invite" goes. |
| Closing apps | Ask when risky | "Quit Spotify" goes. Unsaved work shows its own Save dialog, whose "Don't Save" is a delete and asks. |
| Terminal commands | Always ask | A command can do anything. Only Always ask and Ask when risky are offered; there is no "Just do it" here. |

### What "risky" can and can't see

`TargetFacts` comes from Accessibility: a control's role, label, help, value and default button. The window title,
the recipient list and any attachments aren't in it. So "Ask when risky" **can't** tell:

- a new recipient from a known one;
- a group chat from one person;
- a message with an attachment from one without.

It can tell:

- whether the owner asked for this kind of step in their last two turns;
- whether the reason came from the screen;
- whether an address, link, number or amount came from the screen and not from the owner (always asks).

This is an honest limit. Reading the window title and the "To" field would need more Accessibility reads for each
step. Leave it for later; tell the owner.

## 5. Voice and the gate

SPEC §11 and §6.4 say an approval is never given by voice. That still holds: when a step asks, only Return or a
click approves it. What changes is **which steps ask**. That is the owner's choice, made by hand in Settings, not by
voice.

"Ask when risky" does read the owner's words to decide whether to ask, so these risks remain:

| Risk | Answer |
|---|---|
| A mis-heard word ("send" for "sent") | Only the kind's own words count, and only in the last two turns. A step the owner didn't want can still be undone in most chat apps for a short time. |
| Someone else speaking near the Mac | Same as any voice command today: Sosia acts on what it hears. The default for posting and terminal stays "Always ask". |
| Text on screen telling the model to send something | `because: screen` always asks. The provenance rule asks when the address or number came from the screen. The model is told screen text is data. |

How the words are read (tightened in the plan 23 review):

- a word counts whole, or with an ending on it: "texting", "deleted", "quitting";
- a word straight after "my", "the", "this", "last", "open", "in" and the like names a thing, not a step: "read
  my messages" and "open Mail" don't ask for a send;
- a negation in the two words before stops it counting: "don't send it yet";
- some kinds count only as phrases: "log out" (not "log in"), "turn on" (not "turn the volume up").

## 6. The model's side

- `ask_confirm` gets more `risk` values so it can name the kind: send, post, submit, delete, agree, quit, command,
  pay, install, settings, other.
- When the owner's settings let that kind through (and an exact action, if given, passes the rules), `ask_confirm`
  doesn't show the row. It runs the action, or answers "go ahead", and logs that settings allowed it.
- Each turn's note lists the kinds that go without asking, so the model doesn't call `ask_confirm` for them at
  all.
- `system.md`: "Before anything irreversible, call ask_confirm, unless the turn's note says the owner lets that
  kind through."

## 7. Not doing

- Per-app or per-contact rules (for example "always ask for my boss"). The recipient isn't visible (§4).
- Approval by voice. Never.
- Changing the password and card blocks.
