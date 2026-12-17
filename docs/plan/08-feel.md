# Plan 08: feel — make it quick

**Date:** 2026-12-17
**Status:** planned. To be detailed when plans 05 and 06 have produced real timings.
**Based on:** SPEC §9 (targets and the eight tactics) and §13 Phase 4;
`docs/research/claude-code-measurements.md`; `docs/research/claude-code-brain.md` (early start and
provisional turns, open questions 6 and 7).

## Goal

Meet SPEC §9's targets on Path A:

| Target | Median |
|---|---|
| You stop talking → it starts speaking | ≤ 0.8 s with early start |
| You stop talking → first visible action | ≤ 1.5 s |
| You interrupt → it goes quiet | ≤ 0.4 s |
| One accessibility action | ≤ 150 ms |
| One see-then-act step | 1–2 s |

## Design outline

- **Early start:** send the turn when Smart Turn first leans "finished". Until the turn is confirmed, only
  read-only tools run (a provisional turn). If the user carries on, `interrupt` and resend. Count how often
  this happens, because each wasted start costs plan usage.
- **Batching:** the prompt asks for whole sequences, and the model issues several tool calls in one response.
  Measure how many steps a real task takes.
- **Speak and act together:** words before a tool call are flushed at once (from plan 04's chunker). Check it
  in the timings.
- **Attach, don't ask:** every tool result carries a fresh snapshot, and a frame when the tree is thin (from
  plan 06). Measure the tokens per step.
- **Prepare while you talk:** from partial words, preload the named app's tree, and keep the brain process
  warm.
- **Benchmarks (Phase 0 spike 3, about 10 runs per case, on the Max plan; ask the owner first):**
  - time to first word on Opus 5.5 at low effort, Sonnet 5.5 and Haiku 5.5 at low effort;
  - each with a real screenshot and snapshot attached;
  - choose the default model on medians and p95.

## Checklist

- [ ] Timing instrumentation: one `os_signpost` interval per stage (speech end, turn sent, first word, first audio, first action)
- [ ] `sosia-sim` reports voice-to-voice medians from the scenario suite
- [ ] Early start with provisional turns (read-only tools until confirmed), and a count of wasted starts
- [ ] Prompt and tool tweaks for batching; steps per task measured on the five tasks
- [ ] Prepare-while-you-talk: preload the app's tree from partial words
- [ ] Benchmark run (with the owner's OK), the default model chosen, and the results in `docs/research/`
- [ ] Targets table filled in with measured medians
- [ ] Run `sosia-code-review` against this plan; fix the findings or record why not
- [ ] Commit and push
