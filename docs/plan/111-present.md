# Plan 111: Sosia presents

**Date:** 2026-12-29
**Goal:** "Here are the documents. Make a demo of our product for the board." Sosia writes it, you go through it and approve it, and Sosia presents it aloud: slides
or the live product, and nothing else can be shown or clicked.
**Based on:** `docs/research/presenting.md`. **Needs:** plans 28, 35, 67, 99, 101, 106.
**State:** Built, and committed on 30 December 2026 for 0.1.6. Parts are still to be tried by the owner.

## What it does

| The owner says or does | What happens |
|---|---|
| "Make a demo of Tide for the board. The documents are in this folder" | A card asks to read them, or a window to choose them. Then Sosia writes the script |
| For a live product | First Sosia looks at it, so that the script has the real buttons in it |
| "Present this deck" | The same, from the slides and their notes |
| The script | A window: the scenes, what is said, what is clicked, how long it takes, and what it may touch |
| "Make the second one shorter", "leave out pricing" | Changed. What was approved has to be approved again |
| **Check the steps** | Every step is done once without a word. A button that isn't there is named |
| **Rehearse** | The whole thing with voice, or from one scene |
| **Approve** | A click. Only then can it be presented |
| **Present** | A dark surround hides everything but the window it may show. Sosia talks, the thing it talks about is lit, the rest is dimmed |
| "Sosia, how is that priced?" | It stops, answers from the documents, and offers to go on. Outside them it says it doesn't know |
| "Sosia, can it do a refund?" | It stops and shows how, live in the product, then goes back to where it was and carries on. If the product can't, it says so |
| "Sosia, go on", "go back", "skip this" | As it says. Also buttons on a small bar |
| The mouse or a key | It pauses. **Go on** carries on |
| Esc twice | It is over |

## The script

A **show** has scenes; a scene has **beats**. A beat is one or two sentences, and at most: a slide, some steps, and one thing to light.
The step happens as its sentence begins. The next beat waits until the sentence has been said and the step is done.

It is kept as `show.json` in `~/Library/Application Support/Sosia/Presentations/<name>/`, which the owner can read and delete.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Does a model decide anything while it runs the script? | No | The research: no gaps, nothing made up, no wrong turn |
| What does Approve cover? | Exactly that script and that list of places. Any change takes it away, in the file too | Else it means nothing |
| Does it replace Sosia's usual questions? | No. A step that sends, deletes or pays still asks, also on stage. The check says which will | SPEC §11 |
| How are the places held? | In code, before each step: the app, and in a browser the site. The point must be in that app's own window | The model can't be talked round, and neither can a page |
| And when somebody asks something? | Then the model answers, and may show it in the product. The same places are held, and the same questions asked. The script waits | The owner's wish: a demo that can't be asked anything is a film |
| How does it get back? | It notes the page or window as it stops. The model goes back there; the code compares before the script goes on. If it can't, the scene begins again by its own way in | Steps written for one page must not be done on another |
| It ended up somewhere else, such as by a link | It pauses before the next step and says where it is | |
| The rest of the screen | Covered by a dark surround, with a hole for the window | A message or a tab of the owner's must not show |
| Which speech counts? | Only with Sosia's name, or a plain "stop" | A cough or a question to a colleague must not stop it |
| Slides | Every deck becomes pages, shown on a slide screen of Sosia's own. Keynote makes them, also from PowerPoint | See "What changed" |
| Shared screens | While presenting, others see the surround and the light. The bar with the buttons they don't | Plan 101's switch is left as the owner set it |
| Reading the documents | One press, which names the folder and how many files. Never hidden files, keys or `.env` | They go to the owner's model |
| Who writes it? | The model in the conversation, with a tool | One of its own in the background may come later: long documents fill the conversation |

**Left out for now:** scenes made ready for likely questions, checked beforehand like the others; a recording of it as a film, another language, several presenters, notes for each person watching, starting by itself at a set time.

## What changed while building

