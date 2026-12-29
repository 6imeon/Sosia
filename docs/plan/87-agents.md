# Plan 87: what's Claude working on?

**Date:** 2026-12-26
**Goal:** Ask "what's Claude working on?" and get an answer and a card. Say "make a new app called Tide that shows the
tide times", press Return, and get on with something else while Claude Code builds it.
**Based on:** `docs/research/agent-harnesses.md`, steps A to C, and `docs/design/agent-cards/logos.html`, design 5.

**The owner's decisions, 26 December:** Claude Code first. Jobs handed over run in its auto mode. The folder, the
repository and the work stay in the background. The card is Big mark: the agent's logo, large, on a pale tint of its
colour. The logo keeps its own look: never recoloured, never cropped.

## Design

### The card

| Decision | Choice | Why |
|---|---|---|
| Look | Design 5, Big mark, as redrawn in `docs/design/agent-cards/big-mark.html`. Amber all over when there is a question | The owner's choice. One picture, and the rest small |
| Four faces | List, working, question, done | As drawn |
| Movement | Only when a step ends or the state changes. Nothing loops | Earlier drawings were distracting |
| "4 of 7" | Only for a job Sosia handed over, and only once Claude has made a list of steps. Otherwise the time alone | No invented progress |
| Night | The same card with a deep tint and pale words, and the same logo. An agent whose logo is black gets a dimmed grey card instead | A black logo can't be seen on a dark card, and it isn't to be recoloured |
| Logo | Whole, in its maker's own colours, on every face, amber and night too. Claude's now, with a line in the notices. Codex's without its white tile. Other agents' logos come with those agents | It names the agent. It isn't part of Sosia's name, icon or a feature's name |
| Where | Beside the island, with the task cards. The list closes like a widget; a job's card can shrink to an icon | A job can last half an hour |

### A. Asking

| Decision | Choice | Why |
|---|---|---|
| Where it comes from | `claude agents --json` | The documented way. 0.05 seconds, no tokens |
| When | Only when the owner asks, and every few seconds while the list is open | Nothing runs otherwise |
| What is shown | The session's name or folder, where it runs (VS Code, Terminal), busy, waiting or idle, and how long | All it says |
| Sosia's own | Its background tasks and handed-over jobs are in the same list. Its brain's sessions are left out | One answer to "what's going on?" |
| "Open" | Brings that session's app to the front, at its window if one has the folder's name | |
| What the model gets | The same few facts, fenced as data | Names and folders are other people's words (SPEC §11) |
| Can't read it | "I can't read this version of Claude Code", with its number | Better than a guess |
| Never | Reading the saved conversations in `~/.claude` | Private, and their format changes |

### B. "Claude needs you"

| Decision | Choice | Why |
|---|---|---|
| What | One quiet amber card when a session the owner started waits for an answer | Today those notices are dropped |
| Off until | Turned on in Settings, beside the hook's own row | Not everybody wants it |
| When | After 20 seconds of waiting, and not when that window is in front | Most are answered at once |
| How often | Once a wait. None for "idle" after a reply | |
| Aloud | No. The card, and the sound Sosia's own tasks use | It may be a meeting |
| Buttons | "Open" only | Sosia doesn't answer for the owner in their own session |

### C. Handing over

| Decision | Choice | Why |
|---|---|---|
| How | Sosia runs the owner's own `claude`, messages in and out, as its brain does. A second set of flags beside the brain's | The code is there. The brain's flags turn every tool off; this one needs them |
| First | A card with the name, the folder and the job in the owner's words. Return or a click starts it, never the voice | It spends the plan's usage and makes files |
| The first time | The card also says the work counts against the Claude plan | |
| Folder | `~/Developer/<name>`; another place can be picked in Settings. Never one that already exists | Claude skips its "do you trust this folder?" step when run this way, so only folders Sosia just made |
| Repository | `git init`, here only. Nothing goes to GitHub | GitHub is a question of its own, for later |
| Auto mode | `--permission-mode auto`. What it still asks comes to the card, with the exact command, for a click | The owner's choice |
| The owner's own set-up | Their Claude Code settings and `CLAUDE.md` load, as in their own sessions | It is their Claude at work. The brain's stay shut out |
| What Claude is told | The owner's words, then: list the steps first, keep to this folder, don't push or publish, say how to run it | The list gives "4 of 7" |
| "Tell it to use blue" | The owner's words go on to the job | |
| How many | One at a time (more since plan 104) | Usage. More after a week of use, if missed |
| Stop | On the card: that job. Esc twice: everything, this too (since plan 104 it asks about the jobs). The files stay, and "Carry on" picks it up | SPEC §11 |
| Sosia quits | The job ends. The next start offers "Carry on" | Only the name, folder, session's number and, since plan 104, the count of tokens are kept, in a file the owner can read and delete |
| Shown twice | A job's own hook notices are matched by session and dropped | |
| Done | "Claude says all 9 tests pass": its words, as its words | Sosia hasn't checked |
| "Try it for me" | Sosia opens the app and looks at it, on the screen. The click is the yes | The only part that uses the screen |
| "Open in Claude" | Once the job has ended, `claude --resume` in Terminal | Two at once on one session lose messages |
| Login | Stays in `claude`. No `ANTHROPIC_*` variables | SPEC §11 |
| Dependencies | None | |

