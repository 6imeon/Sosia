# Plan 19: replies on screen instead of spoken

**Date:** 2026-12-19
**Status:** planned.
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

## Checklist

- [ ] `SosiaSettings.replies` with a default and a decode test
- [ ] `TalkWords.screenNote`; the note follows the mode; test
- [ ] Conversation On screen: no voice, words to caption and transcript, knock kept, notices shown; tests
- [ ] Caption hold: reading time, cap, cleared when the user speaks; tests
- [ ] `replies` tool saves the setting; test
- [ ] Settings window Replies picker
- [ ] Prompt line for `replies`
- [ ] By hand: switch by voice, a question shown, a command knocks, switch back
- [ ] `swift format`, `scripts/lint.sh`, `swift test` twice, `scripts/build-app.sh`
- [ ] Code review (`sosia-code-review`), fixes, commit, push, roadmap row
