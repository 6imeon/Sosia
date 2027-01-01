# What's new in Sosia

What each version adds, does better and fixes, for the people who use it. The newest is at the top.

<!--
The page https://simeonvalchev.com/#/project/sosia/releases is made from this file. It shows a version once that version is
GitHub's latest release, so notes for the next one can be written here as the work lands. Keep to this shape:

## <version, as in its tag without the v>, <the day it came out>
One short line.
### New, Better or Fixed
- **A name.** What it does for you.

A version may open with its story: a ### title of its own, then a few short paragraphs. A list after them is drawn as pairs.

Leave the day out until the version is out. Only what somebody using Sosia would notice goes in.
-->

## 0.1.7-beta, 1 January 2027
The news, cards at any size, and a video watched together.

### New
- **“What’s in the news?”** The headlines on a card that looks like a front page: the Financial Times, BBC News, NPR, or a site you add. Say “FT markets” or “anything about oil?”.
- **“Open the second one.”** The story opens in your browser. An FT story needs your own subscription there. Or say “read them to me”.
- **Yours alone.** Every paper is off until you turn it on. Sosia keeps no headlines, and your model never gets them, unless you ask about a story you opened.
- **“Watch this with me.”** Sosia listens to the video you’re watching and checks what it says, as it goes. One note beside it rewrites itself: right, nearly, not right or can’t tell, with the source. It answers in writing, so it never talks over the video. While the video plays, say its name first; paused, just talk. Say “stop watching” and the note lists every claim. Each check is a request to your model with a web search, so a long video uses more of your plan. It can mishear or be wrong. Nothing is saved.
- **“Make it bigger.”** Any card, a camera’s picture too, at the size you say: “60% of my screen”. Or choose one size for all of them in Settings.

### Better
- **Claude Code at a click.** If your Mac doesn’t have it, press Install in Settings. Sosia runs Anthropic’s own installer, then the sign-in page opens in your browser. No Terminal. You need a paid Claude plan.
- **Codex too.** The same button, for your ChatGPT plan, if you don’t have the ChatGPT app.
- **Asks without repeating itself.** “Press Return to confirm, or Esc to cancel” is said the first time only. After that the card shows the keys and Sosia stays quiet.
- **More notes.** Up to 20 on the screen at once.
- **Carries on after you.** Move the mouse or type while Sosia works and it pauses, as before. Once you’ve been still for a few seconds, it looks again and carries on by itself. Interrupt three times in a row and it waits until you ask. Stop still ends everything.
- **A shorter menu.** The orb in the menu bar shows four lines, not eight. The rest are under More.
- **“Your turn” says for what.** “Your turn: click Allow access”. A long step is shortened to fit. It goes when your step is done. If nothing comes of two waits, Sosia tells you what it needs instead of waiting again.
- **Diagrams grow quicker.** Still box by box, with shorter pauses between them.

### Fixed
- **Labels that line up.** The words in a box fit inside it. On your screen, an arrow’s or a line’s words sit beside it. In Excalidraw, an arrow that runs under another box can still have its words on that box.
- **Words said right.** “Taller”, “smaller”, “timer” and about 200 more no longer come out wrong at the start of a sentence.

## 0.1.6-beta, 30 December 2026
Sosia presents, and you don’t have to.

### New
- **“Make a demo of our product for the board.”** Give Sosia your documents, a project or a deck. It writes the script, you change what you like and approve it, and Sosia presents it aloud.
- **Slides, then the real thing.** It can go from your deck to the live product, and on to a second one that works with the first. Only the apps and pages you approved can be shown or clicked.
- **Questions.** Say Sosia’s name at any time and ask. After the last scene you don’t need the name for a while. Answers come from your documents, and for “how does that work together?” it draws while it explains.
- **Every step tried first.** Press Check the steps and Sosia goes through all of it silently. What doesn’t work it puts right, and shows you what it changed.
- **“Make the opening friendlier.”** Say what to change while you look at the script. Each new line is marked, for you to keep or undo.
- **“We only have five minutes.”** Sosia shortens what’s left and tells the most important part in full.
- **Live or Recording.** For people in the room, or for a video that asks nobody anything.
- **“You fix it.”** After a review, Sosia can make the changes in your slides, document or site builder itself. The list steps aside, and comes back when you ask.

### Better
- **Long pages.** Sosia finds buttons right to the end of the page, and notices when a greyed-out one can be pressed.

## 0.1.5-beta, 29 December 2026
We built a game to find out what was missing.