| Planned | Built | Why |
|---|---|---|
| Keynote and PowerPoint play their own slides | Every deck becomes pages on Sosia's slide screen | Sosia is always on the slide it means to be, can light a part of it, and can come back to it after a question. A program playing full screen covers the bar and changes Space. The price: nothing moves in a slide |
| PowerPoint reads its own decks | Keynote opens them. Without Keynote, Sosia asks for a PDF | One way to test, and PowerPoint isn't on this Mac |
| It ends after the last scene | The last thing stays up, and questions are answered, until it is ended | That is when they come |
| Every step asks as usual | A page the script opens doesn't, once the owner approved the script or clicked Check, Rehearse or Present | They saw its address in the script. Sending, deleting and paying still ask |
| The runner waits for the pause | A sentence that was cut says so itself | The pause could come a moment late, and the script had then gone on to the next sentence |
| Only steps are held to the places | Looks and pictures too; a browser's shortcuts with Shift or Option as well | A picture of the whole screen could hold another app's window, which the room can't see but Sosia could read out |

**To know:** "Only my voice" is set aside while presenting, and holds again after. Others on a shared screen see Sosia's pointer only
with "Show Sosia in recordings" on. The surround covers the screen the window is on; a second screen is left as it is.

## Checklist

### Build
- [x] `Features/Presenting`: the script, its checks, its time, kept on disk, approved by what is in it
- [x] Documents: text, Markdown, web pages, PDF, Word, PowerPoint and Keynote; a repository by what explains it
- [x] The run: begin, pause, go on, back, skip, from a scene, end. No model and no window in it, so it can be tested
- [x] A turn without a brain, in the conversation, so that Stop, talking over it and the voice work as always
- [x] The places, held in code
- [x] A question shown live in the product, and back to where it was
- [x] The `present` tool, its words for the model, and what it is told while one is on
- [x] The surround and the light; the bar; the slide screen for a PDF
- [x] The script window, with Check, Rehearse, Approve and Present
- [x] Slides from Keynote, PowerPoint and PDF on the slide screen, in place of telling Keynote and PowerPoint which slide
- [x] The handbook and SPEC

### Test
- [x] The run with a pretend voice and pretend steps: order, pause, back, a step that fails, Stop
- [x] Another app, another site and another window are refused
- [x] A change takes the approval away, also one made in the file
- [x] No key and no hidden file is read
- [x] The room's speech doesn't stop it; the name does
- [x] A question that is shown: other places refused
- [ ] It doesn't go on from another page: built, seen only in a real run
- [ ] A PDF, looked at on the screen
- [x] Keynote, with the test deck
- [x] A PowerPoint deck, through Keynote (one saved by Keynote; one made in PowerPoint itself not yet)

### Finish
- [ ] `sosia-code-review`, and its fixes
- [x] Tried by the owner: a deck, then a product

## The owner's try — 2026-12-29

| Found | Fixed |
|---|---|
| Going from one lit line to the next, the slide flashed | The light goes straight there. The same slide isn't drawn again |
| Seen while measuring that: from one slide to the next the screen got dark for a moment | The new slide fades in over the old one |
| The same slide was pictured beside every sentence of the script | Once |
| "Shows and touches only Sosia review test.key" for a deck | "Shows only its slides, and touches nothing" |
| It wasn't clear that a deck's notes are read too | The card says so |
| Asked by name, it went on talking. First because it was called "Echo" and the owner said "Sosia" | "Sosia" works beside the given name, and the bar says which name to use |
| Then with "Echo" too. "Only my voice" was on; it is likely that the owner's voice wasn't known over Sosia's own | While presenting, everybody is heard and the name decides. What is heard is logged, as counts and never words |
| "I have to say the name numerous times before it picks it up." One word over its voice was dropped, as two are needed to interrupt, and the question after it then had no name | The name alone interrupts. A short sound that was dropped is heard again with the question after it |
| Sosia quit when the script for a live product was ready. Its window was open on a longer script, and a row of that one, drawn once more, asked for a line the new one doesn't have | It looks first whether the line is there. A test goes from script to script with the window open |
| "Check the steps" on a live product: two steps didn't work, both the first of a scene. A scene's own way in ("Press Rota") was done only when it was jumped to, not when the scene before ran on into it, so it looked for the button on the wrong page | The way in is done at the start of every scene |
| The script window didn't show those first steps, so they were approved unseen | It shows them |
| "with the role checkbox" in what is said to the owner | Left out |

