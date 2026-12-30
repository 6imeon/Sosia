# Research: Sosia as the presenter

**Date:** 2026-12-29
**Question:** Can Sosia present a slide deck, or walk people through a live product, by voice, from documents or a repository it was given, and never touch
anything it wasn't told to?
**Answer:** Yes. Nearly all the parts are here. What is new is a script that is written first, approved by the owner, and then run **with no model between
the steps**.

## What others do

| Kind | How it works | What goes wrong |
|---|---|---|
| Agents that drive the product ([Karumi](https://www.ycombinator.com/launches/OoI-karumi-your-ai-demo-agent-24-7)) | A model works a browser in a video call and decides as it goes | The voice and the screen drift apart, and "any wrong turn" is seen by everybody ([review by a competitor](https://supademo.com/blog/best-ai-demo-agent-tools)) |
| Agents that play recordings ([Supademo](https://docs.supademo.com/ai-demo-agent/getting-started)) | Trained on documents, then plays approved demos. Topics to avoid, a readiness check before it is published | It isn't the live product |
| Avatars over slides ([Jotform](https://www.jotform.com/ai/presentation-agent/), [Docsie](https://www.docsie.io/solutions/ai-avatar-presenter/)) | Reads the slides aloud, answers questions from the deck, jumps to a slide | Slides only |

All of this is what the makers say, or their competitors. No independent test was found. None describes an approval of each step before the live run.
[One guide](https://supademo.com/what-are-agentic-demos) says prices, plans for the future, legal and security questions belong to a person.

**So Sosia should be:** the real product, like the first; a script approved beforehand, like the second; questions, like the third.

## How a good demo is made

| Finding | Source | For Sosia |
|---|---|---|
| Tell, show, tell: the problem, the thing, what it means | [Presales Collective](https://www.presalescollective.com/post/the-1-most-important-foundational-demo-technique-on-the-planet-tell-show-tell), [S. Hearne](https://simonhearne.com/2020/great-demos/) | The shape of every scene |
| A board wants to know what it means for the business, not how it is built | the same | The script asks who is watching |
| 125 to 160 words a minute | [Adobe](https://www.adobe.com/uk/express/learn/blog/how-many-words-for-a-presentation), [University of Melbourne](https://students.unimelb.edu.au/academic-skills/resources/communicating-in-class/presentations/speaking-clearly) | The time shown for each scene counts 145, and the pauses |
| Rehearse, and have pictures ready in case the product fails | [S. Hearne](https://simonhearne.com/2020/great-demos/) | A check of every step before. A fall-back picture is left for later |

How long a pause should be: see "What makes it feel live" below.

## What can be told what to show

| Program | How | Checked |
|---|---|---|
| Keynote | Scripting: start from a slide, next, previous, stop, the slide's number and its notes | Its dictionary, on this Mac |
| PowerPoint | Scripting: run the show, next, stop. It works on the show's window ([Apple's list](https://lists.apple.com/archives/applescript-users/2009/Sep/msg00334.html)) | **No.** PowerPoint isn't on this Mac. A `.pptx` opens in Keynote |
| Preview | Only open, close and print. **No page can be asked for** | Its dictionary, on this Mac |
| A PDF, by Sosia itself | PDFKit draws any page at any size | Yes |
| A web page or an app | Sosia's own steps, each found by name on a fresh look (plan 67) | Used every day |

So a PDF is shown by Sosia on a slide screen of its own. That is also the way out for any deck whose program can't be told: export it as a PDF.

## What Sosia has already

| Needed | There is | Plan |
|---|---|---|
| Voice and screen together | A sentence is said, and the step waits until it begins to be heard | 99 |
| Steps with no model between them | Lists of steps and routines | 67, 71 |
| Stay in one place | "Use this screen only", held by code and not by the model | 28 |
| Nothing irreversible by accident | The gate, and Stop | 6, 23 |
| Dim all but one thing | The finished review | 106 |
| Seen in a shared screen | "Show Sosia in recordings" | 101 |
| Not cut off by the room | Answering only by name, and "Only my voice" | 35, 83 |

## Why no model while it runs

| | A model decides each step | The script runs |
|---|---|---|
| Silence between steps | 1.5 to 4 seconds each | None but the app's own |
| Can say something wrong | Yes | Only what was approved |
| Can click something else | Yes | No |
| Needs the internet | Yes | Only for questions |

The model writes the script, changes it, and answers questions.

## What makes it feel live

**Question:** what makes a talk or a demo feel professional, and not like a film being played? Two searches, 2026-12-29: studies and
practitioners, and other products. **No study tests a computer presenting to a board.** What follows comes from classrooms, robots and sales calls.

Read: **✓** checked again by us in the source; **a** abstract or summary only; **s** search result only.

### Studies

| Finding | Source | Strength | For Sosia |
|---|---|---|---|
| Lighting what is being talked about helps people learn (103 studies) | [Schneider 2018](https://www.clearinghouse.edu.tum.de/wp-content/uploads/2018/12/CHU_KR-22_-Schneider_2017_Lernmaterial_Hervorhebungen.pdf) a | Strong | Keep the light. A moving pointer alone [did little](https://doi.org/10.1080/20445911.2022.2080831) a |
| Pauses of 0.6 s sound most natural, and 0.6 or 1.2 s between sentences. Public talks average about 1 s there | [Liu 2022](https://www.frontiersin.org/articles/10.3389/fpsyg.2022.778018/full) ✓ | Moderate: read text, about 60 people | Our 0.45 s is short |
| The high point and the end decide how the whole is remembered (174 effects, r = 0.58) | [Alaybek 2022](https://ideas.repec.org/a/eee/jobhdp/v170y2022ics0749597822000334.html) ✓ | Strong for experiences; not tried on talks | One part that matters most, and a planned last sentence |
| A story is still believed when a figure has faded (32% lost in a day, against 73%) | [Graeber 2024](https://doi.org/10.1093/qje/qjae020) a | Strong | Tie the main figure to one case |
| Key words on a slide beat sentences read aloud (57 studies) | [Adesope 2012](https://rex.libraries.wsu.edu/esploro/outputs/journalArticle/Verbal-Redundancy-in-Multimedia-Learning-Environments/99900601157101842) a | Strong | Never read a slide out |
| A robot that adapts to its listener is preferred, and feels more present. It doesn't teach better | [Axelsson 2019](https://aclanthology.org/W19-5940.pdf), [2023](https://doi.org/10.1145/3568162.3576958) a | Moderate, small | Reacting counts for more than polish |
| What seems unplanned seems more genuine, but also less good, and less so when much is at stake | [Rifkin 2023](https://doi.org/10.1093/jcr/ucac060) a | Moderate | Really respond. Don't act it |
| Made-up "ums" didn't help people remember | [Muhlack 2021](https://www.coli.uni-saarland.de/~trouvain/docs/Muhlack_et_al_2021.pdf) | Moderate | None |
| A livelier voice is found more engaging | [Fischer](https://www.sdu.dk/-/media/files/om_sdu/institutter/idk/prosody-pragmatics_files/speechmelodymatters_hri_v14.pdf) | Moderate, small | Our voice's pitch can't be set from our code. So it must come from the words |
| Saying sorry repairs little (22 studies) | [Esterwood 2025](https://deepblue.lib.umich.edu/handle/2027.42/195990?show=full) s | Moderate | One sentence, and on |

### People who do it for a living (opinion, or a seller's own figures)

- [Gong](https://www.gong.io/blog/sales-demos.md) ✓, 67,149 sales demos: none that led to a sale had more than 76 seconds of talk without a break. The winners had 21% more
  changes of speaker, and spent 12.7% longer on the next steps. That goes together; it needn't be the cause.
- [Cohan](https://greatdemo.blogspot.com/2020/02/seven-habits-for-stunningly-successful.html): the best result first, the rest by importance, more depth only when asked.
- [Duarte](https://www.duarte.com/blog/how-to-effectively-present-to-senior-executives/) and [Larson](https://lethain.com/present-to-executives/): for a board, first the summary and what is
  wanted of them, then talk. Don't hide problems.

### Other products

| Product | What to take from it |
|---|---|
| [Navattic](https://docs.navattic.com/agents/build/conversation.md) ✓ | A line is said word for word, or in the agent's own words. [Pretend buyers](https://docs.navattic.com/product-updates) ask a draft questions before it goes live |
| [Supademo](https://docs.supademo.com/ai-demo-agent/getting-started) | A short list of what matters most, and what to avoid |
| [Google Docs](https://support.google.com/docs/answer/13447609?hl=en) | What the model changed is marked in the text, and kept or not, one by one or all |
| [Descript](https://feedback.descript.com/feature-requests/p/problems-with-new-underlord-ai-features) | What to avoid: users say its AI overwrote their own work |
| [HeyGen](https://www.heygen.com/blog/how-to-edit-ai-videos-faster-with-ai-studio), [Arcade](https://www.arcade.software/features/scene-editor) | The picture beside the words, a strip of scenes, the time of each |
| [Synthesia](https://help.synthesia.io/en/articles/8825381-how-do-i-edit-with-ai-in-synthesia), [ElevenLabs](https://elevenlabs.io/docs/help-center/product/studio/studio/what-does-the-lock-icon-mean-in-studio) | Shorter or plainer for one line; a line that is locked |
| [PowerPoint's coach](https://support.microsoft.com/en-us/powerpoint/suggestions-from-speaker-coach) ✓ | It flags a pace outside 100 to 165 words a minute, repeated words, and reading the slide |

What people complain about in such products: the voice lagging behind the screen, rough joins between parts, losing the thread after a question
([a competitor's tests](https://supademo.com/blog/best-ai-demo-agent-tools), [reviews of one](https://www.producthunt.com/products/naoma/reviews)). None was found that lets you say which part matters most.

**Left out because it isn't true, or nobody knows where it comes from:** "93% of what we say is body language", eight-second and
ten-minute attention spans, "stories are remembered 22 times better".

## From slides to a product, and from one product to the next

Looked up on 30 December 2026, for plan 112. Nothing we found is about two products in one live demo: the demo tools sell tours of one
product, or several tours behind one link. So the first rows are what presenters say of any change of scene, and the last are facts about browsers.

| Finding | Source | What we do |
|---|---|---|
| People who can't tell in the first seconds what they are looking at are lost | [Thomas Maurer, Microsoft](https://www.thomasmaurer.ch/2020/01/how-to-create-great-tech-demos-and-presentations/), opinion | The product's name above the page; the script says why it goes there |
| Have the demo open and ready on another desktop, and switch to it | the same | Every product is opened before the first word |
| Moving to another case halfway confuses | the same | One case goes through both products |
| A lag at every change is tiresome | [Oracle-Base](https://oracle-base.com/blog/2014/01/05/public-speaking-tip-7-live-demonstrations/), opinion | Tabs, not pages loaded anew. A hint when it changes over more than four times |
| The deck sets the scene for the demo, and takes questions after it | [Measured, on DEV](https://dev.to/measuredco/how-to-do-great-live-demos-and-why-theyre-important-to-get-right-24lc), opinion | Slides and products in one script, in any order |
| What stays on screen during questions helps people think of them; close after them, not on them | [VirtualSpeech](https://virtualspeech.com/blog/different-ways-to-end-presentation-speech), opinion | The last thing stays; closing words after the questions |
| A page that is behind for over five minutes may have its timers run once a minute | [Chrome](https://developer.chrome.com/blog/timer-throttling-in-chrome-88), fact | The second product may not know yet: wait for the words, then load it again |
| Chrome puts pages to sleep that are long unused; they load again when shown | [Chrome](https://developer.chrome.com/blog/memory-and-energy-saver-mode), fact | The same. What was typed and not saved is lost, so a script shouldn't lean on that |

How fast it is here, in a Chrome of its own: a tab is shown in 1 to 14 ms (`scripts/measure/places.sh`).

## Limits to be honest about

- Reading documents sends their text to the owner's own model. It is asked first. Keys and hidden files are never read.
- A web page that moves things about needs the steps checked again. The check does that without a word being said.
- In a video call, the others hear Sosia only if the Mac's sound is shared.
- Answers come from the notes made from the documents. Outside them Sosia must say that it doesn't know.
