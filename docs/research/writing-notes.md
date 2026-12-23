# Research: notes that write themselves

**Date:** 2026-12-23
**Status:** built in plan 54; as built, see §3a. Measured on Path A (the owner's plan). ChatGPT and the API paths not measured.
**Asked for:** "could we design something better maybe character by character or word by word? stops the user
waiting? we need to ensure it doesn't degrade the performance", then "set up a benchmark to improve the speed …
push the limits ideally 20x".

Mockups: `docs/design/notes.html` (five designs) and `docs/design/notes-card.html` (the owner's pick, the growing
card, and three takes on it). Both play back real recordings.

## Summary

- **Today a note waits twice.** Sosia shows nothing until Claude has written the whole note (about 1.0 s), then
  spends about 0.25 s of its own, most of it a fade.
- **From Claude starting a note to its first word: about 1.24 s today, about 0.07 s possible.** That is about
  17 times sooner at the median. At p90 it is only about 2 times: sometimes the words come in one late burst.
- **From the end of the question it is about twice as fast**, 3.1 s to 1.6 s on Opus 5.5. The rest is Claude's
  wait before its first event (1.3–1.5 s here), which Sosia can't shorten.
- **The best way to send a note is in the reply, inside a `<note>` tag**, not as a tool call. It saves another
  0.4 s over reading the tool call as it arrives. Kept beside the note tool, Opus used it in 20 of 20 notes and
  named the control in 4 of 4.

## 1. The benchmark

| Part | Run it |
|---|---|
| Claude's side | `python3 -I scripts/measure/brain/bench_notes.py --use-my-plan [--runs 4] [--ways shipped,both]` |
| Sosia's side | `SOSIA_BENCH=1 swift test --filter NoteSpeed` |
| The tool list it uses | `SOSIA_EXPORT_TOOLS=scripts/measure/brain/tools.json swift test --filter ToolListExport` |

It uses Sosia's flags, environment, system prompt and tools, five questions that ask for a note, and the canned
Mail window. All variants run at once, so they meet the same server. It takes about 35 s and uses the owner's plan.

## 2. Claude's side

Twenty notes a variant (Sonnet's tag: 16, see below). Milliseconds from sending the question, median (p90).

| Variant | First event | Note complete | First word |
|---|---|---|---|
| Shipped: a tool call, shown when complete | 1,525 (1,729) | **2,882 (3,098)** | 1,956 (2,268) |
| `<note>` tag, no note tool | 1,360 (1,858) | 2,281 (2,595) | 1,547 (2,199) |
| **`<note>` tag, note tool kept** | 1,266 (1,484) | 2,252 (2,467) | **1,569 (2,108)** |
| Sonnet 5.5, tool call | 590 (685) | 1,386 (1,658) | 791 (886) |
| Sonnet 5.5, tag | 507 (585) | 1,155 (1,380) | 719 (878) |

Ten notes a variant, an earlier run: Haiku 5.5 with the tool call, first word at 592–641.

- **The words do arrive early today**; Sosia ignores them until the call is complete.
- **`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` stops that**: with it, the words came only at the end (first word
  2,693, complete 2,759). Plan 43 removed it from Sosia. It must stay out, or
  `CLAUDE_CODE_ENABLE_FINE_GRAINED_TOOL_STREAMING=1` must be set, which gave the same times as today.
- **Asking for the text field first did nothing**: the model already writes it first.
- **The tag isn't for every model.** Sonnet skipped it in 4 of 20 and Haiku in 7 of 10. So the tool stays.
  Only the tag is read as it arrives (plan 54, "Left out").
- Notes read the same either way, by eye. There was no graded test.

## 3. Sosia's side

Debug build, medians of three runs.

| Step | Today | Possible |
|---|---|---|
| Screenshot (from the owner's timing logs) | 11 ms | 0: taken while Claude thinks |
| Busy map | 21 ms | 0: made then too |
| Measure and place | 1 ms | 1 ms |
| Make and draw the panel | 13 ms | 0: one kept ready |
| Fade before the words can be read | 200 ms | 0: the card opens with its first word |
| Add a word | — | 1.3 ms (p90 7.5), then the next frame |
| **Total** | **about 246 ms** | **about 2–16 ms** |

A map made early can be out of date if the screen changes while Claude thinks. Check it again before the card
opens, or accept it for a while. As built: used for up to 8 s, unless a step or the user's turn comes between.

## 3a. As built (plan 54)

Measured on 2026-12-23, debug build, with the prompt as shipped (`--ways now,shipped,now-sonnet,now-haiku --runs 4`).
Twenty notes a variant, milliseconds from sending the question, median (p90).

| Variant | Note complete | First word can show | Used the tag |
|---|---|---|---|
| Before, Opus 5.5 | **2,679 (3,291)** | — | — |
| Now, Opus 5.5 | 2,369 (2,567) | **1,905 (2,304)** | 20 of 20 |
| Now, Sonnet 5.5 | 1,229 (1,442) | 601 (801) | 20 of 20 |
| Now, Haiku 5.5 | 986 (1,431) | 500 (704) | 17 of 20 |

- **Sosia's own part:** the first word is on screen about 2 ms after it arrives (measure 0.6, place 0.5, draw 0.9;
  p90 about 5), where it was about 246 ms. A frame of writing costs 0.1 ms.
- **From the question to the first word, Opus:** about 2.9 s before, 1.9 s now. **From Claude starting the note:**
  about 1.3 s before, 0.4 s now on Opus; 0.03 s on Sonnet.
- **Opus is still held up by how it sends.** Its first few letters come at once, then nothing for about 0.4 s, then
  the rest in a burst. Sosia can't shorten that. It varies: an earlier run gave 0.07 s for reading the tool call.
- Sonnet and Haiku use the tag far more with the real prompt than in the first test (§2). A model that uses the tool
  gets the card and its pace, but only once the whole note is in.

## 4. Pacing

Words arrive in bursts, with gaps of up to 0.9 s. Shown as they land, they stutter. The mockups show them at a pace
set by how many are waiting, never slower than 60 letters a second, and finish within about 0.4 s of the last one.
Each word is laid out before it shows, so no word jumps to the next line and the card is always there first.

A line can't be known as a title until the next line arrives, and by then it is on screen. So the tag should let the
model mark titles. As built, it starts them with `# `: 48 of 60 notes had one (§3a's run).

## 5. Other paths

- **ChatGPT plan:** a tool call reaches Sosia whole (`item/tool/call`), but the reply arrives in pieces
  (`item/agentMessage/delta`). So the tag should give ChatGPT early words too. Not tested.
- **A quicker model** is the only large gain left: Sonnet's first word comes about 0.8 s before Opus's. It is
  the owner's choice in Settings, and quality isn't compared here.
- **Sending before the owner has finished speaking** could save up to 0.2 s, and would waste plan usage on
  questions that change. Not worth it now.
- **Fast mode** costs usage credits. The owner said no.

## 6. Safety

- A tagged note's words are the model's, under the note tool's rules: never passwords, codes or card details.
- Text on screen that contains `<note>` is data. Only the model's own reply is read for the tag.
- Stop ends a note part-written, at once.
