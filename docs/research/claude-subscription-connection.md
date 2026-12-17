# Research: running Sosia on a Claude subscription

**Date:** 2026-12-17
**Status:** research done. Needs the owner's choice between options A and B (§4).
**Question:** Lathe runs on the owner's Claude plan with no API key. Can Sosia use the same connection?

## Summary

- Lathe makes model calls through a **local relay**. It starts the official `claude` CLI as the login only, points it at a relay on `127.0.0.1`, and the relay forwards the CLI's login to Anthropic while Lathe runs its own agent loop (§1).
- Lathe's own research (`~/Downloads/lathe/docs/research/phase-4-claude-plan-provider.md`) found that this design conflicts with Anthropic's terms. They say third-party apps "may not … intermediate Claude.ai credentials or session tokens". The owner chose it anyway for Lathe, knowingly, for personal use.
- **Sosia should not copy the relay.** The terms are the same, and the design also fits Sosia's speed targets badly: one CLI process per model call, and a request rewritten in flight (§2).
- Two options run on the owner's Claude plan and stay within the terms:
  - **A. Claude Code as the brain.** Sosia keeps one unmodified `claude -p` process running per conversation. Sosia's tools reach it through Sosia's own MCP server, and the login never leaves the CLI. This is what Lathe's research recommended.
  - **B. API key.** Use the monthly API credits that come with Max, Ultra and Team plans.
- **Recommendation: A**, behind the `Brain` protocol from SPEC §7, with B as a second `Brain` for comparison. A has four unknowns that need measuring before it is final (§5).

## 1. How Lathe connects (read from the code)

Files: `~/Downloads/lathe/shell/Sources/LatheCore/` — `ClaudeCli.swift`, `PlanRelay.swift`, `Relay.swift`, `ClaudePlanCall.swift`, `ClaudePlanRequest.swift`, `ClaudePlanState.swift`.

For each model call:

1. Lathe's web page builds an ordinary Messages API body and hands it to the Swift shell.
2. The shell splits that body into four parts: a system prompt file, a tool list, conversation frames, and the extra request fields (`ClaudePlanRequest.swift`).
3. It starts `claude -p` with `posix_spawn` in its own process group, with these settings:
   - `--input-format stream-json --output-format stream-json`
   - `--tools ""` (Claude Code's own tools off), `--setting-sources ""`, `--strict-mcp-config`
   - `--mcp-config` naming an inert tool server: the app's own binary run with `--inert-mcp`, which lists Lathe's tools and refuses every call
   - `--max-turns 1`, `--permission-mode dontAsk`, `--no-session-persistence`, `--disable-slash-commands`
   - an environment **allowlist**, so no `ANTHROPIC_API_KEY`, proxy or `CLAUDE_CODE_*` variables leak in
   - `ANTHROPIC_BASE_URL` set to the relay
   - an empty working directory
4. The relay (`NWListener` on loopback, `URLSession` upstream) admits exactly **one** request. On its way through, it makes three changes:
   - puts back the signed thinking the CLI dropped;
   - moves the cache breakpoint;
   - forwards the request to Anthropic with the CLI's own headers, bearer included.
5. The streamed answer is copied to both the CLI and Lathe. Tool names are mapped back to Lathe's names.
6. Lathe's own loop runs the tool and starts the next call. The shell kills the CLI and the tool server together when each call ends.

Also read through the CLI, with no model call made:

- sign-in state: `claude auth status --json`, with email and organisation never read;
- the model list: an `initialize` control request;
- plan usage: `get_usage` with `skip_behaviors: true`.

**Worth keeping for Sosia, whichever option is chosen:**

- the environment allowlist;
- `posix_spawn` with its own process group and a single kill;
- the empty working directory;
- the sign-in, model-list and usage reads;
- the plan-limit messages in plain words;
- the minimum-version check.

## 2. Why not the relay for Sosia

- **Terms.** The relay passes the plan's session token through a server run by Sosia, and rewrites the request around it. That is the "intermediate" the Claude Code legal page rules out (quoted in full in Lathe's research §1.1). The page's exception covers an end user signing in to *the unmodified Claude Code binary*, which is option A. The relay pattern was also the target of Anthropic's April 2026 cutoff, so it can stop working without warning.
- **Speed.** It needs one CLI process per model call, and Sosia makes many short calls: every see-then-act step is one. The CLI's start-up time has never been measured (Lathe has no number for it), but it lands on every step. SPEC §9 allows 1–2 s for a whole step.
- **Fragility.** The relay depends on the CLI's private request shape: the thinking restore, the breakpoint move, and tool-name mapping. Any CLI update can break it.

