# Plan 56: Replies where there's room

**Date:** 2026-12-23
**Status:** built. Hand tests to do.
**Based on:** `docs/research/reply-box.md`, `docs/design/reply-box.html` (the bar), `docs/design/reply-ideas.html` and
`docs/design/reply-notes.html` (the reply). From the owner: "sometimes it'll respond to something and keep working and
then will pop up the same message over and over"; "remove the 2 arrows that show it being on fastest"; "lets go with
18"; "ensure that it also has the fastest response like we did with notes … try get 20x if possible".

## Goal

With replies on screen, a reply is a note that opens in an empty part of the screen. A spark leaves the orb, flies
there and opens into it. The bar under the orb stays small. Each message shows once.

**Done means:**

- a reply opens as a lit note near the bar, in quiet space, and never moves the bar;
- a message that has gone never comes back, whatever notices come and go;
- the bar is the dark "Lit edge" pill, with the sound wave while Sosia listens and no word or sign for the pace;
- Sosia's own part of showing a reply's first word is 20 times faster than before, measured the same way;
- nothing a reply waits for is an animation.

## Left out

| What | Why |
|---|---|
| The five takes on 18 | The owner chose the original. They stay in `docs/design/reply-notes.html`. |
| Showing words held between steps sooner | After a tool, words wait until the next tool drops them or the reply ends (plan 33). That held 35 of 251 timed turns with tools, by 0.6 s at the median. Shown at once, half of what the owner read would be narration that vanishes. |
| The model's own wait | From question to first word it is 0.5 to 1.9 s by model (`docs/research/writing-notes.md` §3a). Sosia can't shorten it. |
| Dragging a reply | Notes don't drag either. |

## Design

| Part | What |
|---|---|
| Why messages came back | The reply and the notices shared one caption. "Using your pointer" covered the reply on each step, and the reply came back when it had been read, again and again. |
| Two channels | `Update.reply` carries the reply's message: its number, its words, whether it is finished and whether it asks. `Update.notice` carries notices only. Neither covers the other, so nothing needs to come back. |
| A message's life | It ends when a tool starts, when Sosia's own line has been said, or with the reply. Its reading time starts then, even while Sosia works on. Once gone, its words are behind the point where the next message starts, so it can't be shown again. |
| What stays | A question at the end of a turn stays until the owner speaks; noise brings it back, as before. Words before `wait_for_user` stay until the wait ends. |
| Notices | They stay in the small card under the bar. "Using your pointer" shows once a turn, or once a minute at most for background tasks, and goes when read, as task news does. The rest stay until the owner speaks, and come back after one that goes by itself. |
| The reply's note | `ReplyNote`: one panel like a note's, but not a mark. The model isn't told of it, "clear the notes" leaves it, and it doesn't count towards the four. × closes it, and that message stays closed. Notes and the reply keep clear of each other, and of what marks point at. |
| Its place | On the bar's screen, in the quietest space near the bar, from the busy map made as the turn starts and again after a step. No map is made of a screen the owner has kept Sosia off, nor after Stop. It is found while the model thinks. If the words come first, the map gets 0.3 s at most; without one the note opens under the bar. The next message in a turn rewrites the note where it is. |
| The spark | It leaves on the reply's first letters, before there is a whole word. 0.3 s, drawn by the compositor: a glowing head, and a tail that is one line, so it stays smooth on a long flight. The note opens on its first whole word, even if the spark is still on its way. When the reply goes, the note shrinks and the spark flies home. |
| The light | It runs round the pill while Sosia thinks or works, then round the note while the reply is written. A question's note keeps a steady blue edge. |
| The pill | 32 pt high, solid near-black, a hairline edge, 13 pt words, 24 pt buttons. Status words: Listening, Thinking or the step, Replying, Your turn, Muted. The microphone is amber while muted. |
| One bar | The pill is the island whether replies are spoken or on screen. At first the plan kept the old wide bar for spoken replies; the owner speaks with Sosia that way, and so saw none of the new design. The wide bar, its timer and its caption row are gone. The island widens only for a question waiting for Return, and then says "Waiting for you". Notices go in the card under it in both. |
| The wave | Five blue bars. They follow the microphone while Sosia listens, ripple gently when the room is quiet, and follow Sosia's own voice while it speaks. They lie flat and grey while it thinks, writes a reply or is muted. |
| Long replies | Up to 1,200 letters in the note; before, 8 lines. Reading time is capped at 30 s, not 15. |
| Reduce Motion | No spark, light or ripple; the note fades. |

Safety (SPEC §11): the note is on the overlay, out of Sosia's own captures. It takes clicks only when notes do, so
none of Sosia's own clicks can land on it. Stop clears it at once. A confirm is still answered only in its own row.

## Measured

One reply's first word, from Sosia having it to the screen having it (`Tests/OverlayTests/ReplySpeedTests.swift`).
Debug build, six runs over two sittings: the range of the medians, and of the 90th percentiles in brackets.

