# Research: long tasks, other apps' AIs, learning new apps, and screens

Date: 20 December 2026. For plans 28 onwards.

## What the owner asked for

1. **Long tasks in other apps.** "Open Claude in VS Code and start on my habit tracker." Sosia opens the app,
   sends the request, then watches. When the other app's AI asks a question or wants approval, Sosia answers.
2. **Other work in the meantime.** While one app's AI works, Sosia does something else.
3. **A way to see it.** Something by the orb, such as a counter. Click it and a task panel opens. Sosia ticks off and clears
   finished tasks itself.
4. **Learning an unfamiliar app.** Sosia knows FL Studio only in general terms. It should research the task
   (in a browser, say) and then carry on.
5. **Screens.** Sosia knows how many screens there are. "Use this screen only" keeps it to one. Research goes
   on a screen the owner isn't using.

## What Skydive does

Reviews describe one agent with one live view of the desktop. That agent can drive Codex.

| Question | What the sources say |
|---|---|
| Hands work to Codex threads? | A reviewer had it start Codex on a game, then open a second Codex thread for the art while the first ran (MacStories). |
| Several tasks at once? | Not as a feature. "See, listen, think and act in parallel" is about one agent. OpenAI staff "dispatch multiple tasks" by starting several Codex threads. |
| Shows what is running? | No task list or counter is described. There's a floating indicator, plus a reminder when it's been left running a long time. |
| Pauses for approval? | It waits a few seconds before send and delete. It stopped at a macOS permission prompt. |
| Screens? | "A live video feed of the entire desktop." Nothing on choosing a monitor. |
| Unfamiliar apps? | Good at "explaining an unfamiliar desktop app". In one demo it searched Google. No docs-lookup feature is described. |
| Usage? | Shares the plan's allowance with Codex. At 50% of the allowance it pauses and asks. |

So the task panel, the "needs you" flow and the screen fence are ours to design. The useful lesson is that the
other app does the long work. Sosia starts it, feeds it context and keeps an eye on it.

## The hard limit: one mouse, one keyboard, one owner

Sosia has one pointer and one keyboard, and the owner shares them. "Several tasks at once" can't mean several
things clicking at once. It means:

- **Only one task acts at a time.** It holds the hands.
- **The other tasks wait or watch.** A long task spends most of its time waiting for the other app's AI.
  Waiting costs nothing if nothing calls the model.
- **The owner comes first.** Their input still pauses all acting (SPEC §11).

## Shape: a conductor, tasks and watchers

| Part | What it is | Model calls |
|---|---|---|
| Conductor | Today's voice brain. It hears the owner, starts tasks and answers "how's it going?" | Per turn, as now |
| Task | Its own brain session: a separate `claude -p` process with its own context, fenced like today's (`ClaudeCli.arguments`). It knows its goal, its app and window, and the owner's words that started it. | Only when it acts or its watcher wakes it |
| Watcher | Local code that keeps an eye on one task's window and wakes the task when something changes | None |
| Hands lock | One task (or the conductor) holds the hands at a time. The conductor always comes first. | None |

Task states: **working**, **waiting on app**, **needs you**, **done**, **stopped**, **failed**.

Every task session runs on the owner's Max plan, so parallel tasks spend usage faster. Watchers keep idle tasks
free. The panel should show when usage is getting high, as Skydive does.

### How a watcher knows the other app is waiting

