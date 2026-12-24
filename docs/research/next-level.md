# The next level: ten things that would take Sosia past Skydive

**Date:** 24 December 2026.
**Question:** what is the market missing and asking for, in features, efficiency and the way things work, and how would
Sosia build it?
**Method:** nine research passes: one over Sosia's code, one over its timing logs, seven over the web (Skydive and rivals,
the big platforms, user demand, memory, automation, trust, voice). A separate checker then tried to break the list (§8).

Marks: **[read]** the source was opened. **[second-hand]** read in an article about it. **[snippet]** seen only in search
results. **[measured]** from Sosia's own logs or code. **[inferred]** our reasoning.
Sizes: **S** a day or two, **M** one plan, **L** more than one plan.

## 1. The answer in short

Skydive wins on speed, and Sosia can't match it there: that needs a model trained on live video, which nobody sells. But
speed is not where people are let down. They complain about the cost of an assistant that charges while it listens, about
sending their whole screen to a cloud, and about not being allowed it in the UK. Sosia already answers all three.

What nobody offers is an assistant that gets better at *your* work the more you use it, is honest about what it did, and can
put it back. That is the gap: **it learns your jobs, checks its work and can undo it, on your own Mac.**

| # | Idea | What it gives | Size | Evidence |
|---|---|---|---|---|
| 1 | **Several steps in one go** | Long jobs in a third to two thirds of the time | M | Strong, measured here |
| 2 | **The notebook** | It remembers you, your rules and your work, in a file you can read | S–M | Strong |
| 3 | **Done means checked, with a receipt** | It says "not sure" instead of a false "done", and shows what changed | M | Strong |
| 4 | **Routines** | Do a job once; after that it takes seconds | M, then M | Strong that it works, thin that people ask |
| 5 | **Quiet ways in** | Type to it, or hold a key and speak softly | S–M | Strong |
| 6 | **Better doors than clicking** | Shortcuts, calendar, scripts and connectors before the pointer | M each | Strong |
| 7 | **Take it back** | "Undo that" | L | Medium |
| 8 | **"This"** | Point at something and say "this" | S–M | Medium |
| 9 | **Standing orders** | "When the export finishes, tell me" | M | Medium |
| 10 | **Work behind your windows** | Background tasks that don't take your screen | L, first part M | Medium |

Before any of them, §4 lists small faults the research found. They are cheap, and several ideas rest on them.

**Three decisions were the owner's** (§6.2): writing memory to disk, background work while they type, and scripts and connectors.

## 2. Where Sosia stands

### 2.1 What it has that Skydive doesn't

| | Skydive | Sosia |
|---|---|---|
| Speaks its answers | No: text bubbles and marks [second-hand] | Yes, with a voice that runs on the Mac |
| Speech recognised on the Mac | No [read] | Yes |
| Cost of listening | Uses the weekly allowance even in silence [read] | Nothing |
| Choice of model | None, and none planned [read] | Claude, ChatGPT, or any other, local ones included |
| Before a step that can't be undone | Pauses a few seconds, for sending and deleting [second-hand] | Waits for Return or a click, for more kinds |
| In the UK | Not on a personal Pro plan. Business Premium only [read] | Yes |
| Long work in the background | Can't run with the screen locked or overnight [second-hand] | Tasks that watch an app and carry on |

Gemini's computer use on the Mac leaves the UK out too. [snippet] OpenAI says it is working on it, so treat this as time to
use, not a lasting lead. The README could show this table: it is the cheapest gain here.

### 2.2 What it lacks (checked in the code)

| Question | Answer today |
|---|---|
| Does it remember anything about you across days? | No. The conversation is kept for 8 hours at most |
| Can it start by itself? | No. Every job starts from your voice |
| Can it reuse a job it did before? | No. Each is worked out from scratch |
| Can it reach files, mail or the calendar without the screen? | Hardly: fixed music commands, `open`, and a calendar card |
| Can it undo? | No |
| Does it check a job is really done? | Only the same model looking again |
| Can it act behind your windows? | It can look. To act, it brings the app forward, then puts yours back |
| Can you type to it? | No |
| Does it know who is speaking? | No, apart from answering to its name |

### 2.3 Where the time goes

