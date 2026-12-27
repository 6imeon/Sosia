# Sosia helping with Sosia

**Date:** 26 December 2026. **Asked by the owner:** can Sosia say where its own things are, what it can do and how to do them, so
that somebody new can manage?

**Short answer:** not today, and it can be put right. Sosia's model is told how to use its tools, but not what Sosia has, where its
settings are or what is on. And Sosia can't see its own windows. It needs three things: a handbook it looks things up in, a way
to open the right place and point at it, and one short start for somebody new.

Marks: [code] read in Sosia's own code. [read] read at the source. [not tried] a guess to test.

## 1. What happens today

| A new user says | What Sosia has to go on | Likely result |
|---|---|---|
| "What can you do?" | The tools' descriptions [code] | A loose summary. It doesn't know which parts are off or not set up [not tried] |
| "Where do I turn on flight prices?" | Nothing: no list of tabs, rows or windows is in its instructions [code] | A guess [not tried] |
| "Which model are you on?", "What version is this?" | Nothing [code] | A guess [not tried] |
| "Show me where that is" | `Apps.front()` skips Sosia, so with Settings in front it reads the app behind [code] | It points at the wrong window |
| "Turn that on for me" | Its own controls are blocked: "only the user can use it" (`RiskRules`) [code] | It can't, and has no better answer to give |
| Nothing: they don't know what to say | The first launch shows the shortcut, the downloads and the permissions, then stops [code] | They are left to work it out |

What is there already to build on: the welcome and the permission walk (plans 10 and 79); `SettingsWindow.show(kind)`, which opens at
one widget with its switch asking; the Connectors window, which the model can already open; the agents' set-up card (plan 92);
notes and widgets; and "teach", for other apps.

## 2. What others do

| Who | What they do | What it tells us |
|---|---|---|
| Apple, Siri | Since iOS 18 it has "product knowledge" and answers how-to questions about the device step by step [read] | People do ask an assistant about the thing it lives in |
| Microsoft, agent in Windows Settings | You say what you want in your own words. It finds the setting, offers to change it, changes it only when you ask, and can undo. When unsure it shows ordinary search results [read] | Find, show, then offer. Never change by itself |
| Anthropic, Claude Code | A helper made for questions about Claude Code looks in its documentation [read] | Look it up when asked. Don't carry it all the time |
| Anthropic, the Claude app | One published prompt tells it to say it doesn't know in-app how-tos, and give the help site's address [read] | Without a source, even the maker prefers "I don't know" to a guess |

## 3. What studies say

- **Asking works as well as being told, and people like it better.** In a 2020 study of a voice interface, hints given by
  themselves and hints given on "What can I say?" both beat no help. There was no clear difference between them. Most people preferred
  asking if they were to use it often. The authors say to treat the first time and later use as different things.
- **A tour at the start doesn't help.** In Nielsen Norman Group's test with 70 people, those who read the tutorial managed 91% of
  tasks and those who skipped it 94%, no real difference. Those who read it found the tasks harder.
- **Help belongs where it is needed.** The same group calls tips at launch "push": out of context and soon forgotten. They advise
  a small sign that help is there, and the detail when it is asked for.
- **People stop at the basics.** In interviews with 15 smart speaker users (2023), nine used only basic features though they knew there
  was more. This number is from a summary of the paper, not read in it.

None of these is about an assistant with a modern model that also sees the screen. They point the way; they don't prove it.

## 4. Ways to give it the knowledge

| Way | For | Against |
|---|---|---|
| All of it in the instructions | No extra wait | About 2,000–3,000 more tokens in every conversation, for something asked now and then. It can go stale |
| It reads the README or the website | Nothing to write | Written for GitHub, not to be said. The web is slow, and may describe another version |
| It looks at its own Settings window | Always true | Slow, and only ever knows what is on the open tab |
| **A handbook in the app, looked up by a tool** | True for this version, short, works offline, and can say what is on *now* | One more round when asked, a second or two. It must be kept up |

**The last is best.** Keeping it up can be made the tests' work: each settings tab and row, each kind of widget, each door, each
service, each coding agent and each of Sosia's tools must have an entry, or the tests fail. A feature then can't be
added without its help.

## 5. What to build

### Part 1: the handbook, and "where is it?"

One entry for each thing Sosia can do, about 45 in all:

| Field | Example: flight prices |
|---|---|
| What it is, in a sentence | What flying somewhere costs, found on the web by your own model |
| Things to say | "How much is it to fly to New York in February?" |
| Where | Settings, Widgets, Flight prices |
| What it needs | The switch on |
| How it is now | Off. Read as the question comes, never written down |
| Limits | Prices may have changed since |

