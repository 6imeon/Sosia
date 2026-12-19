# Replies on screen instead of spoken

**Date:** 2026-12-19
**Asked by:** the owner, 19 December 2026: "I like that Skydive is also not a speech mode, so maybe we have an
option to not have speech, or to turn it off. That should make the flow simpler and the actions faster."

## 1. How Skydive replies

Sources: learn.chatgpt.com (Skydive feature page), the help article (help.openai.com/en/articles/20001745), and
press coverage (aichief.com, oodaloop.com).

- It replies with **text, annotations and drawings on screen**. No official page mentions spoken replies. The
  press calls it a "silent partner" that speaks "only through on-screen text bubbles, arrows and highlights".
- The microphone is optional. Setup offers "Continue without voice". ⌘D switches between talking and typing, and a
  microphone icon mutes it.

## 2. What Sosia does now

- Every reply goes through the voice (Phonon, or Apple's voice).
- A note on every turn (`TalkWords.voiceNote`) tells the model its words are spoken.
- Captions show in the island, and in the transcript box when it is open.
- Since plan 15, a command that works ends with a knock and no words.

## 3. What a text mode changes

| | Spoken (now) | On screen |
|---|---|---|
| Reply | voice | the island caption, held long enough to read |
| Time to first word | voice pipeline adds about 0.4–0.55 s | none: words show as they stream |
| A long answer | must be short, because it is heard | can be a little longer, because it is read |
| Interrupting | barge-in fades the voice | nothing to cut |
| The knock | plays | plays: it is a sound, not speech |
| Music | VPIO ducks it while awake (quiet-replies.md §3) | unchanged by this plan |

The speed gain is real but small for commands, which since plan 15 say nothing anyway. It matters for questions,
and for the feel: Sosia stays quiet.

## 4. Design

- **A setting:** "Replies: Spoken / On screen", default Spoken (the owner can change the default).
- **By voice:** a `replies` tool, like `transcript`. "Stop talking", "just show me" or "text only" switch to on
  screen; "talk to me again" switches back. The model calls it only when the user asks. It lasts until changed and
  is saved to the setting, as the transcript setting is.
- **The note per turn** changes with the mode: "Shown on screen, not spoken: the user reads it. Act without
  explaining. Answer in a few short sentences." It sits in the turn, not the system prompt, so the cache stays
  warm.
- **Showing the words:**
  - The reply's words fill the island caption as they stream, as they do now while spoken.
  - When the reply ends, the caption stays until the user speaks again, or for 4 s plus 60 ms per character, at
    most 15 s.
  - The transcript box, when open, keeps them as now.
- **No voice work at all:** the speaker isn't asked for audio, so no text-to-speech runs. The knock still plays
  through the queue.
- **Errors and notices** that are spoken now ("I can't reach Claude…") show the same way.
- **The confirm row's line** ("Press Return to confirm") is shown, not said.

## 5. Not doing

- **Typing to Sosia** (Skydive's ⌘D). Not asked for. It would need a text field in the island, focus handling
  and its own shortcut. Note it for later.
- **Turning the microphone off.** Sosia is voice-in by design. The island's existing mute button stays as it is.