**Left out:** Codex (now plan 88) and the rest (step E); existing projects; GitHub; more than one job;
joining a session the owner has open; answering by voice; reviewing code.

**What the owner takes on:** in auto mode Claude runs commands on this Mac without asking about each, as it does in the
owner's own sessions. It isn't shut inside the folder: being told to keep to it is not a lock.

## Found out first

Six short sessions in throwaway folders, 26 December, Claude Code 2.1.354, with only the variables Sosia would pass on.

- [x] **Questions reach Sosia**, but only with `--permission-prompt-tool stdio`. Without it Claude has no question tool, and
  asks in its last words instead. They come as `can_use_tool` for `AskUserQuestion`, with the choices; the answer goes
  back in `updatedInput.answers`.
- [x] **Steps** come as `TaskCreate` and `TaskUpdate`, with a name, often a form for the card ("Writing b.txt"), and a
  state. Claude has these only when `--tools` names them.
- [x] **The owner's hooks run** for a job started this way. So Sosia drops notices with the job's own session number.
- [x] **`git` and `swift` are found; `node` and `npm` aren't.** The owner's login shell finds them. Sosia asks it for its
  `PATH` once, before the first job.
- [x] **The list** shows a job as `busy`, then `waiting` with "input needed" while a question is open.
- [x] **Carrying on** with `--resume` after a sudden end works. The steps and their states are kept.
- [ ] A permission question in auto mode: not seen. Claude did all it was told to, a `sudo` and a change to its own settings
  file among them (the `sudo` failed: no password could be typed). Built from the documents, and handled if one comes.
- [ ] The Claude app's sessions in the list. To see when the owner has one open.

What changed in the design because of it:

- **The owner's connectors stay out of a job** (`--strict-mcp-config`). Four came along by themselves, mail among them. A
  job that builds an app doesn't need them.
- **Names on commits.** With no name set in Git, commits get the Mac's account name and computer name. A new repository
  then gets a plain one of its own, "Me" at `me@localhost`, so neither leaks if it is published later.

What changed while building it:

- **A job is a task on the board.** It uses the task icons, the news ("needs you", "done") and the `task` tool, so telling
  and stopping it work as they do for Sosia's own tasks. Only the card is its own.
- **The sound is one soft bell.** Sosia's own tasks have none of their own.
- **"Try it for me" opens the app or page itself**, from the click, and Sosia then tries it. Finding neither, Sosia works out
  how it is run, and opening it may ask.
- **After Sosia restarts there is no count of steps**, as it doesn't keep Claude's words. The time starts again too.
- **A job stopped before Claude had begun starts afresh**, with the same words.
- **Stop ends everything the job started**, also what a shell left running. After a good end, what is running stays: a
  website it made may be served from there.
- **Text size is fixed**, as on Sosia's other cards.
- **Where the code is.** What is about the agents is in `Features/Coding`, and the run is in `Features/Jobs`, as a job is a
  task on that board.
- **"Your Claude plan" is on the starting card every time**, not only the first. It is one short line.
- **The job on the starting card** is what the model passes on, shown whole. Words that came from the screen say so.
- **Said words answer a question the job asks, never a permission.** That takes a click.
- **A command too long for the card is refused**, and Claude is told to use shorter steps. The owner must see all of what
  they allow.
- **× closes the card; "Clear" takes the job away.** The files stay either way.
- **Carrying on asks again** when it is said. The card's own button doesn't: the click is the yes.
- **"Is it in front?"** When the window titles don't tell, no card comes: better quiet than wrong. A question is watched for
  half an hour.

## Checklist

### The card
- [x] Night version drawn and agreed, 26 December
- [x] The card's four faces, day and night, with Claude's shape and its notice
- [x] Long names, long questions, VoiceOver, less movement. Larger text isn't done: see above
- [x] Pictures of every face looked at

### A. Asking
- [x] Reading `claude agents --json`: a missing program, an old version, odd or empty answers, slow answers
- [x] Where each session runs
- [x] The `agents` tool, its words in the prompt
- [x] Sosia's own tasks in the answer; its brain left out
- [x] The list card, and "Open". A click on a row opens it, and the row says so under the pointer. How long a session has
  been open is only in the spoken answer: beside "Busy" it read as how long it had been busy. The card goes after a minute
  and a half, like a widget; one the owner moved goes after ten minutes, as each look starts a program

