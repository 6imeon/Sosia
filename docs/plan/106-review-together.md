# Plan 106: Review together

**Date:** 2026-12-28
**Goal:** "Review this with me". You use your site, slides or app and say what is wrong. Sosia notes each thing with a picture and its place, and doesn't
interrupt.
**Based on:** `docs/research/review-together.md`, and the owner's note "Sosia Review Mode": its first version.
**Needs:** plan 105, for the terms. **State:** Built on 28 December 2026. To be tried by the owner.

## What it does

| The owner says or does | What happens |
|---|---|
| "Review this with me" | Sosia names the window it will watch. A frame round that window and a line on the island show that it is on |
| "This button is too close to the text" | A picture at the first sound of speech. A soft tick once it is saved. The island counts: "3 noted" |
| "Ooh, nice", or a word to somebody else | Nothing on the list. The picture goes |
| Something with two meanings | One short question, out loud |
| "Drop that one", "that's the same as the last" | Done, with a tick |
| "Pause the review", "go on" | Nothing is looked at in between |
| "Finish the review" | The list, with small pictures. Edit, join, delete, by hand or by voice |
| Esc twice | It stops. What was noted is kept |

## Each item

| Part | From |
|---|---|
| A title in a few words | The model |
| You said | Their exact words |
| It's called, it could be | Plan 105 |
| Seen | The model, from the picture |
| Place | Site: address, window size, how far down. Slides: number and title. App: window title |
| Pointed at | The thing under the pointer while they spoke, with a box round it in the picture |
| Priority | Only if they gave one. Sosia doesn't invent it |

It is saved as `review.md` beside a folder of pictures, as in the note.

## Decisions

| Question | Decision | Why |
|---|---|---|
| What does the model see, and when? | Each remark and its picture, as it is made | The owner's choice, below |
| Saved first, understood after | Words, picture and place are on disk before the model is asked | If the connection drops, nothing is lost: the item just has a plainer title |
| Does Sosia act during it? | No. It has no clicking, typing or opening then | The owner has the mouse. It also keeps their input from counting as a takeover |
| Which window? | Only the one named. Another window in front of it isn't in the picture. If they go to another app, it waits | The note |
| In a browser | The page alone. The tabs, bookmarks and address aren't captured, and pointing at one says nothing | The owner, 28 December 2026: their bookmarks and open tabs were in the pictures |
| Passwords | A password field is covered in the picture. An app the owner hides from Sosia can't be reviewed | SPEC §11. A card number in an ordinary field can't always be found, so the owner looks through the pictures before they go to an agent |
| Addresses | Without what follows `?`, and without what follows `#` unless it is a slide | They can hold keys |
| Where is it kept? | `~/Library/Application Support/Sosia/Reviews/`, with **Show in Finder** and **Delete** | The owner can read it and delete it |
| Does it go to sleep? | Not while a review is on. After ten minutes without a word it pauses and says so | Looking takes time |
| Replies | Ticks and the island's count. A question is spoken | "Stay quiet" |

**Left out:** agents and checking again (107), games (108), two people.

## Chosen by the owner

**The model sees each remark as it is made** (28 December 2026). Their words and one picture for each remark go to the model they use, as when they ask
Sosia about the screen. So it can ask "which one?" while they are still there, and the list is ready at the end. A coding agent gets nothing before they
press. Not chosen: nothing leaves until the review is finished. Sosia says this in a line the first time a review starts.

**Finish, one by one** (28 December 2026). All at once can come later as a second way to look at the same list.

## What changed while building

| Planned | Built | Why |
|---|---|---|
| A picture at the first sound, and one more if the window changed | The main picture is of the moment the pointer rested longest, with the first sound's when it rested nowhere. One more if it looks different by the end | A page is often scrolled in the middle of a sentence. The box then still fits its picture |
| New words cut short what the model was doing | They wait, and go to it together | A quick speaker would have cut it short every time, and nothing would have had a name |
| `note, change, join, drop, finish` | `note` also changes. `split` is new, and `show` brings back the last review | "The title is big and the footer is ugly" is two things |
| Delete | It asks once more, then moves the review to the Bin | |
| Sleep | A quiet spell pauses it after ten minutes; then Sosia sleeps as usual, and "go on" carries on. Stop ends it | |
| Numbers without gaps | A dropped remark's number isn't used again | Used again, the next one had no name, and could write over a picture |
| Google Slides: number and title | The slide's own address | The page doesn't give the number |

## Measured

On this Mac, of a small test window, without the search for password fields: the first picture 245 ms, so one is taken and let go when a review starts; those after it 82 to
118 ms, half of them within 90 ms. The three files take 8 ms.

## Checklist

### Before building
- [x] The owner's choice above
- [x] Three mock-ups in `docs/design/review.html`: Pins, Strip and Margin, each while they talk and when they finish
- [x] The owner picked Pins for both (28 December), with a better finish. Redrawn: **one by one**, the page itself lit where they pointed, and **all at once**, a marked-up proof
- [x] The owner says which finish: one by one
- [ ] On this Mac, in Safari and Chrome: which of address, element, `id` and classes really come, and how fast. Written into the research

