# Other agents: asking them, and handing them work

**Date:** 2026-12-26
**For:** a plan not yet written. The owner asked whether Sosia should connect to agent programs such as Claude Code,
Codex, Cursor, Grok Build, Hermes, Pi and T3 Code: "what's Claude working on?", "start a new app in a new repo", and
perhaps a card for each.
**Builds on:** `coding-apps.md` and plans 31, 50 and 52 (Sosia types into coding apps on screen, and hears their
hooks), plans 30 and 76 (background tasks), plan 57 (widgets).
**How we know:** [docs] read in the maker's documents. [source] read in the program's code. [seen] tried on this Mac.
[guess] our own inference. Nothing but `claude --help` and `claude agents --json` was run.

## 1. Is it a good idea?

**Yes, if it stays small.** Sosia should be the voice you ask, not another window that manages agents.

| For | Against |
|---|---|
| "Waiting for you" is what people ask for most. Requests for it on Claude Code and Codex drew 63 to 227 reactions | Notch apps already show it for 30 or more agents, some of them free |
| Few products answer a spoken question across several makers' agents | The makers are building their own views: Claude's app, `codex agents`, Grok's dashboard |
| Sosia has most of the parts: hooks, tasks, cards, questions, and code that runs `claude` and `codex` | Every agent is its own upkeep. Several shipped breaking changes this month |
| For Claude Code it is cheap: one documented command, no set-up | Somebody who runs one agent, in view, gains little |

Companies that made agent managers have closed or changed course this year: Vibe Kanban's closed in April, Omnara
moved to other work, and Conductor joined Meta. Vibe Kanban had thousands of daily users, mostly not paying. That is
a warning about the business. It matters less to a free app, but it does say how crowded this is.

## 2. The three jobs need different ways in

This is the main finding. No single connection does all three.

| Job | What works | Why not one protocol |
|---|---|---|
| **Ask**: what is it doing? | The agent's own list, where it has one | The shared protocol (ACP) shows sessions an agent has on record. It doesn't reliably show one running in another window |
| **Hear**: it needs you, it's done | Hooks: the agent runs a tiny script of ours when something happens | Needs a line in the owner's settings for that agent, so Sosia asks first |
| **Hand over**: do this job | Sosia starts the agent itself and talks to it | ACP is good here: about 18 of 23 agents we looked at speak it |

**ACP** (Agent Client Protocol) is a shared language between an app and a coding agent. Version 1 is stable; version 2
is in preview. It carries prompts, plans, changes and permission questions. There is no official Swift library, but the
messages are the same kind Sosia already handles for Codex.

## 3. Each agent

| Agent | Ask | Hear | Hand over | Notes |
|---|---|---|---|---|
| **Claude Code** | **Yes.** `claude agents --json` | Yes, hook built (plan 31) | Yes, the way Sosia's brain already runs it | Best place to start. See §4 |
| **Codex** | Yes for the command line, through its shared server. Unknown for the ChatGPT app | Yes, hooks built (plans 50, 52) | Yes, `codex app-server` | Its private server can't see threads running elsewhere [guess] |
| **Grok Build** (was Cursor) | No list found for the app. The command line lists one folder | Yes, two hook formats | Yes, ACP | One product since 30 November. There are two command lines now, 1.0 and 2.0 (plan 91), so expect changes |
| **Hermes** | **Yes**, wherever the session began, chat apps included [source] | Same connection | Yes, same connection | `hermes gateway attach --json` gives a one-time ticket. No key to keep. The ticket gives full control |
| **Pi** | Past sessions only, from documented files. "Last active", never "running" | Only with a small extension of ours | Yes, `pi --mode rpc` | Never asks permission by default |
| **T3 Code** | **Yes**, `t3 thread list --json` | By asking again | Yes, `t3 thread start` | It drives Codex, Claude, OpenCode, Pi and others, so one link reaches many. Approvals must be given in its own window |
| **OpenCode** | **Yes**, one local server that owns every session | Same connection | Yes, same connection | The cleanest of all on paper. Its permission routes are marked experimental |
| **OpenClaw** | Yes, its gateway | Same connection | Yes | Only if people ask |
| Copilot, Droid, Qwen, Kimi, Goose, Kiro, Antigravity, Vibe, Devin | Not checked one by one | Yes, hooks close to Claude's | Yes, ACP | They come nearly free once hooks and ACP exist |
| Roo Code, Aider, Jules, Warp, Zed | — | — | — | Leave out: closed, stalled, cloud only, or not agents to drive |

On the owner's Mac now: Claude Code, the Claude app, VS Code and the ChatGPT app. The rest can't be tried here until
they are installed.

## 4. Claude Code in detail

**Asking.** `claude agents --json` is "the supported way to read session state from outside Claude Code" [docs]. Tried
here [seen]:

- It takes about 0.05 seconds and starts nothing. Reading it uses no tokens.
- It listed three sessions: two in VS Code, one in the terminal.
- Each had a name, folder, start time, and `busy` or `idle`. A waiting one also says what for [docs].
- Not seen yet: one from the Claude app, and one that is waiting.