| | Before: the card | Now: the note |
|---|---|---|
| First word on screen | 3.3 to 4.6 ms (5 to 8), then a 260 ms fade: about 264 ms until it is fully there | 2.4 to 2.9 ms (4 to 5), fully there |
| Half visible, as an eye might read it | about 38 ms | 2.4 to 2.9 ms |
| First word, with a map but no room found yet | | 3.2 to 5.0 ms (5 to 6) |
| A few more words taken in | 2.6 to 3.7 ms | 1.1 to 1.2 ms |

So the full word is there about 100 times sooner, and about 14 times sooner than a half-faded one. The goal of 20 is
met for the full word and missed for the half-faded one. Most of the gain is the fade that has gone; the work itself is
a little under twice as fast.

These are good cases. If the words come before the screen's map is ready, the note can wait up to 0.3 s for it. A reply
after a step isn't timed here. "More words" is Sosia's work only: the words then fade in one by one.

The first try took 14 to 20 ms. Three things brought it down:

- the room is found while the model thinks, not when its words come;
- the spare panel is already on screen, empty, so the window server has nothing to bring up;
- the note is sent to the screen before the spark and the pill are touched.

After a step the screen has changed, so the map is made again 0.3 s after the last step, while the model thinks.

What the owner feels is still mostly the model: 0.5 to 1.9 s from question to first word. That hasn't changed.

## Checklist

- [x] Today's reply measured
- [x] Conversation: `Update.reply`, each message once, reading time from its end
- [x] Notices: once a turn for the pointer, and self-clearing
- [x] `ReplyNote`: place, open, write, rewrite, close, leave
- [x] The spark, there and home
- [x] The busy map ready for replies, with a cap
- [x] The pill: new look, light, words; no pace tag
- [x] The wave
- [x] Reduce Motion, Increase Contrast, VoiceOver
- [x] The debug story shows a reply
- [x] Measured again, the same way
- [x] SPEC, prompt words, format, lint, tests twice, build
- [x] Looked at on the screen, light and dark
- [x] Code review
- [x] The same bar with replies spoken

## Check by hand

1. With replies on screen, ask "What's the capital of Peru?" A spark leaves the orb and a note writes itself in an
   empty part of the screen. It goes after a few seconds and the spark flies home.
2. Ask for something with several steps, such as a drawing in a whiteboard app. Each message shows once. "Using your
   pointer" shows once.
3. Say nothing, then talk: the wave ripples, then follows your voice. Mute: it goes flat, the
   bar says "Muted" and the microphone turns amber.
   With replies spoken the bar is the same, and the wave follows Sosia's voice.
4. Say "go faster". The pointer speeds up and the bar shows no sign of it.
5. Get Sosia to ask something. The note keeps a blue edge, the bar says "Your turn", and it stays until you answer.
6. Close a reply with ×. It doesn't come back.
7. Press Esc twice while a reply is being written. It goes at once.
8. Turn on Reduce Motion and ask again: no spark, no light.

## Code review — 2026-12-23, against 22c3d36

### Fixes

- [x] [Correctness] A screen the owner has kept Sosia off was pictured to find room for a reply. `busyMap(of:)` now
  refuses it. Tested.
- [x] [Correctness] A map could be made after Stop. Checked before and after the wait. Tested.
- [x] [Correctness] Words before a mark and then `wait_for_user` could go while the owner was still doing the step. A
  wait now stops their reading time. Tested.
- [x] [Correctness] A notice that stays was lost when "Using your pointer" covered it. It comes back. Tested.
- [x] [Correctness] A background task's pointer notice showed once and never again, or on each step. Now once a minute at
  most. Tested.
- [x] [Correctness] "OK" said just after a reply had gone started a new turn. It is let go, as while the reply shows.
- [x] [Correctness] A question could be brought back by noise as the next turn started, or be left up by a steer.
- [x] [Correctness] The next message, or a longer one, could open over a note. The map is kept with the note and its
  room checked again. Tested.
- [x] [Correctness] A late map could place a reply that had gone or changed. Looks are counted. Tested.
- [x] [Correctness] Notes opened to clicks between Sosia's own pointer move and its click.
- [x] [Correctness] The pill's light stopped for good if its window went away and came back.
- [x] [Spec] The pill said "Replying" while it was hearing the owner, and "Listening" while muted. Tested.
- [x] [Spec] A question's edge was lost with Increase Contrast, and VoiceOver didn't say it was a question.
- [x] [Spec] The spark's tail broke into dots on a long flight. It is one line now.
- [x] [Spec] "Measured" gave the best case as the only one.
- [x] [Standards] Old words about captions and cards in the tool list, README and comments; the pill's light in a file of
  its own; long lines.

### Not fixing

- `setWriting` and `writeReply` measure in the same order: joined, they would need a flag for each difference.
- The two reading timers in `Conversation`: one is for the reply, one for notices, and they end differently.
- `forReply` in the note's room: one flag is clearer than a second copy of the function.
- The size of `Overlay.swift`, and members opened up for `ReplyNote.swift`: splitting it is a job of its own.
- `NoteCard.edge` is read only by a test: it is how the question's edge is tested.
