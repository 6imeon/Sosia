# Plan 54: Notes that write themselves

**Date:** 2026-12-23
**Status:** built. Hand tests to do.
**Based on:** `docs/research/writing-notes.md`, `docs/design/notes.html`, `docs/design/notes-card.html`. From the
owner: "could we design something better maybe character by character or word by word? stops the user waiting? …
doesn't degrade the performance also it needs to be smooth"; "push the limits ideally 20x"; and the choice, "let's
do 2c lit edge".

## Goal

A note's first words show almost as soon as the model writes them, on a compact card with a light running round it
until the note is done. Notes stay as smooth as the rest of the overlay.

**Done means:**

- the model can write a note inside its reply, as `<note>its words</note>`, and Sosia shows it as it comes;
- every note, from the tag or the note tool, is the lit card and writes itself;
- Sosia's own part of showing the first words is under 20 ms at the median, measured;
- the words come at a steady pace however unevenly they arrive, and never wait more than about 0.4 s after the last;
- nothing in a note is ever spoken, and Stop removes a note part-written at once.

## Left out

| What | Why |
|---|---|
| Reading the note tool's words as they arrive | It needs a new event in every brain, and a note whose place, colour or font comes after its words. The tag covers the common case. Look again if a model the owner uses won't write the tag. |
| Showing a note before the model starts | There is nothing to show. |
| Dark notes everywhere, like Skydive | The owner hasn't asked for it. A note still picks light or dark from what is behind it (plan 24). |

## Design

| Part | What |
|---|---|
| The tag | `<note at="e14" name="plan" size="small" display="2" sticky="false">`. All optional. A line starting `# ` is a title and one starting `- ` an item, so each is known from its first letter. The words are cut at 600 characters, as the tool's are. |
| Reading it | `NoteTagReader` in `Talk`, between the brain and the narration, so it works with every brain. It splits the reply into words to say and pieces of a note. It holds back only what could still become a tag. A reply or message that ends with the note open closes it. |
| The conversation | A note's pieces go through the same hold as speech: nothing shows while the user speaks again. Written counts as begun. A turn that only wrote a note ends with the knock. A reply that is cut takes its unfinished note with it. When the owner's hand takes over, a note still shows: it is words, not an action. After Stop nothing does. |
| Placing it | The size isn't known yet, so Sosia finds room for a likely one (two lines beside a control, seven otherwise). The card grows down from its top left. If it outgrows its room and would cover something, it is placed again and glides. A short callout that ends smaller than expected moves to its control's side once it is finished. |
| Ready early | The busy map is made as the turn starts, while the model thinks, and used if nothing has been done since. One empty note panel is always kept ready. |
| The card | `NoteCard`, drawn with layers: 17 pt semibold, 12 and 16 pt of padding, 16 pt corners, at most 360 pt wide. Each word is drawn once and only fades and grows into place. |
| Pace | `NotePacer`: faster the more words wait, 60 to 230 letters a second; what is left when the note ends takes 0.42 s at most. Only whole words show. Each is laid out 16 letters ahead, so the card is there first. |
| The light | A comet in the orb's colours round the outside of the card, once every 1.5 s. It fades over 0.7 s when the note is done. |
| Reduce Motion | Words fade in, the card doesn't spring, and there is no light. |
| What the model hears | A tagged note has no tool result. Its id, and anything wrong with its attributes, goes with the next result, and the next turn's note lists it. `name` lets the same turn change it. |
| Benchmark tooling | `bench_notes.py` needs the real tool list. The `ToolListExport` test writes it from the code, on one line; it replaces `extract_tools.py`, which read the Swift source as text. |

**Measured** (`docs/research/writing-notes.md` §3a): Sosia's part went from about 246 ms to about 2 ms. On Opus the
first word comes about 1.9 s after the question, where the note came at about 2.9 s. Opus sends its first letters,
then pauses about 0.4 s, which Sosia can't shorten; Sonnet doesn't.

Safety (SPEC §11): only the model's own reply is read for the tag, never screen text. The note tool's rules hold: no
passwords, codes or card details. A card being written takes no clicks. It is on the overlay, out of Sosia's own
captures. Nothing shows after Stop.

## Checklist

- [x] `NoteTagReader`, with tests that cut the reply at every place
- [x] Conversation: hold, knock, cut and timing
- [x] Host: open, write, close and cut a note; the busy map made early
- [x] Overlay: `NoteText`, `NotePacer`, `NoteCard`, the spare panel, growing and placing again
- [x] The note tool's notes use the card
- [x] Reduce Motion, Increase Contrast, VoiceOver
- [x] `system.md` and the note tool's description
- [x] The benchmark, with the real prompt: speed, and how often each model uses the tag
- [x] Sosia's own time measured
- [x] SPEC, format, lint, tests twice, build
- [x] Code review

## Check by hand

1. "Put up a note with three tips for tidying my desk." A small lit card appears and writes itself. The light goes
   when it is done. Nothing is read out.
2. "Put a note by the search field saying what it does." The card stands near it, with a line.
3. "Compare tea and coffee in a note." The title is bold and the items line up.
4. Ask for a long note and press Esc twice while it is being written. It goes at once.
5. Hover over a finished note and click ×.
6. Turn on Reduce Motion in System Settings and ask for a note: no light, no springing.
7. With replies on screen, ask about something in the front window.

## Code review — 2026-12-23, against ae76908

### Fixes

- [x] [Correctness, Spec] A reply cut between a note's last words and its end left the note lit for good, and a held
  note could show after a newer question — a cut always reaches a note that is out, and held pieces are checked one
  by one.
- [x] [Correctness] A note was lost when the owner's hand took over — only Stop blocks it.
- [x] [Correctness] A debug build crashed on scripts such as Tamil and Khmer — letters are counted as Swift counts
  them.
- [x] [Correctness] A note's window could reach on to the next screen — it stays on its own.
- [x] [Correctness] More words at the end of a right-to-left or unspaced line blinked it away — only its picture
  changes.
- [x] [Correctness] A note made smaller to fit wrote itself again — the words already up stay up.
- [x] [Correctness] The time of a turn's last step was wrong when it ended on a note.
- [x] [Correctness] Words added to a finished note came at the old note's closing speed — they have their own. The
  first fix was not enough; the new test caught it.
- [x] [Correctness] A note placed where the screen has since changed could be out of sight — it is placed again.
- [x] [Correctness, Spec] The busy map made early outlived `wait_for_user` — it is dropped there too.
- [x] [Spec] A finished short callout stayed below its control — it moves to the side.
- [x] [Spec] Wrong attributes on a tag were ignored in silence — the model is told.
- [x] [Spec] The light had colours of its own — they are mixed from the orb's.
- [x] [Spec] VoiceOver read the `#` and `-` marks — it reads the words.
- [x] [Spec] The prompt and the note tool's description disagreed on when to use which.
- [x] [Standards] Names, comments, repeated code and missing tests, 13 in all.

### Not fixing

- [Standards] `Overlay` and `SosiaToolHost` each hold the state of a note being written — a type of its own would
  need most of what they already hold. Look again if a second thing is ever written this way.
- [Standards] The screen has four closures for a written note where one would do — they match the four things the
  overlay does.
- [Standards] Short names and tuples in the benchmark script — it is a measuring tool.
- [Spec] A few small extras the plan didn't ask for — they do no harm.
