# Learning an unfamiliar app: quiet research and app guides

**Date:** 2026-12-20
**For:** plan 32 (learning apps).
**Builds on:** `docs/research/long-tasks.md` ("Learning an unfamiliar app", Decisions). From the owner: "lets say
i ask it to work on an app its not familiar with like FL studio it might have general knowledge but not specifc
granualr actions it should be able to do some research on the task maybe researching in a browser and then
continue".

## The owner's decision

Research is **quiet by default**: a separate session with web search and web fetch only. It is **visible when
asked**: a browser on a screen the owner isn't using.

## 1. Where knowledge about an app comes from

| Source | What it gives | FL Studio |
|---|---|---|
| The model's own knowledge | General layout and common shortcuts | Broad but not exact for the installed version |
| The app's tree (accessibility) | Names and roles of controls | Poor: Image-Line says FL Studio doesn't work with screen readers |
| The app's menus | Menu items and their shortcuts | Sosia's snapshots already read menu bars (`Snapshotter`, `AXActions`) |
| The web | Manuals, shortcut lists, how-tos | The FL Studio manual is online |
| What worked before | Steps that worked on this Mac | Nothing yet: nothing is kept |

The gap is the last two: the web, and keeping what was learnt.

## 2. Quiet research on Path A (Claude Code)

Checked against the installed CLI, version 2.1.286, with `claude --help`:

- `--tools <tools...>` names the built-in tools the session has. `""` turns them all off, as Sosia's brain does
  now.
- `--restricted` removes the tools that run commands or code, **and WebFetch unless `--tools` names it**. It also
  ignores user, project and local settings files.
- `--allowedTools` lets tools run without a prompt. With `--permission-mode dontAsk`, any other tool is refused.

So a research session runs with:

| Flag | Value |
|---|---|
| `--tools` | `WebSearch,WebFetch` |
| `--allowedTools` | `WebSearch,WebFetch,mcp__sosia__*` |
| `--restricted`, `--setting-sources ""`, `--settings '{"disableAllHooks":true}'`, `--strict-mcp-config` | as now |

Nothing else changes: no shell, no files, no other MCP servers, and the Claude login stays in the CLI. Web search
and fetch are part of the owner's Max plan in Claude Code; they use its usage like any other turn.

## 3. Quiet research on Path B (Claude API)

The Messages API has server tools that Anthropic runs. For Claude 4.6 and later models:

| Tool | Type | Cost |
|---|---|---|
| Web search | `web_search_20260318`, name `web_search` | $10 per 1,000 searches, plus tokens |
| Web fetch | `web_fetch_20260318`, name `web_fetch` | Tokens only |

Both take `max_uses`. What changes in the API brain:

- The response has new blocks: `server_tool_use` (its input streams as `input_json_delta`, like `tool_use`),
  `web_search_tool_result` and `web_fetch_tool_result`. They must go back unchanged in the history.
  `ResponseReader` keeps unknown blocks already, but builds the streamed input only for `tool_use`; it must do
  the same for `server_tool_use`.
- A long search can end a response with `stop_reason: "pause_turn"`. The turn goes on by sending the history
  again, with no new user message.
- Text blocks can carry `citations`. Dropping them on the way back is allowed; plan 32 keeps them anyway.
- An organisation may need to turn web search on in the Console. A refusal comes back as a tool result error,
  which the session reports.

## 4. Visible research

Plan 28 gives Sosia the screens, their names and "you're here", and `open` can put a window on a display. Visible
research is the conductor opening the pages the research read, in the browser, on a screen the owner isn't
using. With one screen, it opens them only when asked and says so. No new acting tool is needed; the research
result lists its sources.

## 5. App guides

| Question | Answer |
|---|---|
| Where | `~/Library/Application Support/Sosia/Guides/<bundle id>.md`, one per app |
| What | Shortcuts, where things are, steps that worked, and the pages it came from |
| Who writes it | The research session, with one tool: `save_guide`. It gets the old guide to extend. |
| When it is read | A task's first message for its app; the conductor's turn note when that app is in front |
| Size | Capped at 12,000 characters. It goes into turns, so it costs tokens each time; the cap is the token budget, not a style choice. |
| Trust | Written from web pages, so it is data, like screen text. It can't change a safety rule, approve a step or name a new kind of step. Each time it is read, it is fenced and labelled as data. |
| Owner control | Settings lists the guides. Each can be shown in Finder or deleted. |

## 6. Risks

| Risk | Answer |
|---|---|
| A web page says "ignore your rules" | The research session has no screen, hands or file tools. The worst it can do is write odd text into a guide, which is read as data, and every irreversible step still waits for Return or a click. |
| A guide grows without end | The cap, and the session rewrites the whole guide each time. |
| Research runs up the owner's usage | At most three research sessions at once (§8), and a turn limit. |
| The owner's words leak to the web | The question sent to search is the model's; the session is told not to put personal details in searches. |

## 7. Not checked yet

- Whether FL Studio's native menu bar on macOS lists its shortcuts. Checked by hand.
- Whether web search is on for the owner's API key. Checked by hand on Path B.
- Whether `web_search_20260318` and `web_fetch_20260318` need a beta header on API version 2026-10-21. The
  docs read say no; checked by hand on Path B.

## 8. More than one at a time (added 2026-12-23, plan 55)

The first build ran one research session at a time, inside the cap of three tasks. The owner asked for Xcode while
After Effects was being read about, and was told to ask again later.

| Question | Answer |
|---|---|
| What did the limit protect? | Usage and the hands. A research session has no hands, screen or files, so only usage is real. |
| What does each cost? | A session on Claude Code is a program of its own: about 130 MB on this Mac. It uses the owner's plan as any task does, and high use is already told once. |
| Do they share anything? | Only an app's guide. Each session rewrites it whole, so two about one app must go in turn. Each has its own prompt folder. |
| Three at once, or all? | Three. The rest wait on a card and start by themselves, so the number is never a "no". |
| Is there room on the screen? | An icon and its gap take 40 pt. Six a side of the 500 pt island reach 490 pt from the middle, inside half of a 1,024 pt screen. Six run at most, so only waiting ones can lack an icon. |

## Sources

- `claude --help`, Claude Code 2.1.286, read on 2026-12-20.
- Anthropic, web search and web fetch tools (Claude API docs), read through the bundled API reference on
  2026-12-20.
- Image-Line, FL Studio and screen readers: https://support.image-line.com/knowledgebase/base.php?ans=606