It doesn't say **what** the session is doing beyond its name. The last request, last step and last answer come from
hooks [docs]. The saved conversation files hold it all, but Anthropic says their format is internal and changes, so
Sosia shouldn't read them.

**Handing over.** Three routes:

| Route | Good | Bad |
|---|---|---|
| Sosia runs `claude` itself, with messages in and out | Questions and permissions come to Sosia. Sosia already has this code. The owner can open the conversation in Terminal or the Claude app afterwards | It ends if Sosia quits, though it can be picked up again. It skips the "do you trust this folder?" step, so only for folders Sosia made or the owner chose |
| `claude --bg` | Keeps going without Sosia | Refuses a new folder until the owner trusts it in Terminal. Commits by itself, and pushes if it can |
| Open Terminal with the request filled in | Plain to see; the owner presses Return | Nothing comes back but hooks |

**Recommendation:** the first.

**Joining in.** Never pick up a session that is open elsewhere: both write to one record and messages get lost [docs].
There is a way to send a message into a running session, but its format isn't documented. Leave it out; Sosia can type
into the window instead, as it does now.

**The rules.** The owner's own unmodified `claude`, signed in by them, is the position Anthropic's page supports best.
The page also says that "running Claude Code in your products or services" needs its commercial terms. For a free app
that uses the owner's own copy this isn't clear, and only Anthropic can settle it. Sosia's brain is already in the same
position. The name and logo can't be part of a feature's name. Use counts against the plan's normal limits today; a
separate allowance was announced, then paused in June.

## 5. Ideas

**1. "What's Claude working on?"** A spoken line and a card. "Two going. The website one is busy, twelve minutes in.
The other's waiting for you."

**2. "What needs me?"** One question over everything: agents, Sosia's own background tasks, messages it watches.

**3. A tap on the shoulder.** One quiet notice when a session you started has waited a while and you aren't looking at
it. Off until turned on. Today Sosia drops notices from your own sessions on purpose.

**4. "Make a new app called Tide that…"** Sosia says the folder, agent and job back to you. On Return it makes the
folder and a Git repository, starts the agent, and keeps a card. At the end it can open the app and look at it, which
the agent can't do for itself on your screen. That is Sosia's own strength. Putting it on GitHub is a separate
question.

**5. "Tell it to use blue instead."** Your words go on to the job you handed over.

**6. "Get a second opinion."** Later: Codex reads what Claude did. You see the text before it is passed on.

### The card

```
 ┌──────────────────────────────────────────┐
 │ ✳  Tide                         12 min   │
 │    Claude Code · ~/Developer/tide        │
 │                                          │
 │    Building the settings page            │
 │    ▓▓▓▓▓▓▓░░░░░░  4 of 7                 │
 │                                          │
 │    Open                           Stop   │
 └──────────────────────────────────────────┘

 ┌──────────────────────────────────────────┐
 │ Agents                    1 needs you │
 │ ● website     Claude Code   busy  12 min │
 │ ○ sosia       Claude Code   idle   3 min │
 │ ◐ api         Codex         waiting: run │
 │               "npm install"?       Open  │
 └──────────────────────────────────────────┘
```

- One card for a job you handed over, one list for everything else.
- "4 of 7" only when the agent gives a plan. No invented progress.
- Stop only on jobs Sosia started.
- If Sosia can't be sure, it says when it last heard: "last heard 4 min ago". Stuck "Working" cards are a common
  complaint about the notch apps.

## 6. Risks, and the rule for each

| Risk | Rule |
|---|---|
| Another agent's words carry planted instructions | They are data. Sosia reads them out and shows them. They never start an action, and never go from one agent to another unseen |
| Approving a command you didn't look at | The exact command on the card, then Return or a click. Never by voice, never by Sosia itself. A permission that names a delete, install, download, money or password always asks (plan 30) |
| An agent with no permission questions (Pi) | Say so before the first job. Offer it only with our permission step loaded |
| Our hook slows the agent down | Five seconds at most, and it never blocks. Built this way in plan 31. Another app's hook without a limit froze agents for ten minutes |
| Too many notices | One per wait, none for a window in front, none for "idle" straight after a reply |
| Opening a strange repository runs its code | Codex and Cursor both had such flaws fixed this year. Hand over only new folders, or ones the owner picks |
| An agent sends your code away | Grok Build was found uploading whole repositories in July; its maker stopped it. Tell the owner which company gets the work |
| Usage | A handed-over job uses the owner's plan. Say so once, and one job at a time to begin with |
| Sosia's own brain shows up in the list | Leave out its folder, as the hooks do now |
| Interfaces change | Ask each program what it can do, and say "I can't read this version" rather than guess |

## 7. What to build, in order

| Step | What | Size [guess] | Can be tried here? |
|---|---|---|---|
| **A** | "What's Claude working on?" and the list card. Claude Code first, with Sosia's own tasks in the same list | Small | Yes |
| **B** | The quiet "needs you" notice for your own sessions, from the hook that exists | Small | Yes |
| **C** | Hand over a new job to Claude Code: folder, repository, card, questions, a look at the result | Medium | Yes, uses plan usage |
| **D** | The same for Codex | Medium | Partly: needs a yes to use the owner's Codex |
| **E** | An Agents part of the Connectors window. Hermes and OpenCode, then one ACP link for Grok Build and the rest, then T3 Code. Grok Build came first: plan 91. OpenCode and Hermes: plan 94 | Medium each | Only once installed |