A new tool, `help`, does two things:

- **look up**: gives the few entries that fit the words, with how each is now. With no words, it gives the main groups. It also knows
  the version, the model, the shortcuts and which permissions are missing.
- **show**: opens the right window at the right tab, brings the row into view and puts a ring of light round it for a few seconds.
  Sosia draws that in its own window, so it needn't see it.

The rule for the model: for a question about Sosia, look it up; if it isn't in the handbook, say you don't know. Never guess at a
setting's name.

### Part 2: "What can you do?"

A card, not a speech. Sosia says one sentence, and the card shows a few groups with one thing to say in each:

| Group | Say |
|---|---|
| On this screen | "What does this do?" |
| In your apps | "Open my last invoice and rename it" |
| Quick answers | "Will it rain tomorrow?" |
| While you work | "Make me an app that…" |
| Your things | "Turn the kitchen lights down" |

It shows first what works now with what they have. What needs setting up is marked, and a click opens the place. The same card opens
from a new line in the menu bar, "What can Sosia do?", for somebody who doesn't yet dare to speak.

### Part 3: the first two minutes

- When the permissions are done, the card offers **three things to try**, picked for what is on. No tour.
- The first time they wake Sosia: "I'm here. Ask what I can do at any time." Once, never again.
- Woken with nothing said for a while, in the first few days only: one quiet line on the island with something to say.
- When something fails because a part is off or not set up, the answer names it and offers to show the switch. Today it is only
  said to be off.

## 6. What it must not do

- **Change its own settings by itself.** Its own controls stay the owner's (SPEC §11). It opens the place; they click.
  Approvals, permissions and anything that sends data above all.
- **Say more than it knows.** The handbook is Sosia's own words, so it can be trusted, but names of the owner's devices, services and
  projects in it are still data.
- **Send more.** The handbook stays on the Mac until asked. Then the few entries that fit go to the model, with whether each
  is on, but no keys, addresses or file contents.
- **Nag.** Each hint shows once, and there is a switch to turn them all off.

## 7. How to tell that it works

- Without a model: 60 questions in plain and clumsy words ("how do I make it stop talking"); the right entry among the first three
  for at least 55. This costs nothing and runs with the tests.
- With the owner's own model: 20 questions, asked before and after. Count wrong places and made-up settings. It uses their plan, so it
  needs their yes.
- With a person who has never seen Sosia: can they get three things done in ten minutes, with no help from anyone? This one counts
  most.

## 8. Size and order

| Part | Size | Worth |
|---|---|---|
| 1. The handbook, `help`, and the ring in the settings window | Medium | High: it puts right the guessing and the blindness |
| 2. The card and the menu line | Small to medium. Needs mock-ups first | High |
| 3. Three things to try, and the quiet lines | Small | Medium: high for somebody new |

## 9. Questions for the owner

1. **May Sosia change a harmless setting when you ask, after Return?** Such as showing captions or the orb's colour. Advice: not yet.
   Show and point first, and see if a click is really a bother. Voice, pace, name, replies and screens already change by voice.
2. **Hints in the first days: on at first?** Advice: yes. They send nothing, there are few, and one switch ends them.
3. **Where should the card be drawn?** Under the island like the other cards, or in the welcome window. Advice: under the island, so a
   new user sees at once where Sosia lives.

**Answered, 26 December 2026:** (1) for now it opens the place and points, and the owner clicks; (2) on at first; (3) under the island.
Part 1 is plan 95, parts 2 and 3 are plan 96.

## Sources

- What Can I Say? Effects of Discoverability in VUIs, 2020 (abstract): https://doi.org/10.1145/3405755.3406119
- Challenges and Opportunities for the Design of Smart Speakers, 2023 (abstract): https://arxiv.org/abs/2306.05741
- Nielsen Norman Group, mobile tutorials: https://www.nngroup.com/articles/mobile-tutorials/
- Nielsen Norman Group, tutorials and contextual help: https://www.nngroup.com/articles/onboarding-tutorials/
- Microsoft, the agent in Windows Settings: https://learn.microsoft.com/en-us/windows/configuration/settings/agent
- TechCrunch, Siri's product knowledge: https://techcrunch.com/2024/09/04/how-apple-intelligence-is-changing-the-way-you-use-siri-on-your-iphone
- Claude Code, its own helpers: https://code.claude.com/docs/en/sub-agents
- Anthropic, a published prompt of the Claude app: https://platform.claude.com/docs/en/release-notes/system-prompts/claude-sonnet-5-5