How its name is heard was measured with the real speech models: the name, a pause of 0.05, 0.9 or 1.5 s, then a question, in four
of the Mac's voices, over some of Sosia's own voice. Counted is a name caught the first time, out of 12.

| Name | Before | Now |
|---|---|---|
| Atlas | 7 | 12 |
| Echo | 6 | 11 |
| Friday | 4 | 12 |
| Jarvis | 4 | 8 |
| Luna | 6 | 12 |
| Nova | 4 | 12 |
| Sosia | 4 | 9 |
| All | 35 of 84 | 76 of 84 |

Every miss had a pause after the name, and the name was written wrong ("So see ah", "Jarvising") or not at all. Left as
it is until the owner has tried it.

- [x] A script from a deck, and its rehearsal
- [x] Presenting a deck, and questions: its name once is enough, and what the deck doesn't say isn't made up (asked the
  price, it said the team can get back to them)
- [x] A live product, checked and rehearsed: "a good foundation, overall works well"

## Answers from everything it was given

Asked what the product is built on, it could only say to ask the team. Asked for a business decision, it would have said the
same. The owner: it needs to know this, and from all the documents it should come up with a possible answer.

**Why:** only documents were read, never code. While presenting, only the notes the model wrote beforehand (12,000 letters)
were there, with no way to look further. And it was told to leave every such question to the team.

| Question | Decision | Why |
|---|---|---|
| Is code read? | Yes, in a folder the owner lets it read. First its shape: languages, folders, what it is built with. Single files when asked | "What is it built on?" is asked of every product |
| What is left out? | As before: hidden files, keys, names such as `secret`, what is fetched or built. Lock files too | They would go to the model |
| How does it answer what the notes don't say? | It has read it before: with the first question come the first documents, the code that says most, and how that is laid out (about 25,000 letters). With every question come the passages that fit it, found on the Mac in milliseconds. `present look_up` is only for what neither has | All of it in the conversation would be slow and dear |
| From where? | Only what the owner let it read for this presentation, or added in its window. Kept with Sosia's settings, not in the script's file | A changed file must not open another folder |
| A question of judgement ("should we…?", "what would it take?") | It gives a view: what it would do, the facts that rests on, what is still to be found out. It says it is a suggestion, and the decision theirs | The owner's wish |
| After an answer? | It asks whether to go on, in other words each time: twelve ways, one after another | The owner: "Shall I go on?" after every question was tiresome |
| Can a question go unanswered? | Not by the script going on: `go_on` is held once when what was said was a question | See below |
| What does it still not do? | Make up a figure, date, name, customer or promise, or say that something is decided, safe or legal | In front of a board, a made-up number is worse than none |

**First try:** asked what it is built on, it said "I'll look at that", looked, and went on with the script without the answer. It
had just been told to go on by itself after an answer, and it did so in place of one. So it asks again, but never the same way
twice; what it needs comes with the question; and the code holds the script until the question had its answer.

**Rehearse from here** failed at times. It did only that scene's own way in, so it failed when another tab was in front, or when
an earlier rehearsal had already filled the shift it wanted to fill. Beginning in the middle now opens the product anew, and
does without a word what the scene leans on.

- [x] A folder's code: its shape, its files, and nothing secret
- [x] Search in the documents and code
- [x] `look_up`, also while presenting; only in what was let
- [x] What it is told about facts and about questions of judgement
- [x] The window says what it answers from. Add there, and leave out
- [x] The card says that code is read, and that it answers from it in front of others
- [x] Tests, the handbook, SPEC
- [ ] Tried by the owner: what it is built on, and a business question

## Less like a film, and a better window

The owner: what makes it feel professional and not planned, how do I change the script, how do I make it dwell on one thing, and
the window should look far more professional. The research is in `docs/research/presenting.md`, "What makes it feel live".

**What it comes down to:** it doesn't get livelier by acting unplanned. It does by reacting: to a question, to the time left, to
something that fails. And by a good beginning, one high point and a planned end.

### The window

