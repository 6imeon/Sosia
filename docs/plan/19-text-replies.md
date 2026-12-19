# Plan 19: replies on screen instead of spoken

**Date:** 2026-12-19
**Status:** done: reviewed and committed; the by-hand check waits for the owner.
**Based on:** `docs/research/text-replies.md`.

## Goal

An option for Sosia not to speak. Its replies show as words on the island instead, as Skydive's do. The owner can
set it in Settings, or by voice ("stop talking", "just show me", "talk to me again").

**Done means:**

- a Replies setting, Spoken or On screen, saved; default Spoken;
- a `replies` tool the model calls only when the user asks, which also saves the setting;
- On screen:
  - no text-to-speech runs at all;
  - the words stream into the island caption;
  - the caption stays until the user speaks, or for its reading time (4 s + 60 ms per character, at most 15 s);
  - the knock still plays;
- the per-turn note matches the mode;
- notices and errors that are spoken now are shown instead;
- the confirm row's "Press Return" line is shown, not said.

## Left out

- **Typing to Sosia,** and turning the microphone off (research §5).

## Dependencies

None added.

## Steps

1. **`SosiaSettings.replies`:** `spoken` or `onScreen`, decoded with a default as the other settings are.
2. **`TalkWords`:** `screenNote` beside `voiceNote`; the note is chosen per turn.
3. **`Conversation`:**
   - On screen, the brain's text goes to the caption and the transcript, not to `speaker`;
   - the reply still opens and closes on the queue, so the knock and the turn's timing work;
   - `say(…)` for notices shows instead of speaking;
   - barge-in has nothing to cut, but a new turn still clears the caption.
4. **The caption's hold:** the overlay keeps Sosia's last caption for its reading time after the reply ends, then
   clears it. It clears at once when the user starts speaking.
5. **The `replies` tool:** `{mode: "spoken" | "on_screen"}`. It saves the setting and takes effect from the next
   words.
6. **Settings window:** a Replies picker beside Voice.
7. **The prompt:** a `replies` line in "Your tools", like `transcript`.
8. **Tests:**
   - the setting decodes with a default;
   - the note per mode;
   - On screen, no voice call is made and the words reach the caption;
   - the knock still plays;
   - notices are shown;
   - the reading time and its cap;
   - the tool saves the setting.
9. **By hand:** "stop talking", then "what time is it?" (shown, not said), "open Notes" (knock), "talk to me again".

## What changed from the plan, and why

| Plan | Built | Why |
|---|---|---|
| The overlay holds the caption for its reading time | `Conversation` holds it, and clears it only if no other notice replaced it | Only the conversation knows a reply's caption from a notice; it is tested there with a short reading time |
| — | The speaker gains a silent mode (`SpeakQueue.speakWords`) | Words still pass through the queue, so a reply's chunks, marks, end and knock keep their order and timing; only the voice is skipped |
| — | While the words stream, the island says "Working", not "Speaking" | Nothing is spoken; the reply ends as soon as its words are shown |
| A Replies setting, saved | The window's choice applies from the next wake; the tool's applies at once and is saved | As with the pace: the window doesn't reach into a session under way |
| The words stream into the caption | The caption shows the reply's current message: the words since the last tool, or Sosia's own line | The island shows about two lines; the whole turn's words would push the answer's start out of sight |
| — | The on-screen note asks for one or two short sentences, with no markdown | The caption shows about two lines, and markdown would show as symbols |
| — | A notice that comes while a reply shows stays for its reading time, then the reply comes back | Both share the one caption; neither should wipe out the other |
| — | A single word said while an answer shows ("ok") is let go; a stop or pace phrase still counts | With no voice, the listener's two-word rule for cutting in never applies, so "ok" would end the answer |
| — | VoiceOver hears a finished on-screen reply once, whole | The caption is the only way the reply reaches the user |
| No text-to-speech runs at all | None runs for replies; the voice is still readied at launch | So "talk to me again" speaks at once |
| — | The `replies` tool waits for the turn to be confirmed, as a step does | It is saved, so a turn that never happened mustn't change it |
| — | The island's step reads "Going quiet" or "Talking again" | Every tool names its step |