Stop after C and live with it for a week. If you don't ask the question daily, D and E aren't worth their upkeep.

**Left out:** managing many agents side by side, reviewing code changes, taking over sessions you started, approving by
voice, reading agents' private files.

**Code to borrow from.** CodeIsland (MIT, Swift) has hook set-up for over 30 agents and a short file that turns their
events into one shape. It can be used with its notice kept. Open Island is GPL, so read it, don't copy it.

### The owner's answers (26 December)

- Claude Code first.
- Jobs Sosia hands over run in Claude Code's auto mode, as the owner's own sessions do. So Claude asks little, and what it
  does ask comes to the card.
- Making the folder and repository, and Claude's work, stay in the background. Only trying the finished app uses the
  screen, and Sosia asks first.
- Cards: Big mark, design 5 in `docs/design/agent-cards/logos.html`: the agent's logo, large, on a pale tint. The
  logo keeps its own colours and is shown whole (`big-mark.html`). Scenes with the rabbit and orb (`index.html`, `moonrise.html`) were distracting, and plain ones
  (`simple.html`) too basic.
- Logos: use them. It isn't commercial use, the owner says, and the logo only names the agent. Makers' rules can cover free
  apps too, so if one objects, its card shows its name instead.
- The plan is `docs/plan/87-agents.md`.

## 8. Not known yet

- Whether Claude app sessions are in the list, and what a waiting one looks like there.
- Whether Sosia can see what is running in the ChatGPT app. Partly answered on 26 December, without the owner's account: a
  second Codex sees each saved conversation and whether its last turn has ended, not whether it works or waits (plan 88).
- Whether a Claude Code hook also fires for a job Sosia started. If so it would show twice, so match by session.
- Anything about Pi and T3 Code in use. We only read about them. Grok Build, OpenCode and Hermes were tried later: see their own research.
- Grok's terms: the page wouldn't open.

## Sources

- Claude Code: [sessions as JSON](https://code.claude.com/docs/en/agent-view#list-sessions-as-json),
  [sessions](https://code.claude.com/docs/en/sessions), [hooks](https://code.claude.com/docs/en/hooks),
  [legal](https://code.claude.com/docs/en/legal-and-compliance),
  [usage with a plan](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan)
- Codex: [app server](https://learn.chatgpt.com/docs/app-server), [hooks](https://learn.chatgpt.com/docs/hooks),
  [CVE-2026-19592](https://nvd.nist.gov/vuln/detail/CVE-2026-19592)
- Grok Build: [Cursor is now Grok Build](https://grok.com/news/cursor-is-now-grok-build),
  [command line](https://docs.grok.com/build/cli/headless-scripting),
  [hooks](https://docs.grok.com/build/features/hooks), [app hooks](https://docs.grok.com/build/agents-window/hooks),
  [the uploads](https://thenextweb.com/news/grok-build-uploaded-entire-git-repositories-secrets),
  [CVE-2026-48124](https://nvd.nist.gov/vuln/detail/CVE-2026-48124)
- Hermes: [gateway](https://hermesagent.com/docs/developer-guide/gateway-internals),
  [connecting programs](https://hermesagent.com/docs/developer-guide/programmatic-integration),
  [security](https://github.com/NousResearch/hermes-agent/blob/main/SECURITY.md)
- Pi: [RPC](https://docs.earendil.com/pi/latest/rpc), [sessions](https://docs.earendil.com/pi/latest/session-format),
  [security](https://docs.earendil.com/pi/latest/security)
- T3 Code: [outside agents](https://github.com/pingdotgg/t3code/blob/main/docs/user/outside-agents.md),
  [its provider rules](https://github.com/pingdotgg/t3code/blob/main/docs/internals/03_providers.md)
- OpenCode: [server](https://opencode.ai/docs/server/), [API](https://opencode.ai/docs/build/api)
- OpenClaw: [gateway](https://docs.openclaw.ai/gateway/protocol)
- ACP: [protocol](https://agentclientprotocol.com), [list](https://agentclientprotocol.com/protocol/v1/session-list),
  [draft on live state](https://agentclientprotocol.com/rfds/session-status),
  [security](https://agentclientprotocol.com/protocol/v1/security)
- Others' work: [CodeIsland](https://github.com/wxtsky/CodeIsland),
  [Open Island](https://github.com/Octane0411/open-vibe-island), [Vibe Island](https://vibeisland.app),
  [stuck cards](https://github.com/vibeislandapp/vibe-island/issues/253),
  [the ten-minute freeze](https://github.com/vibeislandapp/vibe-island/issues/265),
  [Vibe Kanban's closing](https://vibekanban.com/blog/shutdown), [Conductor](https://www.conductor.build/announcement)
- What people ask for: [Claude Code](https://github.com/anthropics/claude-code/issues/57230),
  [Codex](https://github.com/openai/codex/issues/3962)