Designs: `docs/design/present-window.html` (Stage, Script, Board), with pictures of the test product. **The owner chose Stage**, on a
plain dark grey as in VS Code (`#181818`) in place of the bluish one of Sosia's other windows. In it:

| Wanted | How |
|---|---|
| See what the room sees at each line | A picture for each, taken while the steps are checked |
| Change a line | Type in it. Or: shorter, never change this line, leave out, hear it |
| Make one part count for more | Each scene is **Brief**, **Normal** or **Key**. Key: more time, one example, and named again at the end. Brief: a sentence or two |
| Change the whole | One box: "Spend longer on filling a gap, and keep holidays to one line" |
| See what Sosia changed | Old words struck through, new ones marked. Keep or undo each, or all. A line that is never to change isn't touched |
| Know what they will ask | **Questions**: about eight likely ones for these people, each with its answer and where it comes from. Those with no answer come first, to be filled in |

### Fixes and features, by value for the work

| # | What | Why | Work |
|---|---|---|---|
| 1 | Pauses of 0.6 s between sentences and 1.2 s between scenes, a longer one after the key moment, none quite alike | 0.45 s is shorter than what sounds natural | Small |
| 2 | It begins with the best result and what it means for these people, then shows how | A board wants that first | Small |
| 3 | A planned end. After the questions it comes back to one closing sentence: the point, and what is wanted | Now it ends on whatever the last question was | Small |
| 4 | Brief, Normal, Key | The owner's question. No other product was found with it | Medium |
| 5 | Changes marked, kept or undone; lines that never change | A silent rewrite loses the owner's own words | Medium |
| 6 | Questions practised beforehand | "What is it built on?" would have been found before the demo | Medium |
| 7 | "We have five minutes": it goes on with the key parts, and the others brief. Those versions are written and approved beforehand | Nothing planned can do that | Medium |
| 8 | After an answer it goes back by way of what was asked. If the answer already covered a later part, it offers to skip it | Losing the thread is what others are criticised for | Small |
| 9 | No more than about 75 seconds without an opening for the room: a pause, or a question about their own work. Not "any questions?" each time | Gong's figures | Small |
| 10 | If a page fails: one try more, then the picture from the check, and it says that it is a picture | Now it only stops. A picture is never passed off as live | Medium |
| 11 | The script is looked over: reads the slide out, the same beginning each time, very long sentences, too long without a break | Seen before the room does | Small |

| Question | Decision | Why |
|---|---|---|
| May it say things nobody approved? | Only in answers, and in the one sentence that leads back from one | Approve must go on meaning something |
| "Um", a laugh, acted slips? | No | They don't help, and they are a pretence |
| A face? | No | Others' faces are what people find fault with |
| The room chooses the order? | Later | Every scene would have to stand alone |
| For people who are there, or for a recording? | A switch in the window, **Live** or **Recording**. In a recording nothing is asked, the last sentence goes when it is a question, there is no wait for questions and no closing after them, and it ends by itself. It begins when the owner has started the recorder and presses Go on | The owner: a recording shouldn't end with a question |
| How does Brief keep the product right for what follows? | A scene's brief is only words: its steps are all done, one after another. What is added for Key has no steps | One scene leans on what was done in the one before |
| Who writes the brief and the extra? | Sosia, with the script. For a script from before, when Brief or Key is first chosen | They are approved with the rest, and there at once when time is short |
| Whose change is marked? | Only Sosia's. The owner's own typing isn't | They know what they typed |
| What if it is a line that never changes? | The code refuses the change and says which line | A model asked not to may do it all the same |
| When does a picture stand in for the page? | Only in front of people, after a second try, and only when something isn't there. Not when a step was refused or the owner said no. In a rehearsal or a recording it stops, as it can be done again | A no is a no |
| Where are the pictures? | In the presentation's folder, of that window or page alone; about 150 KB each. Those no line needs go after a whole check | |
| Zooming in on a live window, a second screen with the script for the owner | Later | More work than it gives now |

