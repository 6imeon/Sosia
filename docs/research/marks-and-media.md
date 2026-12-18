# Changing drawings, and playing music without pausing it

**Date:** 2026-12-18
**For:** plan 14. The owner's report of 18 December 2026: "when it draws on screen and I ask it to make a change
of a drawing it redraws everything"; "write hello, then draw a clock: it should tell which is which and change
each on its own"; "if I tell it to play a playlist in Spotify it plays it, then says it's playing, which pauses
it".

## 1. Why a change redraws everything

### 1.1 What the model can do today

| Tool | What it does | What it returns |
|---|---|---|
| `highlight` | Adds a box | "ok: highlighted for 8 s" |
| `draw` | Adds one pen mark (arrow, circle, underline, tick, cross or line), with an optional label | "ok: drawn for 8 s" |
| `write` | Adds a few words | "ok: written for 15 s" |
| `clear_marks` | Takes every mark away | "ok" |

Nothing names a mark, and nothing changes one. A clock is about 15 marks: a circle, two hands and 12 numbers.
To make its numbers Roman or blue, the model's only route is `clear_marks` and a full redraw. The redraw also
loses "hello", which the user never asked to change.

### 1.2 What the overlay holds

`Overlay` keeps a list of `Mark`s, each with a serial number, its kind (box, sketch strokes, or a note of text),
its frame, a label and whether it is sticky. A drawing with a label is two marks: the strokes and the note. Marks
that aren't sticky are removed by a timer that holds their serial.

`MarksView` keys its layers by serial. It adds layers for new serials and removes them for gone ones; a mark
whose serial is kept but whose content changed is **not** redrawn. So an edit needs one change in the view: when
a kept serial's mark differs, swap its layer, with a short fade rather than drawing it on again.

### 1.3 The design

**Every mark the model makes gets an id**, such as `m4`, returned in the tool's result. `draw`, `write` and
`highlight` also take an optional **name**, such as "clock" or "hello". The parts of one picture share a name, so
"make the clock blue" is one change. Ids are given by the tool host, counted up for the session, so an id is
never reused for something else.

**A new tool, `change_marks`**, takes a list of changes. Each change aims at an id or a name, and may:

| Field | Effect |
|---|---|
| `color` | Recolours strokes and words; a highlight keeps the orb's colour |
| `text` | Rewrites a writing, a drawing's label or a highlight's tag; words keep their centre, so "3" becoming "III" stays round its spot, and stay on their screen |
| `size` | Resizes a writing's words |
| `move` | Moves it by `[dx, dy]` in model space |
| `sticky` | Keeps it until cleared, or lets it fade as usual |
| `remove` | Takes it away |

One call can change all 12 numbers of a clock: twelve `{id, text}` entries. Every change is checked first; if
any aims at nothing, nothing changes, and the result lists what is on screen so the model can try again. Called
with no changes, it only lists. The list is short: id, what it is, its words, its name and its colour.

`clear_marks` stays, for "clear the screen".

Recolouring keeps a drawing's strokes exactly, because they are stored, not drawn again from a seed. A timer
only removes a mark that is still not sticky when it fires, so making a mark sticky after the fact holds.

### 1.4 The prompt

The model must know when to reach for it:

- Give the parts of one picture the same name.
- To change part of what is on screen, use `change_marks` on its id or name. Never clear and redraw to change one
  part.
- Make a drawing sticky when the user may want to change it, such as a clock or a diagram.

### 1.5 Left out

| What | Why |
|---|---|
| Drawing many marks in one call | The model already sends several tool calls in one response; it runs them in order |
| Reshaping a drawing (a circle into a square) | Remove it and draw the new one; the rest stays |
| Adding a label to a drawing that had none | Write it as its own mark with the same name |

## 2. Why "play" became "pause"

### 2.1 What happened

The action log (`~/Library/Logs/Sosia`) has the run. Times are from 18 December, Spotify 1.3.13:

| Time | Step | Result |
|---|---|---|
| 08:58:28.881 | `click` on the playlist's play button (by point; Spotify's controls show as a scroll area) | ok |
| 08:58:30.587 | `key space` in Spotify | ok |
| 08:58:35.569 | The user moved the mouse | Sosia paused |

The click started the playlist. Space in Spotify is play/pause, so the key press 1.7 s later paused it. The
model couldn't see that it was playing, so it pressed again to "make sure". Speaking had nothing to do with it:
Sosia's voice goes through its own audio engine, and other apps' audio is ducked to the minimum.

### 2.2 The fix

Play buttons and media keys **toggle**, so pressing one twice undoes it. Spotify and Music both have
AppleScript commands that **don't** toggle (`Spotify.sdef`, checked on this Mac):

| Spotify | Music | Meaning |
|---|---|---|
| `play` | `play` | Resume; does nothing if already playing |
| `pause` | `pause` | Pause; does nothing if already paused |
| `next track`, `previous track` | the same | Skip |
| `play track "spotify:playlist:…"` | `play playlist "name"` | Start a playlist |
| `player state` | `player state` | `playing`, `paused` or `stopped` |

**A new acting tool, `media`**, with `action` play, pause, next, previous or status, an optional `app` (Spotify
or Music; by default the one that is running, else the one playing), and for play, a Spotify `uri` or a Music
`playlist` name. After play, pause or a skip it waits half a second and reads the state back, so the model is
told "playing: Song by Artist" and has no reason to press again.

The prompt says: play buttons and the space bar toggle; for Spotify and Music use `media`; to check whether
something is playing, use `media status`, never a second press.

### 2.3 How it runs

- **`osascript` as a child process**, not `NSAppleScript` in Sosia. The first Apple Event to an app shows macOS's
  "Sosia wants to control Spotify" prompt, and the call waits for the answer. In a child process that wait is
  off the main thread, so the island and Stop keep working.
- **The model's words are never put into a script.** The script is fixed text; a playlist name or URI goes in as
  an argument (`on run argv`), after `--`. Without the `--`, `osascript` reads an argument that starts with a dash
  as another `-e` line of script, which could run a shell command (found in review). A Spotify URI must also match `spotify:(playlist|album|track|artist|show|episode):`
  and a base-62 id, or an `open.spotify.com` link, which is turned into one.
- **Permissions.** The hardened runtime needs `com.apple.security.automation.apple-events`, and the app needs
  `NSAppleEventsUsageDescription`. If the user says no, macOS returns error −1743; the tool says how to allow it
  in System Settings → Privacy & Security → Automation.
- **The first-time prompt.** Answering it takes a click, which is the user's own input and ends the step. If
  the script waiting on the prompt were killed then, the prompt could go with it. So every request reads the
  player first: a read-only script, and the first Apple Event, so the one that waits on the prompt. When the user
  takes over, the step ends at once as usual, but that read is left to finish (up to 2 minutes), so the prompt
  stays up to be answered. Nothing that changes the player runs until the read is back.
  `AEDeterminePermissionToAutomateTarget` was tried first and dropped: on macOS 26 it blocked for good, even
  without asking, and took Sosia's hands with it.
- **Time limit.** 30 s; then the child is stopped and the tool says so.
- **Both apps open.** With no app named, the one that is playing is used, else Spotify.
- **Safety.** It is a normal acting step: the risk rules (a reason from the screen asks first; an excluded app is
  blocked), the user's input pauses it, Stop stops it, and the action log records the action and the app, never
  the playlist name. Playing music is reversible, so it never needs Return.
- **`status` doesn't launch anything.** If neither app is running it says so.

### 2.4 Left out

| What | Why |
|---|---|
| Other players (browsers, Podcasts) | No reliable scripting; the prompt rule still stops double presses |
| The system's Now Playing (MediaRemote) | A private framework |
| Searching Spotify by name | Its scripting can't search; the model finds the playlist in the app, as now |