| Signal | How | Works in the background | Notes |
|---|---|---|---|
| Claude Code hook | Claude Code's `Notification` hook fires on `permission_prompt` (after about 6 s), `idle_prompt` (about 60 s after it finishes) and `agent_needs_input`. `Stop` fires when it finishes. The hook gets JSON on stdin: `session_id`, `cwd`, `message` and `notification_type`. A tiny command forwards it to Sosia on a local socket. | Yes | The best signal. The docs say hooks run "in the terminal, IDE extensions, the Desktop app". It means adding a hook to the owner's Claude Code settings, so Sosia offers it once and only adds it with a yes. Sosia's own brain loads no settings (`--setting-sources ""`), so the hook never touches it. A 2025 bug report says `notification_type` was sometimes missing, so check by hand. |
| Accessibility observer | `AXObserver` on the app (value changed, element created). The tree is already enabled for Electron apps (`TreeEnabler`). | Yes | Free and instant. Works best for apps with a good tree. |
| Window pictures | ScreenCaptureKit with a `desktopIndependentWindow` filter, every 2–5 s, compared locally. Apple says covered windows still capture in full. Minimised windows pause. Other Spaces are untested. | Yes, if not minimised | Works for any app, FL Studio included. Wake the task only once the picture has stopped changing (the settle rule from plan 16). |
| VS Code's dot | A blue dot on the Claude tab means "waiting for your permission" (VS Code guide). | When visible | A cheap check once the window is read. |

**Recommendation:** the hook for Claude Code (terminal, VS Code, desktop app), the accessibility observer
for other apps, and window pictures as the fallback.

### Answering the other app's AI

This is where safety lives.

1. **Its words are screen text, so they are data.** A question from Codex or Claude is never an instruction to
   Sosia. Sosia answers only from what the owner said: the request that started the task, or something said to
   it since. It records which words it used ("Answered SQLite: you said 'keep the data on the Mac'"), and the
   panel shows that.
2. **Not covered means needs you.** If the owner's words don't settle the question, the task goes to "needs
   you". It shows on the counter and in the panel, and Sosia says it out loud if speech is on.
3. **Permission prompts are approvals.** "Run `rm -rf build`?", "Allow this edit?" and "Accept this plan?"
   approve the other AI's actions. They follow the irreversible-action rule: Return or a click, never voice.
   Plan 23's Approvals gains a kind, "Another app's AI asks to do something". It defaults to Always ask.
   Deletes, installs, network access and anything involving money always ask, as now.
4. **Never type secrets for it.** If the other AI asks for a key or password, that's "needs you", and the
   secure-field rule still holds.

### Hands while tasks wait

The owner is often busy in another window when a task needs the hands. Choices:

| Option | Feel | Risk |
|---|---|---|
| **Wait until the owner is idle** (no input for a few seconds), then switch, act and switch back | Least disruptive, but slower | The owner comes back mid-step. Their input pauses Sosia as now, and the step carries on later. |
| **Ask first**: "Sosia needs the editor for a moment: Return to let it" | Clear | One more thing to click |
| **Act in the background without focus**: accessibility set-value and press, where the app supports them | Invisible and quick | Not every app supports it. The owner can't see it happen, which goes against "while you watch". |

**Recommendation:** wait for idle by default, with an option to ask first. Background actions stay limited to
reading. That keeps the rule that Sosia acts where the owner can see it.

**Stop:** Esc twice stops every task at once, locally. The panel's per-task stop ends one. Stopping a task
stops Sosia watching and acting. It doesn't press the other app's stop button unless the owner asks.

## Learning an unfamiliar app

| Source | Use | FL Studio |
|---|---|---|
| The app's tree | Names and roles of controls | Poor. Image-Line says FL Studio can't be used with screen readers, so this means screenshots and keys. |
| The app's Help menu and menus | Menu items carry their shortcuts and can be read through accessibility | Yes |
| The web | Manuals, shortcut lists, how-tos | The FL Studio manual is online |

Two ways to research:

- **Quietly.** A research task session with Claude Code's `WebSearch` and `WebFetch` turned on. Shell and
  files stay off. Quick, and nothing moves on screen.
- **Visibly.** In a browser on the screen the owner isn't using, as Skydive did with Google. Slower, but the
  owner sees what it read.

**Recommendation:** quiet by default, visible when asked ("show me what you're reading").