### Build
- [x] `Features/Review`: the review, its items, `review.md`, its folder. No model and no window in it, so it can be tested
- [x] A clear picture of one window, at most 1,600 wide, and a closer one round what was pointed at
- [x] The picture at the first sound of speech; a second one if the window changed by the end
- [x] The pointer followed while they speak, and only then
- [ ] Places: Safari and Chrome, Keynote, Google Slides, any app. Built; seen working only once the owner tries it, as this needs
  Accessibility. PowerPoint once it can be tried
- [x] The mode: start, pause, go on, finish, Stop. No acting tools in it
- [x] The `review` tool: note, change, join, drop, finish. Remarks wait their turn if they come faster than the model
- [x] A tick of its own in `Cue`, softer than "done"
- [x] The frame, the island's count, the list
- [x] The first time: a line that says what goes to the model, and that an agent gets nothing before the press
- [x] Help: the Handbook, and an idea for the first days

### Test
- [x] Each row of the first table, with a pretend model and pretend windows
- [x] The connection lost halfway: every remark is still there
- [x] A password field is never in a picture. A key in an address never reaches `review.md`
- [x] Esc twice, a crash and a quit keep what was noted
- [ ] From the first sound to the picture: under 150 ms: the picture alone takes 90 (above),
  and the search for password fields comes on top. From the last word to the tick: under 500 ms: each remark
  leaves its time in the log, to be read after the owner's try

### Finish
- [x] SPEC: the mode, the tool, and in §11 the one place where pictures are written to disk
- [x] `sosia-code-review`, and its fixes
- [x] Tried by the owner: their site (works, 28 December), and a deck in Keynote with mistakes planted in it, before and after too (works, 29 December)

## Code review — 28 December 2026, against 59c4d81

One reader for all three axes, as this session had been long. No breach of the standards was found.

### Fixes
- [x] [Correctness] A dropped remark's number was used again: the next one was never named, and a joined picture could be written
  over. Numbers are used once
- [x] [Correctness] Password fields were looked for once, at the first sound, and a cut-short search counted as "none". They are
  looked for before and after each picture; if the two differ it is taken again, and if Sosia isn't sure there is no picture
- [x] [Correctness] With two windows of one app, the picture was of one and the address of the other. All of it is of the one
  named now, and in the other window the review waits
- [x] [Correctness] A new review left the last one's list on the screen, and its buttons changed the new review
- [x] [Correctness] The pointer was still followed after Stop, sleep or a pause, and after words that were no remark
- [x] [Correctness] Pasted text counted as the owner's own words, and words from before a sleep counted again
- [x] [Correctness] Called by name, Sosia answered to anything said in any app during a review. Only in its window now
- [x] [Correctness] Stop while a review was starting didn't stop it
- [x] [Correctness] A question could be asked over the owner's next remark. It waits until they have finished
- [x] [Correctness] News of a job was told in the middle of a review. It waits
- [x] [Correctness] A remark that was a question had no time of day with it, and a pause by the mouse stayed
- [x] [Correctness] A full disk lost a remark without a word. A notice says so
- [x] [Correctness] Joined into a dropped item, both were lost
- [x] [Spec] The model could take pictures of its own during a review. It can't now
- [x] [Spec] Tests through the talk loop: the question, "pause" and "go on" said, a full disk, a field that moves
- [x] [Spec] Reviews are in the README
- [x] [Standards] Files were written under the lock that the main thread reads

### Not fixing
- The finished list stays when Sosia goes to sleep by itself: the owner may be reading it. Stop takes it away
- Esc twice is tested on the list and on the watching, not through the whole app: the owner tries it

## After the owner tried it — 28 December 2026

The pictures had the whole browser in them, with the owner's open tabs and bookmarks. They went to the model, and with a review that is
sent, to the agent. The first plan took the whole window for every app, and nobody had thought of what else a browser shows.

- [x] macOS captures only the page's part of the window, for the pictures and for a game's film (plan 108)
- [x] The page is looked for before and after each picture. If it moved, the picture is taken again. Not found: no picture
- [x] A browser's own pages, such as bookmarks at the side, aren't taken for the page. What it draws over the page is cut off
- [x] The title is the page's. The window's can hold the name of the owner's browser profile
- [x] A tab or a bookmark under the pointer isn't noted
- [x] The size kept with a remark is the page's, for looking at it again
- [x] A review that starts as Chrome wakes waits for it, up to 2.5 seconds: it took 2.2 to say where its page is
- [x] Every size: a real Chrome with a bookmarks bar, from 500 by 480 to 2294 by 1402, half off the screen, and at half points. The
  page's own size and the picture's were the same each time (`scripts/measure/tabs.sh`). Finding it takes 8 ms
- [x] The list on screens from 1024 by 640 to 6016 by 3384, standing and very wide
- [x] Safari, which can draw a page on under its bars: tried by the owner (29 December)
- [ ] On two screens at once: only one was connected. Places left of and above the main screen are in the tests

Reviews from before this keep their pictures as they are. Looked at again, they show another size than now, so before and after stand
beside each other without a word on whether they are the same.