## Checklist

- [x] `SosiaSettings.replies` with a default and a decode test
- [x] `TalkWords.screenNote`; the note follows the mode; test
- [x] Conversation On screen: no voice, words to caption and transcript, knock kept, notices shown; tests
- [x] Caption hold: reading time and cap (tests); cleared when the user's words come, as every notice is (the
      app's existing rule)
- [x] `replies` tool saves the setting; test
- [x] Settings window Replies picker
- [x] Prompt line for `replies`
- [ ] By hand: switch by voice, a question shown, a command knocks, switch back
- [x] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [x] Code review (`sosia-code-review`), fixes, commit, push, roadmap row

## Code review — 19 December 2026, against ffe39c1

### Fixes

- [x] [Correctness] A word said while an on-screen answer streamed ("ok") started a new turn and ended the answer.
      It is let go, as over the voice; stop and pace phrases still count. Shown words also count as heard, so
      speech no longer holds the reply. Test.
- [x] [Correctness] Notices and reply words overwrote each other. A notice over a reply stays for its reading time,
      then the reply comes back and is held as usual. Tests.
- [x] [Correctness, Spec] The caption showed the whole turn, so the answer's start was cut off. It shows the current
      message, and the note asks for one or two short sentences. Test.
- [x] [Correctness, Spec] Asking for a mode the session already had saved nothing, so a mode chosen in the window
      meanwhile won. Each request is saved. Test.
- [x] [Correctness] The tool could change and save the mode in a turn that was never confirmed. It now waits for
      confirmation, and does nothing after Stop. Test.
- [x] [Correctness] Every superseded on-screen turn was logged as a wasted start. The first words shown are marked
      as the turn's first output.
- [x] [Correctness] The cut-off note called shown words unheard. On screen, everything shown counts as heard.
- [x] [Correctness] VoiceOver got no reply on screen. A finished reply is announced once.
- [x] [Spec] Chunks queued before a switch followed the new mode. Each chunk keeps the mode it was queued in.
- [x] [Spec] The record kept the spoken limit's "The rest is on screen." On screen it keeps what was shown.
- [x] [Spec] The window's Replies footnote says when the choice applies.
- [x] [Spec] Tests for the confirm line shown and for words streaming into the caption.
- [x] [Spec] The warm voice, the tool's confirmation, the step labels and the note's wording are in "What changed".
- [x] [Standards] `Replies` renamed `ReplyMode` (and `ReplyModeSetting`): it is a mode, not a list.
- [x] [Standards] `Talk` keeps the setting; `ToolKit` no longer holds it only to hand it back.
- [x] [Standards] One helper for an enum argument (`ToolArgs.required(_:of:)`) and one for its schema
      (`ToolSchemas.oneOf`), used by `pace` and `replies`.
- [x] [Standards] The tool's result and step label live on `ReplyMode`.
- [x] [Standards] `SpeakQueue.speaksWords` is private.
- [x] [Standards] A comment says why the on-screen note keeps the `voice` tag.
- [x] [Standards] `ReplyModeSetting.set` reads plainly.

### Not fixing

- [Correctness] Switching mode mid-reply can show "Speaking" for a moment, or not. The label is put right by the
  next event; a switch mid-reply is rare.
- [Spec] An answer longer than about two lines still loses its start on the island. The note asks for short
  answers, and the transcript box keeps everything. A taller caption is a design change for later.
- [Standards] `ReplyModeSetting` and `PaceSetting` are alike. They differ in what a change does; a shared type
  waits for a third.
- [Standards] The caption's fields are not bundled into a type. They are used only by the six caption functions,
  under one comment.
- [Standards] The tool count in the schema comment and test name. It is how every tool so far has been added.
- [Standards] `saved` keeps its name, to match `PaceSetting.shown`.
- [Standards] Two tests sleep briefly to show that nothing happens. There is no event to wait for when nothing
  should happen.
- [Standards] The `replies` tool saves a setting without asking first. SPEC §11's "settings changes" means settings
  in other apps; this is Sosia's own reversible preference, like the transcript.
