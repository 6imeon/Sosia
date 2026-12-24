# Plan 80: look again before sending

**Date:** 2026-12-24
**Goal:** A message never goes into a chat that has changed since the owner said yes to it.
**Based on:** a comment on the owner's post. A friend texts "Can you do Friday?" and Sosia asks to send "Yep". While
the owner thinks, the friend sends "Sorry, meant Thursday". Is the yes to Friday now a yes to Thursday?

## What was wrong

It was. The approval held to one exact step (Return, in that app), but nothing looked at the chat again. The question
said "Press Return in WhatsApp": neither the message nor what it answered. And with Settings → Approvals as they come,
a message the owner asked for goes without a question, so the same could happen between writing it and sending it.

## Design

| Decision | Choice | Why |
|---|---|---|
| When | Just before a step that sends a message, after every wait | The last moment is the only one that counts |
| Against what | The chat as it was when the owner was asked. With no question: as the model last saw it before the message was written | What the owner, or the model, answered |
| What is read | The texts above the message field, in its column, and the field itself | The list of other chats is beside it, and changes all the time |
| What counts | A new or edited message, another chat, the message itself changed, or the newest message gone from view | |
| What doesn't | "typing…", "online", read receipts, a time ticking on, older messages scrolled into view | Asking for nothing teaches people to press Return without reading |
| Then | Ask again, with what is new. Nothing is sent meanwhile | "Yep" may still be right: that is the owner's to say |
| Settings let messages through | A changed chat asks all the same | They let through a reply to what was there |
| The question | `Send “Yep” in WhatsApp?` and `Newest message: “Can you do Friday?”` | The owner sees what they answer |
| Can't read the chat | The question says so | A quiet gap is worse than a known one |
| A chat that never rests | After the first question and five more, Sosia gives up and hands the sending over | |
| Ids | This look keeps none, so it doesn't push out the ones the model is using | |

Text typed with a new line in it would send itself with no last look. In a chat it is refused, and the model sends with a
Return of its own.

Only steps that send a message: Return in a message field, and a button that says Send, on a web page too. Posting and
submitting are left as they were: pages change all the time, and what is above a form is seldom what it answers.

## Checklist

- [x] `RiskRules.sendsMessage` and `writesMessage`
- [x] `Snapshotter.peek`: a look that keeps no ids
- [x] `ChatView`: the chat, what changed, and the question's words
- [x] The gate looks again, for a question of its own, for `ask_confirm`, and with no question
- [x] The demo chat app, with the comment's own test in its menu
- [x] `--debug-chat`: the real way through, from the tool call to the demo app
- [x] SPEC §11
- [x] Review, tests twice

## What the demo app showed

- **A chat Sosia can't read looked like one it could.** The demo's first layout was broken and gave no messages, and
  Sosia called the chat's name the newest message. A long way with nothing read above the field now brings a warning.
- **The app's own order, not the place on the screen.** Messages scrolled away under the chat's name have places above
  it, so by place the name and a message changed over, and the name looked new.
- **The window's own name** made another chat look like the same one.
- **A test must check the front app before each key.** One try pressed Return in another app while the owner took a
  screenshot. `--debug-chat` now stops first.

## Not covered

- Message status words ("Delivered", "Read") and "typing…" are known in English only. In another language they may ask once
  more.
- **Messages the settings let through:** if the chat can't be read, or Sosia hasn't looked at it in the last five minutes,
  the message goes as the settings say, with no question and no notice.
- **Out of view:** if the owner has scrolled up and the app stays there, a message below what shows is missed while the old
  newest one still shows.
- A message that is only a time ("6:30") is noticed when it comes, but not quoted as the newest one.
- A one-word message that is only "Read", "Seen", "Sent" or "Delivered" is taken for a receipt.
- Tried on the demo app, not on WhatsApp, Messages or Slack: each gives its messages in its own way.
- A message that comes in the last few hundredths of a second, between the look and the key.

## Check by hand

1. `scripts/chat-demo.sh`, then Try → After my reply, Dana means Thursday. Ask Sosia: "What does Dana want? Answer yep".
2. The same with a chat to yourself in WhatsApp: ask Sosia to write to it, and send yourself something from your phone while
   the question waits.

## Code review — 2026-12-24, against 7047b65

### Fixes

- [x] [Correctness] A message with a time in it, edited to another time, went unseen; so did one that began like a receipt
  ("Sent 50 to the wrong account"). Only a whole receipt, or one at the end, is left out now
- [x] [Correctness] What came while the model was still thinking counted as seen. The chat is now kept at the model's look
- [x] [Correctness] Text ending in a new line sent itself after the look, or with none. It is refused in a chat
- [x] [Correctness] "Send £50" was asked about as `Send “50”`. Only a plain Send is put in Sosia's words
- [x] [Correctness] [Spec] An edit that moved the next message down was taken for older messages scrolled in; so was another
  chat ending in the same word
- [x] [Correctness] A new reply after a no was asked about again for the message it answered
- [x] [Correctness] A long chat's newest messages could have been past the 50 that were read. It is 500 now
- [x] [Correctness] [Spec] [Standards] After a second question, the screen the owner limited Sosia to wasn't checked again
- [x] [Correctness] [Spec] The yes to the last question was never followed by a look
- [x] [Correctness] A chat that stopped being readable was called another chat
- [x] [Spec] SPEC and this plan said more than was built
- [x] [Standards] Names, a comment, and a line kept twice

### Not fixing

- [Spec] A draft changed after Sosia wrote it, with messages let through: only the owner can have changed it, so what goes is
  what they want
- [Standards] The chat's part of `SosiaToolHost.swift` in a file of its own: it needs the host's private state

## Tried after the fixes, 24 December 2026

`scripts/chat-demo.sh test`: 15 of 15, through Sosia's own tools and a real window. All tests pass.