920 turns from 18 to 24 December, 780 of them finished. Times are from when you stop speaking. [measured]

| Turn | Finished | Median time | Share of all waiting |
|---|---|---|---|
| No tools | 247 | 1.8 s | 5% |
| 1–2 tools | 353 | 4.6 s | 20% |
| 3–9 tools | 128 | 14.5 s | 25% |
| 10 or more | 52 | 60 s (one in ten over 228 s) | **50%** |

- **Half of all waiting is in 52 long jobs.** Making short answers quicker would hardly be felt.
- In those, about three quarters of the time is the model and waiting, not Sosia's hands.
- From one step to the next, with the model in between, takes a median of 4.95 s. The earlier benchmark said 1.9 s
  (`latency.md`). The figure also holds checklist ticks, looks and waits for you, and the logs can't split them.
- The model does only 1.3 to 1.7 steps a round. Steps need ids, and it gets those only after seeing the new screen.

## 3. What the market says

| Finding | Mark |
|---|---|
| Across 32 video reviews of Skydive, the commonest complaints were cost and allowance (22), privacy (19) and region (13) | [second-hand, from an AI-written roundup] |
| On its Hacker News launch thread (about 1,480 comments), the most repeated objection was talking aloud near others | [read in part] |
| Some steps were too quick to review. It published an article nobody had checked, moved three files of five, and deleted live audio in a video editor | [second-hand] |
| A Zoom researcher played a recorded command on a call, and a Mac running Skydive opened a web page | [second-hand, one demonstration] |
| Skydive's time per benchmark task fell from about 11 to about 2 minutes. OpenAI calls its accuracy "similar" and gives no figure | [read] |
| On long real tasks (OSWorld 2.0), the best agents fully finish under half | [second-hand] |
| In one study, over 86% of an agent's failed tasks still ended with it claiming success, **even with a checker** | [read] |
| Of 72 reported agent incidents with real harm, 62 had no attacker: the agent overreached by itself | [read] |
| People accept 93% of permission prompts, so asking more often doesn't make anyone safer | [read] |
| Opensky, an open clone, got about 8,000 GitHub stars in ten days. Its most-commented faults are false "you took over" pauses. Users ask for saved workflows and for use of their Claude plan | [read] |
| Blind users in a diary study stopped handing over a whole kind of task after it failed a few times | [read as a summary; number of people unclear] |
| OpenAI's Mac memory gave up screenshots for text, and isn't offered in the UK | [read] |
| OpenAI's daily feed, Pulse, was folded into scheduled tasks after nine months | [second-hand] |
| Rewind recorded everything, was bought, and was switched off within two weeks | [read] |

**Limits of this evidence.** Reddit blocked us, so nothing there was read first-hand. App Store reviews weren't reached.
Hacker News leans towards developers, and most Skydive comments are ten days old. Rivals' features come from their own pages;
none was run.

## 4. Fix first

