# Plan 81: tell me when Bob writes, and answer from behind

**Date:** 2026-12-24
**Goal:** "Tell me if Bob messages me." Sosia says when he does, in any chat app. "Tell him yep" goes out while the owner
works on in another app: nothing comes forward, and the mouse and keyboard stay theirs.
**Based on:** the owner's words of 24 December, and plans 75 (standing orders), 76 (behind your windows) and 80 (look
again before sending).

## Tried first

`scripts/chat-demo.sh behind`, 24 December 2026, macOS 26.6.2.

| What | Result |
|---|---|
| A notification, read through accessibility | After 0.19 s: the app, the title and the body, each on its own. macOS held back the first one of a new sender |
| A count on the Dock's icon | Read in 2 ms. Not used: turning an app's notifications off can take its count away too |
| The demo chat app behind others, hidden, and minimised | Each time: newest message read, reply written, Send pressed, and it stayed where it was |

## Design

| Decision | Choice | Why |
|---|---|---|
| Asking | The `when` tool takes `from` (a name) and `app`. Kept on Return, listed in Settings → Memory, as any standing order | It lasts, and other people's words are in it |
| First way to notice | The notification, as it comes up | One way for every app |
| Second way | With an app named: its own window, read when it changes, at most every 3 s. It may be hidden or minimised | Works with notifications off, muted, or in Focus |
| No app named | Notifications only, and Sosia says so | There is no telling where to look |
| Who it is from | The name as whole words, in the title or before the message | "Bob" isn't "Bobby" |
| What is said | "Bob on WhatsApp: …" with the message. From a window without a sign that it is unread: "New in your chat with Bob" | The owner may have written it on their phone |
| The owner is in that app | Nothing is told from its window | They see it |
| Cost | No model until somebody writes. Awake, the model gets the message as data | |
| Answering | A `reply` tool: app, to, text. Code finds the chat, writes, looks again (plan 80) and presses Send, all behind | The model can't lose its way in a window the owner doesn't see |
| The right chat | Its name is the first text of the chat, or its row is the chosen one. Two that fit: Sosia asks which. One that only holds the name ("Bob's birthday") always asks | Never to the wrong person |
| Half-written words in the field | Sosia leaves them and says so | They are the owner's |
| Whether it asks | As the settings say for messages. "Tell him yep" counts as asking for one only as an answer to a message Sosia told of; else a card comes first | |
| The question | A card that doesn't take the keyboard: only a click answers. Never by voice | The owner is typing elsewhere |
| What came after the message the owner had been told of when they began to speak | Is new: it asks, and shows it | Bob's change of mind |
| It wasn't sent | What Sosia wrote is taken out again. After Stop nothing more is touched: Sosia says the words are there, and knows them as its own next time | |
| The owner comes to that app | From then on their input pauses Sosia, as anywhere | |
| After Send | The field must be empty and the message there, else Sosia says that it can't tell | Some apps take nothing from behind |
| The app won't do it from behind | Sosia says so, and offers to do it in front | It never comes forward unasked |

## Checklist

- [x] Reading notifications, and what is new in a chat list
- [x] `when` with `from` and `app`; the watch; the news in words
- [x] The card that takes no keys
- [x] `reply`
- [x] Demo app: a real try from notice to answer, behind
- [x] Tests, SPEC, prompt, Settings, README
- [x] Review, tests twice

## Tried when built

`scripts/chat-demo.sh behind`, 25 December 2026. Nothing came forward in any of these.

| What | Result |
|---|---|
| A new message, noticed from the app's window with no notification | Told, once; another chat's messages weren't |
| A message in a notification, no app named | Told after 0.65 s, once |
| `reply`, the app behind, hidden or minimised | Sent, in about 1 s with the answer to the question |
| `reply` to a chat that isn't the open one | Opened it, and sent there |
| The other side changes their mind while Sosia asks | Asked again, with the new message; "no" left the field empty |
| Words of the owner's in the field; nobody of that name | Nothing touched, and said |

## Not covered

- An app that gives neither its open chat's name nor which row is chosen: Sosia says that it can't find the chat.
- The Mac must be awake and the app open. A notification with its preview hidden says nothing of who wrote.
- With no app named, notifications must be on.
- One line of text, to one chat. No pictures or voice messages.
- WhatsApp, Messages and Slack haven't been tried: the owner picks a safe chat first.

## By hand

1. `scripts/chat-demo.sh`, wake Sosia, and say "Let me know if Dana messages me in Chat Demo". Press Return.
2. In Chat Demo's Try menu, choose "In 10 seconds, Dana asks about Friday", go to another app and type.
3. Sosia tells you. Say "Tell Dana yep". It goes, and your typing goes on where it was. With messages set to "always ask", a
   card comes first: click Send.
4. Again, with "In 10 seconds, Dana means Thursday" chosen just before you answer: the card shows it and asks again.
5. In WhatsApp, the same with a chat with yourself.

## Code review — 25 December 2026, against 9e04aec

### Fixes
- [x] [Correctness, Spec] A group with Bob in it could pass for Bob's chat — his name must be the chat's own, not a member's line,
  a sender's or a message's
- [x] [Correctness] The only "Bob…" in sight counted as him — a name that isn't the whole one always asks, whatever the settings
- [x] [Correctness, Spec] "No, Thursday" counted as the "No" already heard — messages are compared whole
- [x] [Correctness, Spec] A message told while the owner was speaking counted as heard — the time is now when they began
- [x] [Correctness] "Let him wait" and "I'll tell him" counted as asking to send — only a request, and only as an answer
- [x] [Spec] With nothing told, the chat wasn't compared with what the model last saw — it is
- [x] [Correctness] New words from the owner after the writing didn't stop the sending — looked at again just before
- [x] [Correctness] Sosia said "Press Return" for a card only a click answers — it says to click it
- [x] [Correctness] Going to look at the chat could pull the owner back — the app is held back only just after Sosia's own acts
- [x] [Correctness, Spec, Standards] With the owner in that app, their input didn't pause Sosia — it does
- [x] [Correctness] A long message was approved with only its beginning shown — 500 characters at most, all on the card
- [x] [Correctness] VoiceOver couldn't click the card — with it on, the keys answer as before
- [x] [Correctness] "Ok, cancel that" after "Ok" wasn't told — only the same message, noticed another way, is held back
- [x] [Correctness, Spec] An app the owner keeps from Sosia could be told of by its notification — looked up by its bare name too
- [x] [Correctness] "Yesterday", a draft, or the owner's own message could be told as news
- [x] [Correctness] Two orders for one person told twice
- [x] [Correctness, Spec] Words left in the field — taken out whatever ends it, or said
- [x] [Correctness] "Nothing was sent" while a slow app might still send — the words are taken out first, then it looks again
- [x] [Correctness] A "never" line on the chat's full name didn't ask
- [x] [Spec] "Sent" could be said because Bob's own message held the word
- [x] [Spec] A message in "Bob's birthday" was told as Bob's
- [x] [Spec] An open app with no window was kept without a word
- [x] [Spec] What Settings, the question and the prompt said of the model and the card
- [x] [Spec] Whole notifications were held to know them again — a number each
- [x] [Standards] What is news is now a type of its own, and tested; one name for the card's kind; shared helpers; dead code

Found by trying it again: messages scrolled up lie above the chat's name, so the name is found by the app's order, not by height.

### Not fixing
- One switch in `TalkWords.taskNewsNote` — the two early returns read more plainly.
- CLAUDE.md's rule on the owner's input names background tasks only — the owner's to word. SPEC §11 has the reply's rule.