- [x] Research: studies, practitioners, other products
- [x] Designs for the window
- [x] The owner chose Stage, darker, and asked for Live and Recording
- [x] Pictures from the check, one for each line. The picture hangs on what was done, not on the words, so other words keep it
- [x] The window built: also scenes dragged to another place, and a line heard in Sosia's voice
- [x] 1, 2, 3, 8, 9: pauses, beginning, end, the way back, openings for the room
- [x] 4, 5: how much a part matters; changes marked
- [x] 6: questions practised
- [x] 7, 10, 11: five minutes, a page that fails, the script looked over
- [x] Live or Recording
- [x] Tests, the handbook, SPEC
- [x] `sosia-code-review`, with plans 112 and 113 (see below)
- [x] A change asked for aloud is about the presentation, scene and line that are open in the window. Before, without its name, it was the newest one
- [x] Tried by the owner, 30 December: the opening changed by voice, one line kept and one undone, a scene made key by voice
- [x] Tried by the owner, 30 December: a click holds it, "we only have five minutes", "open my email" refused, Esc twice ends it
- [ ] Seen in a real run: the pictures a check takes, a page that fails, a question to the room, a recording
- [ ] Tried by the owner

**Since then:** plan 112 changed the end. A rehearsal and a recording no longer close by themselves, and **End** no longer says the closing words first.

## Code review — 30 December 2026, against 98f49a7

Plans 111, 112 and 113 together, by three readers.

### Fixes

- [x] [Correctness] Stop while a slide was read or a picture drawn could leave it on the screen for good. What comes after the end is dropped
- [x] [Correctness] A script Sosia put right was checked again by itself even with a page in it the owner hadn't seen. Now it says so, and waits for the press
- [x] [Correctness] Stop while it was being put right still started the check
- [x] [Correctness] A click by the owner while it was about to go on by itself didn't hold it
- [x] [Correctness] A step that was done just as somebody cut in was done again
- [x] [Correctness] Documents read for one presentation could end up in another's answers. `read` names the one it is for
- [x] [Correctness] After Stop, or after its name alone, the next words in the room still went to Sosia. The floor closes, after 8 seconds or at once
- [x] [Correctness] Skip past the last scene didn't begin the questions
- [x] [Correctness] Keys could go to the browser's address bar. With the focus outside the page, typing is refused
- [x] [Correctness] A later line without a picture stopped a scene that was shown as pictures
- [x] [Correctness] What the owner had in front of them could be told to the model with a question from the room
- [x] [Correctness] A deck was read from the disk whole at each opening, on the main thread
- [x] [Spec] A sign-in is noticed at each product and page, and named, never put right
- [x] [Spec] The short version of a Normal scene could be said and was nowhere to read. The window shows it
- [x] [Spec] Changes besides the words are named: steps, light, slide, places, notes, questions, last words
- [x] [Spec] The page is compared also when a drawing or a slide was up
- [x] [Spec] After the last scene, "go on" and the closing words bring back what was on
- [x] [Spec] Decks inside a folder are named, to be read one by one
- [x] [Spec] Choosing a folder says that what is in it goes to the model and answers questions in front of everybody
- [x] [Spec] In a recording a question is left out, and its steps aren't
- [x] [Spec] A product whose page was loaded again twice isn't tried a third time
- [x] [Spec] Pages opened by address leave no tab behind either
- [x] [Standards] One place each for: the words of a trouble, a scene's lines, where in a window the room may look, the silence that is waited for, and which actions wait for the turn

A second reader went over these fixes:

- [x] [Correctness] A click by the owner while Go on was on its way back to another product was passed over
- [x] [Correctness] After its name alone, with the script paused by hand or at a failed step, the floor stayed open; after the closing words too
- [x] [Correctness] Its name said over the last question cut the time for questions to 8 seconds
- [x] [Correctness] What was cancelled could still open the floor, or begin the questions twice
- [x] [Correctness] "Back" during the questions was answered as if it had worked; past the last scene of a recording it asked something
- [x] [Spec] After the last scene, "go on" and the closing words also go back to the product that was on

### Not fixing

- The bar's **Go on** doesn't compare the page: the owner is looking at it when they press. By voice it is compared, and the scene begins again when it is another page.
- Anybody in the room can end it by voice. They can say "stop" to a presenter too, and nothing is lost: it is there to be started again.
- `ShowDesk` holds the words for the model as well. Splitting them would spread one thing over two files.
