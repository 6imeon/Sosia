# What's new in Sosia

What each version adds, does better and fixes, for the people who use it. The newest is at the top.

<!--
The page https://simeonvalchev.com/#/project/sosia/releases is made from this file. It shows a version once that version is
GitHub's latest release, so notes for the next one can be written here as the work lands. Keep to this shape:

## <version, as in its tag without the v>, <the day it came out>
One short line.
### New, Better or Fixed
- **A name.** What it does for you.

Leave the day out until the version is out. Only what somebody using Sosia would notice goes in.
-->

## 0.1.3-beta, 27 December 2026
Your coding agents.

### New
- **“Make me an app that shows the tide times.”** Press Return, and your own Claude Code builds it in a new folder while you get on with something else. A card shows how far it is and asks if it needs to know something. When it says it is done, Sosia can open it and try it for you. It uses your Claude plan.
- **“Get Codex to make it.”** The same with your own Codex, on your ChatGPT plan. macOS keeps it to its folder, unless Codex’s own reviewer lets a step out. It writes its own commit messages, and Sosia commits for it. If Claude Code isn’t set up, Codex gets the job anyway, or the next one that is, and the card says so.
- **“Get Grok to make it.”** And with your own Grok Build, on your Grok plan. It hasn’t been tried much, so tell me if it misbehaves.
- **OpenCode and Hermes too.** “Get OpenCode to make it” needs no account: it has free models, though some may learn from what they’re given. Hermes uses the model you chose there. Both are brand new here.
- **Not installed? One click.** Ask for an agent that isn’t on your Mac, and a card offers its maker’s own installer. It runs in Terminal, you sign in there if it needs that, and the card turns to “Start” when it’s ready.
- **“Go back to Tide and add a dark mode.”** Days later, with its card long gone, the agent goes on in the same folder, and in the same conversation while it still has it. It works for your own projects in your projects folder too: if you have work there that isn’t committed, Sosia offers a new branch in a separate copy. Add “and commit it”, and it does; anything of yours that wasn’t committed goes first, as its own version. Ask “what have you built?” for the list.
- **How it’s going.** The card says what the agent did last, such as “Wrote TideModel.swift 20 sec ago”, and how many tokens it has used.
- **“What’s Claude working on?”** A card of your Claude Code sessions: which are busy, and which wait for you. Click one to go to it. Codex, Grok Build and OpenCode conversations of the last hour are there too, though those don’t say whether they work or wait.
- **“Where do I turn that on?”** Ask Sosia about Sosia: what it can do, how to do it, whether something is on. Say “show me” and it opens the right place with a ring of light round the switch. You do the clicking.
- **“What can you do?”** A card with a few things to try, round Sosia’s orb. Click one and Sosia does it. An amber one needs something turned on first, and a click takes you there. It’s in the menu too, as “What Can Sosia Do?”
- **A gentler start.** The first time you wake Sosia with everything set up, it shows a hello and three things to try, then a small hint now and then for a week. One switch in Settings, under This Mac, turns the hints off.
- **“Claude needs you.”** A card when one of your sessions has waited a while for your answer. Off until you turn it on in Settings, under Model.

### Fixed
- **Windows that opened behind.** When Sosia opens Settings or Connectors, they now come to the front.

## 0.1.1-beta, 26 December 2026
Your apps, your home, your voice.

### New
- **Your other apps, connected.** Notion, Todoist, Linear, GitHub, Granola and Evernote. Press Connect, sign in in your browser, and say what you want. It looks things up without asking. Changes ask first, unless you say otherwise. Deleting and sharing always ask. GitHub and Notion are tried and tested; the other four are new, so tell me if one misbehaves.
- **“Show me the front door.”** Your camera, live on a card. The model never sees the picture.
- **Your home.** Lights, speakers, heating and locks, through your own Home Assistant. Say “tell me when the washing is done” and it does.
- **“Tell me if Bob messages me.”** Sosia tells you when a message comes. Say what to answer, and carry on with what you were doing. The app it comes in has to be open.
- **Only your voice.** Read it a short passage, and Sosia ignores other people near your Mac, nearly always. Two people talking at once still confuse it.

### Better
- **Short commands.** Little ones like “close this window” used to get lost. In testing it now hears 237 of 240 exactly right, up from 176.

### Fixed
- **Answers to a chat that moved on.** If a new message lands before yours goes, Sosia shows you and asks again. It used to send anyway.

## 0.1.0-beta, 24 December 2026
The first one.

### New
- **Talk, or type.** Press Control and Space and say what you want. Interrupt it, pause, change your mind. Your speech stays on your Mac.
- **It sees and it does.** Sosia reads your screen, then clicks, types and scrolls in your apps while you watch.
- **It waits for you.** Before anything risky, like paying or installing, you press Return. Press Esc twice and everything stops.
- **It shows you.** Arrows, notes and diagrams on the screen, and tutorials a step at a time.
- **Cards.** Weather, trips, flights, timers and lists, wherever you drag them.
- **Work in the background.** Hand it a long job and keep typing. It says when it’s done.
- **“Undo that.”** It puts back the text and switches it changed.
- **Your choice of model.** Your Claude plan, your ChatGPT plan, or an API key.