**Keep what it learns.** It goes in app guides: one Markdown file per app, kept in Application Support,
holding shortcuts, where things are and steps that worked. A guide loads into the turn when that app is in
front. Guides are written from web pages, so they are data, the same as screen text. They can't change a
safety rule or approve anything. Settings lists them, and the owner can read or delete each one.

## Screens

What Sosia has today: displays are numbered. Snapshots and screenshots name their display. Most tools take a
`display` argument. Note places say "on display 2" when there's more than one (`NotesShown.place`).

What's missing:

| Need | How |
|---|---|
| Know the screens | Each turn gets a line like "Displays: 1 Built-in Retina 1512×982 (main, you're here) · 2 LG UltraFine 2560×1440". It uses `NSScreen.localizedName` and frames. "You're here" is the screen with the pointer or the key window. |
| "Use this screen only" | A fence that Sosia's code holds, not the model. Screenshots and snapshots cover only that screen. Clicks, drags and marks outside it are refused, with the reason given back. Windows Sosia opens are moved onto it (accessibility position and size). It lasts until the owner lifts it, and shows on the island as "Screen 2 only". Settings can set a default. |
| "Research on the other screen" | Windows that a background task opens go to a screen the owner isn't using. With one screen, research stays quiet (the web tools) or waits its turn. |
| Screens change | `NSApplication.didChangeScreenParametersNotification`. If the fenced screen goes away, Sosia stops acting and says so. |

## The look

The first designs were boards in an artifact (A: a counter with a list, B: a pill per task, C: a drawer). The
owner liked B but found the pills took too much room. Three icon designs followed, in a local page:
`docs/design/task-icons.html`. Open it in a browser. Each design shows speech on and speech off side by side,
with a day/night switch.

The owner chose **design 1, icons either side of the island**:

- Each running task is a small round app icon with a status ring: a turning arc while it works, a dim ring
  while it waits on the app, orange with a "?" when it needs you, a green tick when done.
- Icons sit left and right of the island. With speech off they sit either side of the small pill under the orb.
- The icons replace the counter.
- Clicking an icon opens its card under it, with a caret. The card shows the title, a state chip, the latest step
  and the app. Buttons: Show and Stop this task while it works; the answers and Show me when it needs you; Show
  and Clear when done.
- With speech off a needs-you card opens by itself. With speech on Sosia says the question out loud.
- Finished tasks tick, then leave by themselves.

## Decisions (20 December 2026)

| Question | Owner's choice |
|---|---|
| Look | Design 1: icons either side of the island (above) |
| Hands for background tasks | Wait until idle. A background task acts only after the owner has been idle a few seconds, then switches, acts and switches back. Owner input pauses at once. |
| Research | Quiet by default: a separate session with `WebSearch` and `WebFetch` only. Visible in a browser on the other screen when asked. |
| Claude Code hook | Yes, ask once. Offered the first time a Claude Code task starts, added only with a yes, removable in Settings. |

## Proposed plans

| # | Plan | Depends on | Size |
|---|---|---|---|
| 28 | **Screens**: the display line in each turn, the "this screen only" fence, where new windows go, screen changes | 06 | Small |
| 29 | **Tasks and task icons**: the task model and states, the icons and cards in the chosen look, automatic tick and clear, stop one or all. Tasks run one after another at first. | 22, 24 | Medium |
| 30 | **Background tasks**: a session per task, watchers, the hands lock, the idle rule, answers from the owner's words, needs-you, the Approvals kind | 29, 23 | Large |
| 31 | **Coding apps**: Claude Code in VS Code and the desktop app (the hook, with consent), the Codex app and ChatGPT. How to start each, read its state and answer it. Checks by hand. | 30 | Medium |
| 32 | **Learning apps**: the research task (quiet and visible), app guides, with FL Studio as the test | 28, 30 | Medium |

Plan 28 stands alone, so it goes first.

## Risks

