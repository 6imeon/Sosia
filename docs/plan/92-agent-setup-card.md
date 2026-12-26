# Plan 92: getting a coding agent ready

The owner asked, on 26 December 2026: what does somebody see who has only the Grok Build app? Until now, one sentence. Sosia
said that the terminal program isn't there, and they were left to find it. Now a card puts it right, for all three agents.

## What it does

1. "Get Grok to make an app called Reef." Grok Build isn't there, isn't signed in, or is too old.
2. A card in the agent's own look says which, and shows each command whole: "Install in Terminal", "Sign in" or "Update in
   Terminal", and "Not now".
3. The click opens a Terminal window that runs it. After an install, the sign-in follows in the same window.
4. The card looks every three seconds. When the agent is ready it rings once, and its button is "Start".
5. "Start" wakes Sosia and tells it what was asked, with the branch and commit choices already made. The usual question
   comes, and the job begins on Return. If Sosia can't be told just then, the card stays.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Where does it run? | In Terminal, in sight | It is another maker's program from the web, and signing in may ask questions |
| Which installer? | Each maker's own, from its documentation on 26 December 2026 | Sosia brings and pins none: it isn't a dependency of ours |
| Which Grok? | 2.0, "unified" | The one its documentation names. 1.0 works too, for those who have it |
| By voice? | No. Only a click | An install never starts by voice (SPEC §11) |
| Signing in | The maker's own command. Sosia asks the program only whether it is ready | SPEC §11 |
| When there is another agent | A job without a name goes to the first that can. The card is for the one they named. When none can, for one that is on this Mac already, or else Claude Code | It shouldn't sell anything |
| How long does it look? | 20 minutes from the last click, then the card goes | Each look starts a program |
| A job that came from the screen | Words only, no card | "Start" would make it look like the owner's own wish |

| Agent | Install | Sign in | Update |
|---|---|---|---|
| Claude Code | `curl -fsSL https://claude.ai/install.sh \| bash` | `claude auth login` | `claude update` |
| Codex | `curl -fsSL https://chatgpt.com/codex/install.sh \| sh` | `codex login` | The installer again |
| Grok Build | `curl -fsSL https://x.ai/cli/unified/install.sh \| bash` | `grok login` | `grok update` |

## Checklist

- [x] Each agent says what is wrong and whether the owner can put it right: install, sign in, update
- [x] The card, its states, the looking, the bell, "Start" and "Not now"
- [x] The Terminal script: shows each command, stops at one that fails, finds the program it has just installed
- [x] `hand_over` offers it at start, carry on and going back, and says `not_ready`
- [x] "Start" goes to the conversation as "Try it for me" does
- [x] Tests: from nothing to the job, not now, done by hand, the scripts read by the shell, no card from the screen
- [x] The card looked at by day and by night
- [x] The script run in an empty home folder with a pretend installer, once working and once failing
- [x] SPEC, README, changelog, roadmap
- [x] Review and fixes

## Changes while building

- **No check of the sign-in in the script.** `grok whoami` says that all is well even when nobody is signed in.
- **An answer without a clear need changes nothing on the card.** A program half installed doesn't answer for a moment.
- **Three voice tests raced their own pretend voice.** With all tests and the lint at once, it had finished speaking before
  they could talk over it. It now speaks more slowly in them. Sosia itself was right.
- **`scripts/test.sh` runs 16 tests at a time in each target.** All 1,200 of the app's at once left the main thread up to 1.6
  seconds behind, and tests about timing failed now and then.

## Check by hand

On 26 December 2026 the owner had the card for Grok Build, installed it and signed in, and the job began (1 to 3).

1. With no `grok`: "Get Grok to make an app called Reef that shows the tide." Is there a card, and does Terminal open at the
   click?
2. Sign in. Does the card turn to "Start" by itself?
3. "Start". Does Sosia ask, and does the job begin?
4. Ask again after `grok logout`. Does it say "Not signed in"?
5. "Not now". Does it stay away?

## Code review — 2026-12-26, against 2b12842

With the support for Grok Build 2.0 (plan 91).

### Fixes

- [x] [Correctness, Spec, Standards] A job copied from the screen got a card when the model called it the owner's — the same
  check of the words as the question uses
- [x] [Correctness] Asked again while Terminal installs, the card offered a second installer — it stays as it is, with the new
  wish
- [x] [Correctness] "Start" lost the job when Sosia couldn't be told — the card goes only once it is told, and says so if not
- [x] [Correctness] A "Ready" card stayed after the job had begun another way — it goes as soon as that agent can take a job
- [x] [Correctness, Spec] Going back lost the branch and commit choices, and a whole path — they are in the wish
- [x] [Correctness] A slow `claude auth status` counted as signed out — only a clear answer does
- [x] [Correctness] With none named, it offered to install Claude Code to somebody with Codex signed out — one that is on
  this Mac comes first
- [x] [Correctness, Standards] The script didn't know every folder Sosia looks in — it takes the same list
- [x] [Correctness] A step that failed ended in "You can go back to Sosia now", and Terminal not opening said nothing — both
  say so
- [x] [Correctness] The 20 minutes ran from the offer — from the last click
- [x] [Spec] After an update, the card spoke of a sign-in page that nothing had opened — it offers "Sign in"
- [x] [Spec] The install card didn't show the sign-in command that follows — it shows both
- [x] [Spec] Codex's words sent the owner to Settings while the card said Terminal — the model gets the card's own words
- [x] [Spec] Pictures and films weren't off in Grok 2.0 — by its own variables. It never offered them in a trial
- [x] [Spec] Carrying on, going back and what "Start" says had no tests — they have
- [x] [Spec] Sentences in the README, SPEC, plan 91 and research that were no longer true
- [x] [Standards] `GrokCli.NotReady` was `JobTrouble` again — one type
- [x] [Standards, Spec] CLAUDE.md's exception for jobs and its rule on logins didn't name Grok Build — added at the owner's word

### Not fixing

- Tokens of a Grok 2.0 turn that is stopped aren't counted: it tells them only at a turn's end. The count is a guide
- Late words to Grok 2.0 could be dropped if its answer came before "turn completed" — in every trial it came after
- Another program called `grok` that says nothing gets "doesn't answer" and no card — rare, and an installer beside it might
  not help
- `claude update` may only point to Homebrew for a copy from there — Terminal is in sight and says so
- One value for each need's title, button and line — the card says them in one place already
