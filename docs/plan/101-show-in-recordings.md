# Plan 101: Show Sosia in recordings

The owner wants to film Sosia building a game. Recordings leave Sosia out: its windows are made with `sharingType = .none`. "yes add the
recording switch".

## What it does

Settings has "Show Sosia in recordings", off at first. On, other apps' recordings, screenshots and screen sharing show the island, the cards, the
notes and the edge light. It counts at once, and stays until turned off.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Does Sosia then see itself? | No | Eyes leaves out Sosia's whole app by its process, in every filter, and throws a picture away if a window of its own wasn't left out. That was there before (plans 06 and 65), and doesn't rest on `sharingType` |
| By voice? | No, a click in Settings | It shows other people what the cards say |
| Off by itself after a while? | No | A recording would lose Sosia half way. The row says that screen sharing shows it too |
| A recording's own preview on the screen | Sosia may see itself in that | It is another app's window, and what is in it is data, as always |

## Checklist

- [x] The switch, saved, off at first, and used at start
- [x] The windows there are and the ones made later follow it
- [x] Sosia can say why it isn't in a recording, and show the row
- [x] Tests: off until turned on; both kinds of window follow
- [x] Checked with real captures, on a small window made the same way (27 December): macOS's own screenshot tool saw 0% of it off, 100% on, 0% off again; a capture that leaves the app out, as Eyes does, saw 0% each time
- [ ] Tried by the owner

## Code review — 27 December 2026, against d6828be

- [x] [Spec] The test covered one kind of window — the question and the typing field are in it too