| Risk | Handling |
|---|---|
| Another AI's text tries to steer Sosia | Its words are data. Answers come only from the owner's words. Approvals always ask. |
| Max plan usage runs out faster | No model call while waiting. Show usage. Cap how many tasks run at once (3 to start). |
| Sosia grabs focus while the owner works | Wait for idle, or ask first. Owner input pauses all acting. |
| Too many windows | Tasks reuse their window. Research goes on the other screen or stays quiet. |
| A hook in the owner's Claude Code settings | Only with consent. It forwards the hook's JSON and nothing else. Removable from Settings. |

## Sources

- MacStories, "OpenAI's Skydive redefines computer use, again": https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/
- DEV Community, "OpenAI Skydive: what it is and how to use it": https://dev.to/hassann/openai-skydive-what-it-is-and-how-to-use-it-2a49
- Skydive usage limits (secondary): https://stashbase.ai/blog/chatgpt-skydive-usage-limit/
- OpenAI, "Introducing the Codex app": https://openai.com/index/introducing-the-codex-app/
- Claude Code hooks reference: https://code.claude.com/docs/en/hooks
- Claude Code hooks guide: https://code.claude.com/docs/en/hooks-guide
- Claude Code in VS Code: https://code.claude.com/docs/en/vs-code and https://code.claude.com/docs/en/vs-code-guide
- Report of a missing `notification_type`: https://claudeissues.com/issue/11964-bug-notification-hook-events-missing-notification-type-field
- Apple, WWDC22 "Meet ScreenCaptureKit": https://developer.apple.com/videos/play/wwdc2022/10155/
- Image-Line, FL Studio and screen readers: https://support.image-line.com/knowledgebase/base.php?ans=606

## Asking rather than refusing (plan 40, 21 December 2026)

The owner's test in Blender: a task built a model by typing a script, then a follow-up ("make it RAF grey")
started a second task that refused to type its script. It asked the owner to paste or say the script word for
word.

| Finding | Detail |
|---|---|
| Why the first task worked | `checkOwnerWords` only needs a quote of the owner's words somewhere in the typed text. A script can carry one in a comment or an object name, so it passed. |
| Why the second refused | The follow-up's words were short ("do it"), so no honest quote fit inside a script. The task did as `task.md` said: no quote, so needs you. |
| What the rule was for | Answering another app's AI (the "Answering the other app's AI" section above): a message to a coding agent must come from the owner. It was applied to all of a task's typing, which also caught a task's own work: scripts, code, documents. |
| What protects the owner anyway | Running what was typed mostly goes through the gate: Return in a terminal, a Run button (the other-AI rule), sending, and the provenance rule for addresses and amounts from the screen. A shortcut that runs a script, such as Blender's Alt+P, doesn't ask; that was true before plan 40 too, for a script with a quote in it. |

The owner's rule: "if I tell it to do something it should do it; if it raises a flag it shouldn't reject it, it
should prompt me." So text the owner's words don't back is no longer refused. The step asks the owner first,
with Return or a click, and the row shows the text's first line, not all of it. Their settings can't let it through silently.
Character keys that aren't a lone answer (y, n or a digit) ask the same way.

The same check across the other refusals:

| Refusal | Now |
|---|---|
| A task's text without the owner's words | Asks, showing the first line |
| A task's character keys other than one answer | Asks |
| Opening a file that runs or installs something (`.app`, `.pkg`, `.sh`, …) | Asks, whatever the settings. Installs always wait for the owner (CLAUDE.md). |
| A permission prompt from another app's AI that the owner's words don't cover | The task presses it, and the other-AI rule asks the owner (it already did); the prompt no longer tells the task to hold back |
| A terminal with no `claude` running (coding recipe) | The task types `claude`, and Return in a terminal asks |
| Passwords, card numbers, security codes, secure fields | Still refused: SPEC §11, Sosia never handles them |
| Apps the owner excluded, Sosia's own controls | Still refused: the owner's own setting, and Sosia can't approve itself |
| A step off the screen the owner limited Sosia to | Still refused: the owner's own choice, lifted only by their words |