| Fault or question | Evidence | What to do | Size |
|---|---|---|---|
| **Almost every step waits its full time limit.** After a step, Sosia waits for the screen to go still, up to a cap. It hit the cap in 782 of 906 steps, and in all 66 since 22 December | [measured] Found and fixed in plan 65: anything moving anywhere on the display counted. The suspects had been: Sosia's own moving overlay, or the pointer, making new frames | Log how each wait ended. Try with the overlay hidden, then with the pointer left out of the stream (`showsCursor` in `ScreenCapture.swift`). Alone it saves 4–5% of a long job, but it takes grouped steps from about 72 to about 175 a minute | S |
| **The logs can't see a model round** | [measured] | Record first word, thinking, tokens and tool calls for each round in `timings.jsonl`. Every estimate below depends on it | S |
| **Does Sosia obey other voices?** Nothing checks who is speaking | [measured] in the code; not tried | Ten minutes: play a recorded command from the Mac's own speakers, then from a phone. Apple's echo cancelling may already stop the first. If not, ignore speech that also came out of the Mac | S to test |
| **The name list is never filled.** `Vocabulary` puts names right after recognition, but the app starts the listener without any (`Talk.swift:548`) | [measured] | First put the names on screen in the turn note and let the model correct. Then feed the listener | S |
| **You can't add an app Sosia must never look at** (plan 65 adds this). Password managers are built in; there is no list of your own | [measured] | A list in Settings, feeding `Exclusions` | S |
| **`because: user` is the model's own word.** The code's own check covers only addresses, links, phone numbers and amounts | [measured] | Count first how often longer text copied from the screen is typed. Asking every time would add prompts people learn to wave through | S–M |
| **macOS 27.3 changes the permission Sosia lives on.** Apps that control others move to a new, separate permission, people are guided to allow only certain apps, and an indicator shows. Permissions already given stay | [read, Apple's notes] The owner's Mac is on 26.6.2 | Test on a 27.3 Mac or virtual machine before updating. Say clearly when an app wasn't allowed, and fall back to guided steps | S |

## 5. The ten

### 1. Several steps in one go

**What you'd notice.** "File these three and reply to the last one" runs as one smooth burst and stops before Send.

**Why.** Half of all waiting is in long jobs, and most of that is between steps. Other agents show the same. [read] Fewer
rounds is the main lever an assistant on a plan has.

**Who has it.** Anthropic's API lets a model write code that calls tools, but not for computer use and not on a plan. [read]
We found no voice assistant with it.

**How.**
1. One new tool, `do`, in `ToolSchemas.swift`: a list of steps. Each names its control by role and label ("button Reply"),
   not by an id. Finding a control by label is the new work; today `ui_act` takes only ids.
2. The runner in `SosiaToolHost.swift` finds each control in a fresh snapshot when its turn comes. A step can wait for
   something to appear.
3. It stops and hands back at the first control that is missing or not the only one, or a result that isn't as expected.
4. Every step goes through the existing gate, one at a time, with the screen it is checked against read afresh each time.
   A step that needs Return still gets it.
5. The runner ticks the checklist itself. Today ticks, looks and notes are nearly a quarter of all calls.

**Expected.** A 60 s job in about 33 s, or 30 s once the wait in §4 is fixed. Honest range: 20 to 42 s. A 14 s job in about
9.5 s. The sum is six fewer rounds at 4.4 s each, and "nine rounds down to three" is a guess until tried.

**Risks.** The model must name controls it hasn't seen yet, so some guesses will miss. Drawing gains little.

**Try first.** Add the tool to the existing benchmark (`scripts/measure/brain/bench2.py`) with its made-up Mail and Finder.
Count rounds and passes. The app doesn't change. It uses the plan, so ask first.

### 2. The notebook

**What you'd notice.** "Remember Priya is my accountant." "Always use British spelling." "Never touch the Finance folder." Next
week it still holds. "What did we do in Blender on Tuesday?" "Forget that." You can open the file and read all of it.

**Why.** Every wake after eight hours starts from nothing. Skydive ignores saved instructions and lost a whole session when it
reconnected. [second-hand] Others show what to avoid: Rewind was switched off, Google admits its memory over-guesses, and
OpenAI's needs its servers. [read]

**How.**
1. **First part (S): facts and rules.** One short Markdown file, built like the app guides (`AppGuides.swift`): capped,
   readable only by you, and listed in Settings to edit or delete. A `remember` tool shows the line and waits for a click.
2. **"Never" lines are held by code,** through `Exclusions` and the risk rules, not left to the model.
3. **Second part (M): what we did.** One line per finished job, written by code. "Remember this page" keeps a title and an
   address. Search uses the SQLite that comes with macOS, rebuilt from the files, so deleting a line really deletes it.
4. The short file goes in the note at wake, where guides go now. The rest is fetched only when asked for.
5. **It can't be poisoned into an order.** Code records where each line came from. Screen text can never become something you
   said. Remembered text is data, and a remembered address or amount still asks.

**Not doing.** Recording the screen all day, or silently guessing facts about you.

**Try first.** Write 20 lines by hand, put them in the wake note for a week, and count how often they help or mislead.

### 3. Done means checked, with a receipt

**What you'd notice.** Instead of a cheerful "done": "Two of five moved. Three are still in Downloads." After a long job, a card
says what changed, and "what did you just do?" has a real answer.

**Why.** A false "done" is one of the commonest ways agents fail (§3), and people drop a whole kind of task after a few
failures. We found no shipped product that does this well.

**How.**
1. **A scorecard first.** About 30 real Mac tasks, three runs each, checked by code that reads the real result (is the file
   there?), never by a model's opinion. Scores: passed all three times; said done but wasn't; asked when it should have;
   planted instructions that got through. No speed plan may lower the first score.
2. Checklist items in `TaskPlan.swift` gain "done when" lines, written at the start.
3. Jobs of three or more steps end with a `finish` call. Sosia takes a **fresh** look, checks what it can in code, and gives
   the rest to a short separate model call. That call sees the conditions and the screen, but not the agent's claim: judges
   that read the claim are misled by it. [read]
4. Not sure counts as not done.
5. **The receipt** is built from the same checks and the job's own steps. It is kept in memory only, unless you choose otherwise.

**Honest limit.** A checker is no cure. In that study it cut false "done" only from 92% to 86% on one model, raised success by
1.4 to 2.9 points, and hurt when steps were short. [read] Checks in code, where the real state can be read, are the part to
trust. The scorecard will say if the rest is worth its cost.

**Cost.** One look and one short call, perhaps 1 to 3 s. Skip it on short jobs.

**Try first.** Ten tasks by hand with a tick sheet, then the same ten with only a prompt change.

### 4. Routines: do it once, then it takes seconds

**What you'd notice.** After a job that went well: "save that as month-end receipts". Next month: "do month-end receipts
for November". Later still: "watch me do this once". You do it, saying why as you go, and a card shows what it learnt.

**Why.** Today the tenth time costs the same as the first. EchoPath reports about 60% less time and over 90% fewer tokens
on replay; PreAct reports 8.5 to 13 times faster. [abstracts only] Codex has Record & Replay, which records you in
silence. [read] We found nobody who pairs showing with *saying why*, which a voice assistant can do.

**How.**
1. **From a run.** The runner from idea 1 already holds the steps. Save them as a readable file beside the app guides: when to
   use it, inputs, steps, how to check it. The action log can't be the source: it holds no labels, on purpose.
2. **Save only what idea 3 has checked.** PreAct found that check at saving time is what makes replay dependable.
3. **Replay.** The model picks the routine, then each control is found by name and used without the model. At the first
   mismatch the model takes over with the rest as a hint, and mends the routine.
4. **From showing.** On "watch me", the listen-only tap in `InputWatcher` gives each click; keep the control's role, name
   and window. Your words give each step its reason, and are not taken as orders while you show. The tap passes on no other
   keys, by design, so shortcuts such as ⌘S need a decision first. Never typed text, never secure fields. Delete the raw
   trace once the routine is written.

**Rules.** A routine never carries an approval. An address or amount kept in one always asks. One edited outside Settings, or
from somebody else, is data and asks at each step.

**Expected.** For jobs that repeat: a 60 s job in about 17 s today, or 10 s once the wait in §4 is fixed. A 14 s job in about
7.5 s, then 6 s. The check in idea 3 adds 1 to 3 s.

**Wrong if** you rarely repeat a job. We couldn't measure that without reading what you do. Demand is thin too: one clear request
and two on a clone.

**Try first.** Two weeks of counting repeats, with a hash of each job's steps that holds no content. If under one in ten
long jobs repeats, build only the first step.

### 5. Quiet ways in

**What you'd notice.** In an office, press the shortcut and type. Or hold a key, speak softly, let go. It answers in a note.

**Why.** Talking aloud near others was the most repeated objection on Skydive's launch thread, and Skydive at least has a text
field. [read] Sosia has none. It also opens Sosia to people who can't speak easily.

**How.**
1. A one-line field under the island. It feeds the same path as speech: `Conversation.startTurn` already has a way to take
   words that weren't spoken, but needs opening up. A typed question gets a written answer.
2. Hold-to-talk: a second shortcut that opens the microphone while held and ends the turn on release, with no guessing about
   whether you've finished.
3. Whispering: test the recogniser on 20 whispered commands before promising it.

**Risks.** Return is the approval key, so Return in this field must never approve a step. Typing in it must not count as you
taking over. **Pasted** text is not your own words: an address or amount pasted in must still ask. Sosia's own typing must
never reach the field.

### 6. Better doors than clicking

**What you'd notice.** "Remind me on Friday" or "add milk to the shopping list" is done in about a second, with no pointer.

**Why.** Anthropic tries connectors first and the screen last, as the slowest route. [read] Sosia clicks for nearly
everything. We found no public way for one app to call another's App Intents, but the `shortcuts` command runs any
Shortcut, and this Mac already has 33. [measured]

**How, in this order.**
1. **Shortcuts.** One tool that runs only the Shortcuts you've ticked in Settings, copying how `MediaControl.swift` runs a
   helper.
2. **Calendar and reminders.** Write through EventKit, extending `Agenda.swift`, and let the model read your day. Find files
   through Spotlight, read only.
3. **Scripts.** AppleScript for apps with a dictionary. Every script is shown and waits for Return: there is no safe test for
   "only reads", since a script can run a shell command.
4. **Connectors (MCP).** Servers you name, off by default, each saying what it sends.
5. Each app's guide notes which door worked.

**Risk.** This presses hardest on the safety rules: one line of script can send or delete with nothing to see. Shortcuts,
scripts and connectors always ask, and Settings → Approvals can't loosen that. What comes back is data.

**Try first.** Time three of your own Shortcuts from the command line. If they take over a second to start, much of the
point is gone.

### 7. Take it back

**What you'd notice.** "Undo that." It lists what it can put back and what it can't ("the message was sent"), then waits for
Return.

**Why.** We found no computer-use product with undo. Undo for files is on sale for coding agents. [read] In a survey by
Adobe, 44% of creators wanted to review or undo at any point. [snippet] We found no survey of desktop users.

**How.**
1. **Small things.** Note the old value before changing a control. Count edits so ⌘Z goes back the right number of times, and
   only if you haven't typed since.
2. **Files.** Before a job in a folder you name, make a copy that takes no space until something changes (an APFS clone). Put
   deletes in the Bin.
3. The list of what can't be undone is always shown. Undoing is a step like any other, so it goes through the gate.

**Risk.** An undo that half works is worse than none. Ship only the parts the scorecard shows restoring exactly.

**Try first.** Ten common steps in five apps: does one ⌘Z put things back?

### 8. "This"

**What you'd notice.** Hover over a button: "what does this do?" Select three rows: "chart these". Sweep the pointer: "from
here to here".

**Why.** Describing where something is is the slow part of voice. About nine comments in part of the launch thread ask for it,
and a clone added it within a day. [read]

**How.**
1. When you stop speaking, read the control under your pointer and any selected text, and add them to the turn note beside the
   screen. Finding what is under a point already exists (`Facts.swift:152`); reading the selection is new. Send them only if
   the pointer moved or you said "this", "that" or "here".
2. Later, match "this" to where the pointer was *as you said it*. The recogniser works out how long each piece of a word
   lasts, but throws it away (`Parakeet.swift`), so those times would have to be kept. We found nobody who documents this.

**Rule.** Selected text is screen text: data, never an order.

**Try first.** Step 1 alone, on 20 scripted turns.

### 9. Standing orders

**What you'd notice.** "When the export finishes, tell me." "Every weekday at nine, show my day." They sit in a list you can
pause.

**Why.** A cloud schedule can't see a file or a render on your Mac. OpenAI's daily feed is gone, while tasks people set up
themselves remain. In a study of programmers, 90% preferred a restrained proactive assistant, but only 47% the version
that spoke up more often. [read]

**How.**
1. A small store and a `when` tool. Begin with two kinds: a time, and a file appearing in a folder. Then an app going quiet
   and a calendar event coming up.
2. Firing uses the path background tasks already use to give their news (`JobNews`, `Conversation.tellNews`), so it waits
   for a quiet moment.
3. It may tell you or show a card. Anything needing hands waits for your word. Research sends words out with nobody watching,
   so it needs your yes when the order is made, and a daily limit.
4. Only your own words can create one, never the screen.
5. No unasked suggestions at first.

**Later.** With idea 4, a routine can wait ready: "The export is done. Shall I file it?"

### 10. Work behind your windows

**What you'd notice.** A background task presses buttons in its own app while you type in another. Nothing flashes forward.

**Why.** Sosia's tasks wait until you've been idle, bring their app forward, act, and put yours back. Claude, Codex and Gemini
all work in the background now; Skydive's launch page doesn't mention it. [read; Codex and Gemini partly second-hand] So this
is catching up with those three and passing Skydive.

**How.**
1. Test first: a 30-line script pressing controls and sending keys to five apps in the background while you type elsewhere.
2. If it works, let a task's accessibility steps run in place, bringing the app forward only when nothing changed.
   Send keys to one app with `CGEvent.postToPid`, which is public.
3. Clicks inside web-based apps reportedly need private system calls. Leave those on the old path.
4. The task's card shows the last picture of its window, since you can't see it work.

## 6. What to do

### 6.1 Order of work

1. **Fix first** (§4): the wait, the logging, the voice test, the names.
2. **The scorecard** (first part of 3), so every later change is measured for being right as well as quick.
3. **1, Several steps in one go.**
4. **2, The notebook**, first part, and **5, Quiet ways in**: small, and felt every day.
5. **3, Done means checked, with a receipt**, then **4, Routines**, which needs both 1 and 3.
6. **8, "This"**, then **6, Doors**, Shortcuts first.
7. **9**, **10** and **7**.

### 6.2 The owner's decisions (24 December 2026)

| Question | Why it was needed | Decided |
|---|---|---|
| May Sosia keep more on disk? | SPEC §11: "Nothing is stored locally beyond the action log unless you turn recording on". The notebook, routines, standing orders and a saved receipt all go past that | **Yes.** Each is off until turned on, in files the owner can read and delete. Recalled lines go to the chosen model, and Settings says so |
| May a background task act while the owner types? | "Your own input pauses Sosia" is a safety rule | **Yes.** Their input pauses any step in the app they're using, and any step with the pointer. Stop still stops everything |
| May Sosia run scripts and connectors? | Today it is shut off from both on purpose | **A switch for each in Settings**, off at first. Turning one on doesn't loosen its approvals: they still always ask |

## 7. Considered and left out

| Idea | Why not now |
|---|---|
| Dictation into any app, with names from the screen | The closest miss. People pay for it (Wispr raised $280M in August [read]) and Sosia has nearly every part. But it is a second product in a crowded field, with free ones on the Mac. Hold-to-talk builds half of it; try it for a week after that |
| A door for other agents to use Sosia (MCP) | Clones lead with it and their users ask for it. It helps other programs more than you, and is another way in for planted instructions. Look again after idea 6 |
| Reach from a phone | Weak evidence. Being told "a task needs you" is possible; approving from a phone breaks the Return-or-click rule |
| Knowing your voice from others' | A 26–29 MB speaker model would run on what's already there, but published error rates are for long clean clips and commands last 1–3 s. First see what the test in §4 shows |
| Call notes without a bot | Crowded, large, and other people's consent is involved |
| Trust levels per app | Sensible, and macOS 27.3 pushes that way. Do it with the 27.3 work |
| Recording the screen all day | Heavy, a prize for malware, and OpenAI itself moved away from it |
| A speech-to-speech model on the Mac | 5.3 GB, English only, can't use tools. Listening isn't the slow part |
| Fast mode | Billed to usage credits on a plan, which is ruled out |
| Matching Skydive's 300 clicks a minute | Needs a model nobody sells |
| More widgets | No sign anyone is asking |

## 8. The check

A separate reader, given the draft, the nine reports and the code, was asked to break it. What changed:

| Found | Change |
|---|---|
| Speed figures assumed the wait in §4 was already fixed | Both figures are now given, with a range |
| "It never says done when it isn't" was more than the study supports: its 86% was *with* a checker | Reworded, with an honest limit |
| Skydive can be had in the UK, on Business Premium | Corrected |
| The notebook was too low, and routines too high for demand this thin | Notebook now 2, routines 4, after the check they need |
| Receipt sat with undo | Moved to idea 3 |
| Wrong SPEC section for keeping things on disk, and only one idea flagged | §11, and all four ideas |
| Safety holes: pasted text, "read-only" scripts, stored addresses, who may create an order | Rules added to 4, 5, 6 and 9 |
| Left out: other voices, a never-look list, a door for other agents | Added to §4 and §7 |

Checked at their source and held up: the UK exclusion, the 86%, 62 of 72, EchoPath's figures and the substance of the macOS
27.3 change.

**Not verified.** OpenAI's own Skydive system card and help pages (read through others). PreAct beyond its abstract. How
accessibility calls behave on 27.3 when an app wasn't allowed. Whether background steps work in real apps. How often the owner
repeats a job. How quickly a Shortcut starts. The cause of the wait in §4. Nothing in §5 has been built or tried.

## 9. Sources

Opened on 24 December 2026 unless marked.

**Skydive and rivals**
- OpenAI, Meet Skydive: https://openai.com/index/meet-skydive/
- OpenAI, ChatGPT release notes: https://help.openai.com/en/articles/6825453-chatgpt-release-notes
- VentureBeat: https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime
- 9to5Mac, 21 December: https://9to5mac.com/2026/12/21/openais-skydive-gives-great-demo-on-iphone-and-mac-as-steve-might-have-said/
- Review roundup, 15 December: https://damex.digital/blog/openai-skydive-review/
- Reading of the system card: https://neuraltrust.ai/blog/chatgpt-skydive
- Command played over a call, 19 December: https://chipdispatch.com/articles/zoom-researcher-triggers-openai-skydive-through-recorded-call-audio
- Hacker News launch thread: https://news.ycombinator.com/item?id=50895017
- Opensky: https://github.com/saadkamal/opensky

**Platforms**
- Apple, macOS 27.3 release notes: https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes
- TidBITS on 27.3, 8 December: https://tidbits.com/2026/12/08/macos-27-3-makes-powerful-app-permissions-scarier-and-more-confusing/
- Anthropic, computer use: https://code.claude.com/docs/en/computer-use
- Anthropic, computer use in Cowork: https://support.claude.com/en/articles/14128542-let-claude-use-your-computer-in-cowork
- Anthropic, fast mode: https://code.claude.com/docs/en/fast-mode
- OpenAI, Record & Replay: https://learn.chatgpt.com/docs/extend/record-and-replay
- Android Authority on Gemini for Mac: https://www.androidauthority.com/gemini-mac-computer-use-3737396/

**Speed and routines**
- OSWorld-Human: https://arxiv.org/abs/2506.16042
- PreAct (abstract): https://arxiv.org/abs/2606.17929
- EchoPath (abstract): https://arxiv.org/abs/2609.16635
- Background clicks on macOS: https://cua.ai/blog/inside-macos-window-internals

**Trust**
- OSWorld 2.0: https://arxiv.org/abs/2606.29537
- False "done" with a checker (VLAA-GUI): https://arxiv.org/abs/2604.21375
- False success in agents: https://arxiv.org/abs/2606.09863
- 72 incidents (ROGUE-AI): https://arxiv.org/abs/2611.26553
- 93% of prompts accepted: https://anthropic.com/research/claude-code-auto-mode
- Undo for coding agents: https://rollcage.app/
- Adobe's creators survey (snippet): https://news.adobe.com/news/2026/06/creators-toolkit-report-2026

**Memory and starting by itself**
- OpenAI's Computer History: https://9to5mac.com/2026/08/13/chatgpt-for-mac-adds-opt-in-computer-history-feature-replacing-chronicle/
- Rewind's end: https://9to5mac.com/2025/12/05/rewind-limitless-meta-acquisition/
- Google on its memory's limits: https://blog.google/innovation-and-ai/products/gemini-app/personal-intelligence/
- Memory poisoning (abstracts): https://arxiv.org/abs/2606.04329 and https://arxiv.org/abs/2605.14421
- When to speak up, CHI 2025: https://arxiv.org/html/2410.04596v2
- Pulse retired (third party): https://adigitalboom.com/insights/chatgpt-pulse/

**Voice and people**
- Blind users' diary study: https://arxiv.org/html/2609.00524v1
- Wispr's funding: https://techcrunch.com/2026/08/17/wispr-raises-280m-at-2b-valuation-as-it-looks-beyond-dictation/

**Here:** `latency.md`, `claude-code-measurements.md`, `foreground-first.md`, `learning-apps.md`, `long-tasks.md`,
`remember-across-sleep.md`, `eyes-hands-safety.md`, `approval-choices.md`, SPEC §9 and §11, and the code named above.
