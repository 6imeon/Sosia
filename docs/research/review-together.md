# Review together: you talk, Sosia notes it with a picture

28 December 2026. The owner's note, "Sosia Review Mode": use a game, site, deck or app as normal, say what is wrong, and get a list with pictures
that goes to a coding agent and is checked again afterwards. Can it be done? Yes, and most of the parts exist. Built nothing yet.

## What others do

| Tool | What it does | What it lacks for us |
|---|---|---|
| [talkthrough-mcp](https://dev.to/korovinaa97/i-stopped-writing-bug-reports-now-i-complain-at-my-screen-845) | You record yourself complaining at the screen. The agent searches the words afterwards and pulls the frame | It works after the recording. Says itself that it "can miss motion between frames" |
| [Jam](https://jam.dev/docs/jam-mcp), [Tella](https://www.tella.com/agent/write-a-bug-report-from-a-screen-recording) | A recording with a voice, which an agent can read | Web recordings, sent to their servers |
| [Agentation](https://www.agentation.com/) | Click a thing on your page, write a note, and the agent gets its selector, component and file | Only pages it is built into, and no voice |
| [Cursor, Orca, stagewise and others](https://paradev.com/compare/visual-ui-editing-coding-agents) | The same inside their own browser. Cursor's takes voice | Only their own browser. (The page is a competitor's) |

None that was found does all of it live, by voice, in any app, and takes you back to check the fixes. Agentation's advice is worth keeping: one thing to a
note, and what you expected beside what you see.

## Where each thing's place comes from

| Being reviewed | Place | The thing pointed at | How sure |
|---|---|---|---|
| Website | The page's address, the window's size, how far down | The element under the pointer: its role, words and frame. In Safari and Chrome also its `id` and classes, if the browser gives them | `AXDOMIdentifier` and `AXDOMClassList` are in [WebKit's code](https://bugs.webkit.org/show_bug.cgi?id=120552) and Chrome's. They are private names, [Firefox lacks the classes](https://bugzilla.mozilla.org/show_bug.cgi?id=1910357), and Chrome's have broken before. **Not tried yet**: a bonus, never needed |
| Keynote | `slide number of current slide` | The object under the pointer | In Keynote's own dictionary on this Mac |
| PowerPoint | Its own script words | The same | Not installed here, so not checked |
| Google Slides, web decks | The address, which holds the slide | As a website | Known shape, not tried |
| App | The window's title | The control under the pointer | Works today |
| Game | Only what the game tells | Nothing: a game draws its own picture | Below |

**A game can say where it is.** Sosia can ask the agent to keep the place in the window's title: "Offroad World · forest track · 412, 88". Any engine
can do that, and Sosia reads titles already. For a web game the place can also go in its address, and then Sosia can jump back there to check.

**An address can hold a secret.** Everything after `?` is left out, and after `#` too, except for a slide's number or a place the game put there.

**Which project is it?** For a site on this Mac, the program that answers on that port has a folder. For a page opened from a file, and for an app
Sosia had built, the folder is known. Otherwise Sosia asks once.

## When to take the picture

No tool says how it picks its frame, so this is worked out here:

- The remark often ends after the thing has gone. So: at the **first** sound of speech, not at the end.
- "This button" goes with a pointer that is moving. So the pointer is followed while they speak, and what it rested on is kept.
- If the page changed while they spoke, keep a second one from the end. The model picks.
- In a game the thing is already over when they start to speak. That needs the buffer.

## What the buffer costs (measured)

The note asks how much a rolling 30 seconds slows the Mac. A test on the owner's M3 Pro: a window of our own, 1440 × 900 points, drawing at 60 frames a second,
recorded 8 seconds each way.

| Kept | Processor (of one core) | Memory for 30 s | Frames the test window missed |
|---|---|---|---|
| Nothing | 0% | 0 | 0 |
| JPEG, 1280 wide, 4 a second | 1.3% | 52 MB | 0 |
| JPEG, 1280 wide, 15 a second | 5.2% | 200 MB | 0 |
| **HEVC, 1280 wide, 15 a second** | **1.3%** | **15 MB** | **0** |
| HEVC, 1920 wide, 30 a second | 2.2% | 38 MB | 0 |

HEVC in memory, 1280 wide at 15 a second, is the one to use. The Mac's own video chip does it.

What it doesn't prove: the test window was light work (2.5 ms of a 16.7 ms frame), in a window, for 8 seconds. Its picture held noise, so real JPEGs would
be smaller. The time the graphics chip took for each frame went from 2.5 to 4.4 ms while recording; the chip slowing itself down to save power may be part of
that. macOS's own share isn't in the numbers. A heavy game over the full screen has to be measured before plan 108 is called done.

## Motion in a still picture

A sliding foot can't be seen in one frame. Models take pictures, not film. So the moment becomes a strip: eight frames in one picture, with the time on
each. At 2,560 × 800 that is about 2,700 tokens, much the same as one screenshot.

## How the pictures reach the agent

| Agent | How | From |
|---|---|---|
| Claude Code | Give it the file's path; it opens it | [Its docs](https://code.claude.com/docs/en/common-workflows) |
| Codex | A `localImage` with the path | [Its docs](https://learn.chatgpt.com/docs/app-server) |
| OpenCode | A picture, or a link to a file in the project | [Its docs](https://opencode.ai/docs/acp/) |
| Grok Build, Hermes | A picture inside the message, if the program says it takes them | [The protocol](https://agentclientprotocol.com/protocol/content). Each to be tried |

**Paths are the better way.** Twenty pictures of 1,600 × 1,000 are about 42,000 tokens (2,088 each, by
[Claude's formula](https://platform.claude.com/docs/en/build-with-claude/vision)). With paths the agent opens one as it comes to it. An agent works in its own folder
only, so the review is copied into the project, and Git is told to leave it out.

## What the note gets wrong, or leaves open

| In the note | What was found |
|---|---|
| "Everything stays on this Mac until you approve sending it" | Not as Sosia works. To write "the shadow is separated from the trunk", its model has to see the picture, and the model isn't on the Mac. Two ways out, below |
| "Passwords and payment details are never captured" | Password fields can be found and covered. A card number in an ordinary field can't always be told. So: cover what can be found, and the owner sees every picture before it goes to an agent |
| Fix during the review, or at the end? | At the end. A fix in the middle reloads the page under you, and the places written down go stale. "Fix this one now" sends that one by itself |
| Several people? | Not now. The folder can be given to somebody as it is |

**The privacy choice:**

| | A. The model sees each remark as it is made (chosen by the owner, 28 December 2026) | B. Nothing leaves until you press |
|---|---|---|
| During | Your words and one picture go to the model you use, as when you ask Sosia about the screen today | Words, picture and place are only saved on the Mac |
| It can | Say what it sees, ask "which one?" while you are still there, leave out "ooh, nice" | Only tick |
| At the end | The list is ready | You look through raw remarks, press, and wait for the list |
| To the coding agent | Nothing before you press | The same |

## What Sosia has already

| Part | Where |
|---|---|
| Speech with the moment it began | `ListenEvent.speechStarted` |
| A picture of one window, even a covered one | `WindowPicture`, tiny and grey now. The same call gives a full one |
| Leaving out apps the owner hides | `ScreenCapture`'s filter |
| A soft sound | `Cue` has one |
| One card for a job, the question before it, more than one at once | Plans 87, 103, 104 |
| Telling Git to leave a folder out | `Repository` |

**What is new:** a mode in which Sosia notes and doesn't act, a list with pictures, a folder of its own on disk, and the way back through it.