### Why a game?
To learn what a desktop double lacks, we gave Sosia a real job: build a whole game from the ground up, without us ever looking at the code.

So everything had to be said out loud. “Open it up and show me.” “What’s left?” “I like the truck.” “It floated too long just then.”

A day later we had an open-world driving game, and a much better idea of what Sosia couldn’t do yet. So we built what was missing.

It turned out to be useful far beyond games. Say “Review this with me” about your site or your app, and Sosia takes you through it.

### New
- **“Review this with me.”** Go through your site, slides, app or game and say what you like and what you don’t. Sosia keeps each thing with a picture and its place. In a browser that’s only the page, never your tabs or bookmarks.
- **Send the list.** One press sends all of it, pictures too, to Claude Code, Codex or Grok Build. When it’s done, Sosia shows you each one, before and after.
- **“It floated too long just then.”** In a game, Sosia keeps the last 30 seconds in memory. It finds the moment you mean and shows it in eight frames.
- **“Pass it on.”** Talk it through with Sosia, then send what you agreed with one press. It works with Claude Code, Codex, Grok Build, OpenCode and Hermes.
- **“What’s left?”** Sosia reads the agent’s notes, or asks it on the side while it works on.
- **Two jobs at once.** Claude Code on one project, Codex on another. Press Esc twice, and Sosia asks before it stops them.
- **Sosia in your recordings.** Turn it on in Settings to show people how you work. It’s off until you do.

### In other words
You can see something is off, but you don’t know what it’s called. Say it your way. Sosia finds the proper name and what might be causing it, and shows you before anything is sent.

Your agent gets your own words too, exactly as you said them. It’s told the cause is a guess, to check before it changes anything, because Sosia sees your screen and not the code.

Not quite right? Say “no, only when it goes uphill”, and the card comes back corrected. If you say “make it pop”, Sosia asks what you mean first. And if you’re only curious, ask “what’s that called?”

- **“It feels cramped.”** Not enough white space
- **“Everything jumps when the pictures come in.”** Layout shift
- **“The ground flickers by the road.”** Z-fighting
- **“The list judders when I scroll.”** Dropped frames
- **“One word sits alone on the last line.”** A widow

### Better
- **Half the memory.** About 560 MB instead of 1.1 GB, from the second time you open it. It needs 5 GB of free disk space for that.
- **No tabs left behind.** Pages it opened only to look something up close once it has answered. Yours stay.
- **One “stop” is enough.** Even in the middle of a story.

### Fixed
- **Arrows in diagrams.** They meet their shapes, however far you zoom.
- **Going back to a project.** Its card shows the steps and tokens again, as it did the first time.

## 0.1.4-beta, 27 December 2026
Sosia learnt to draw.

### New
- **“Draw a rabbit on my screen.”** Real curves and colours, straight on your screen, growing as you watch. Say “make it bigger”, “move it left” or “clear it”.
- **“Tell me Little Red Riding Hood in two minutes.”** It tells the whole story and draws it as it goes, from “Once upon a time” to “The end”. You pick the story, and how long it lasts.
- **In your whiteboard too.** With Excalidraw or draw.io in front, it draws real shapes you can move and change. In another drawing app, it uses the pencil.
- **“Draw me how tides work.”** It opens Excalidraw and talks you through it, drawing each part as it explains it. Then say “move the Moon up”.

### Fixed
- **Diagrams in an empty Excalidraw.** The menu in the middle no longer gets in the way.

## 0.1.3-beta, 27 December 2026
Your coding agents, and a Sosia that explains itself.

### New
- **“Make me an app that shows the tide times.”** Your own Claude Code, Codex, Grok Build, OpenCode or Hermes builds it while you get on. Its card shows how far it is, and asks when it needs you.
- **“Go back to Tide and add a dark mode.”** Days later, it carries on where it stopped. It works on your own projects too.
- **Not installed? One click.** You sign in with the agent’s maker, never with Sosia. Grok Build, OpenCode and Hermes are the newest here, so tell me if one misbehaves.
- **“What’s Claude working on?”** Every session on one card. Click one to go to it. Sosia can also tell you when Claude Code waits for you.
- **“Where do I turn that on?”** Say “show me”, and Sosia opens the place with a ring of light round it.
- **“What can you do?”** Click a line and Sosia does it. The first time you wake it, it shows you a few.

### Fixed
- **Windows that opened behind.** Settings and Connectors now come to the front.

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