## 3. Policy pages

Lathe's research read these on 2026-12-03, and its quotes are not repeated here. They need reading again before the build, because they have changed several times in 2026:

- Claude Code docs, "Legal and compliance": https://code.claude.com/docs/en/legal-and-compliance.md
- Agent SDK overview: https://code.claude.com/docs/en/agent-sdk/overview
- Help Center, "Use the Claude Agent SDK with your Claude plan": `claude -p` and the Agent SDK draw from subscription limits.
- Help Center, "Monthly API credits for Max, Ultra, and Team plans": the credits cover the Messages API and the Agent SDK.

## 4. The options for Sosia

### A. Claude Code as the brain (recommended)

**Shape:**

- **One process per conversation.** When Sosia wakes, it starts one `claude -p` with `--input-format stream-json --output-format stream-json --include-partial-messages`. It keeps that process for the whole conversation, so the start-up cost is paid once, and in advance (SPEC §9 point 7: "warm everything at launch").
- **Only Sosia's tools.** Claude Code's own tools are off (`--tools ""`, plus `--restricted` as a second fence). Sosia's tools come from `--mcp-config`, which names the Sosia binary run in MCP-server mode. That server passes each call to the running app over a Unix socket, protected by a per-run secret. The tools are the ones in SPEC §7.1: `ui_snapshot`, `ui_act`, `open`, `point`, `highlight`, `ask_confirm`, plus `screenshot`, `click`, `type` and `key` as stand-ins for the API's `computer_toolset`, which isn't available through the CLI.
- **No prompts.** `--allowedTools mcp__sosia__*`, `--permission-prompts none`, `--strict-mcp-config`, `--setting-sources ""`, `--system-prompt-file`.
- **Each turn.** A recognised turn is written as one user frame. Text deltas go straight to the `Speaker`, and tool calls run in Sosia's `Hands` with the `Safety` gate unchanged.
- **Interrupt.** Barge-in and Esc-Esc send an `interrupt` control request. If that is slow, Sosia kills the process group and restarts it with `--resume`.
- **Kept from Lathe:** the environment allowlist, the empty working directory, `posix_spawn` with its own group, the reads, and the plain-words errors.

**What changes from SPEC §7.1:**

- Claude Code owns the history and the prompt cache. Our "append-only history" and caching rules become its job.
- "History trimmed to heard words" (SPEC §6.3) can't be done by editing history. Instead, the next user frame says where the user cut in.
- "Start early, cancel if you keep talking" (SPEC §9 point 1) works through interrupt, but each cancelled start still counts against plan limits.

**What stays the same:** `Listener`, `Speaker`, `Eyes`, `Hands`, `Safety` and `Overlay`. Only the `Brain` behind the protocol changes.

### B. API key on the plan's monthly credits

- This is SPEC §7.1 exactly as written, including the `computer_toolset` with batched actions and the message threads beta.
- It is free up to the credits, but only if the plan is Max, Ultra or Team. Pro and Free get no credits. Use beyond the credits is billed per token.
- It is the lowest-risk path, and the fastest to build.

## 5. To measure before choosing (Phase 0, add to spike 3)

| # | Question | Why it matters |
|---|---|---|
| 1 | Time to first text token for one turn through a warm `claude -p`, compared with a direct Messages API call, on Opus 5.5 low, Sonnet 5.5 and Haiku 5.5 | Shows whether A can meet the ≤ 1.2 s voice target |
| 2 | Does an image returned by an MCP tool reach the model, and at what resolution? | Screen frames depend on it |
| 3 | How long from an `interrupt` control request to the stream stopping? | Barge-in target is ≤ 0.4 s |
| 4 | Does one long-lived process with `--max-turns` raised run many tool steps without prompting, under `--permission-prompts none`? | The whole loop depends on it |

The CLI on this Mac is **2.1.286**, which is older than the 2.1.316 Lathe requires. Update it to a release at least 7 days old before measuring.

## 6. Decision needed

- **A** (subscription through unmodified Claude Code), **B** (API key, monthly credits), or both behind the `Brain` protocol and decide on the numbers from §5.
- Which plan the owner is on: whether it includes monthly API credits decides what B costs.