### B. "Claude needs you"
- [x] The setting, off at first, counting at once
- [x] The wait, the window in front, once a wait
- [x] The card, and taken away when the question is answered elsewhere

### C. Handing over
- [x] The flags and variables for a job, apart from the brain's, with tests that hold the brain's shut
- [x] The folder: safe names, never an existing one, `git init`
- [x] The starting card: Return or a click only
- [x] The session: steps, questions, permissions, passing words on, the end, errors, the plan's limit reached
- [x] Stop on the card, Esc twice, quitting, "Carry on"
- [x] Done: "Try it for me", "Show folder", "Open in Claude"
- [x] Settings: where new projects go

### All of it
- [x] Tests with a pretend `claude`; none starts a real session
- [x] `ArchitectureTests`, SPEC (§7, §8, §11), README, notices, roadmap, changelog
- [x] Review, and its fixes

## Check by hand

1. "What's Claude working on?" with sessions in VS Code and Terminal. Are they all there, and is each state right?
2. "Open" on each. The right window?
3. Turn on "Claude needs you", and leave a question waiting. One card, after 20 seconds, and none with the window in front?
4. "Make a new app called Tide that shows the tide times." Does it wait for Return? Can you work while it does?
5. "Tell it to use blue." Does it?
6. Esc twice half way, then "Carry on".
7. "Try it for me".
8. "What's Claude working on?" with only a job handed over running. Is it there?
9. VoiceOver on the cards.

### The owner's first try, 26 December 2026

With the real Claude Code. Seen to work: 1 (VS Code), 4, 5 and 7. Tide took 9 minutes. Not reported yet: the rest.

- [x] What Claude said at the end was cut in the middle, ended in four dots and had Markdown's marks in it. Claude is asked
  for under 25 words; what is still too long is cut after a whole word, and the marks are left out
- [x] Asked for: the tokens used, on the card as the job goes ("Claude Code, 9 min, 212k tokens"), and when Sosia is asked.
  Claude Code gives an exact count after each message (`--include-partial-messages`, checked with 2.1.354) and its own
  total at the end. It is what was new to the model and what it wrote. What it reads again from its cache is left out: that
  is several times more, and costs a small part. After Sosia restarts there is no count, as with the steps

## Code review — 2026-12-26, against 2b12842

### Fixes
- [x] [Correctness, Spec] A command with many lines could be cut off on the card and still be allowed. Now one that can't be
  seen to its last character, or has hidden characters, is refused; more than the ordinary sent with it is shown
- [x] [Correctness] A click on "Allow" could reach a question that came up just then. It now carries the question it stood under
- [x] [Correctness] With "Remember after sleep" off, Stop left the job's card "working" for good
- [x] [Correctness] Stop missed programs whose shell had gone. What a job starts is followed while it runs
- [x] [Correctness] A job stopped before Claude had begun couldn't be carried on, and its words were lost
- [x] [Correctness, Spec] "Carry on" on the card failed without a word. The card says why
- [x] [Correctness, Spec] A done job opened in Terminal was missing from the list and never said it waited. Carrying on while it
  is open there is refused
- [x] [Correctness, Spec] Claude's steps and questions reached the model without being marked as data
- [x] [Correctness] An older look at the question could be shown over a newer one
- [x] [Correctness] "Claude needs you" kept the first question's words, and one failed read ended it
- [x] [Correctness] A slow shell once meant no `node` until the next start, and a program of its start-up files could hang a job
- [x] [Correctness, Spec] After a restart, "0 of 1" steps, and a time that wasn't so
- [x] [Correctness] "Try it for me" could come up after Stop
- [x] [Spec] With no session of the owner's open, a job handed over had no card
- [x] [Spec] "Try it for me" couldn't open an app outside the Applications folders
- [x] [Spec] The waiting card rang like a timer
- [x] [Spec] A job's notice could be taken for one of Sosia's own tasks'
- [x] [Spec] VoiceOver: what the cards say, the ×'s name, and rows that can be pressed
- [x] [Spec] The ring on a job's icon turned. It is still
- [x] [Standards] Wrong comments, a limit no question had room for, a test that proved little, repeated code, and the agent's
  name written out in places that should ask for it

### Not fixing
- `CLAUDE.md` doesn't name auto mode among the exceptions to "irreversible actions wait". SPEC §11 does. The owner decides
  what goes in that file. They said yes on 26 December: added.
- Larger text on the cards: none of Sosia's cards has it. A plan of its own
- Names such as `work`, and `handed(reopens:)`: clear enough where they stand
- The two readings of the system's list of programs: one asks for all, the other for one
