# Plan 82: the home, through Home Assistant

**Date:** 2026-12-25
**Goal:** "Turn the kitchen lights down." "Tell me when the washing is done." "Pause the living room."
**Based on:** `docs/research/smart-home.md`. The owner has Hue and Smart Life lights, Sonos speakers and an Echo Show. All of them
work through Home Assistant, so Sosia talks to that alone.

## Design

| Decision | Choice | Why |
|---|---|---|
| Where it connects | One Home Assistant, at an address Sosia finds on the home network or the owner types. Off until turned on in Settings → Working → Your home | Anything that reaches out starts off |
| Signing in | In the browser, at Home Assistant's own page, with a proof only this Sosia can give (PKCE). The answer comes back to this Mac alone, at `127.0.0.1`. Sosia never sees the password | Tried first, against the test copy: it works |
| What is kept | The address in Sosia's settings; the renewable key in the Keychain. Signing out asks Home Assistant to cancel it | |
| Plain `http` | Only to an address at home, and only on a network the owner signed in on or allowed, known by macOS's mark for its router. Anywhere else must be `https` | A café may have a machine at the same address |
| How it talks | One WebSocket, open while the switch is on: every state arrives as it changes, and orders go the same way | Questions are answered at once, and "tell me when" costs nothing while it waits |
| Not the MCP way in | Sosia's own code sends a short, fixed set of orders. The model never writes a Home Assistant call | The MCP way can't group speakers or play a favourite, and one call there can touch things nobody named |
| One tool | `home`: `look`, `set`, `say`, `alexa`. It names devices as the owner does | The same for every model |
| What the model is told | The names of devices by room, once per conversation. States only when it looks | So "kitchen lights down" needs one step |
| What is left out | Settings of devices, hidden things, updates, and whatever the owner takes out in Settings | |
| What goes at once | Lights, blinds, fans, speakers, vacuums, humidifiers; heating from 10 to 25 °C; volume up to 60%, or lowered to any level; a scene made only of lights, blinds, fans, vacuums and humidifiers | Little can go wrong, and all but a vacuum's trip can be put back |
| What always asks | Locks, garage doors, gates, windows, opening a shutter, groups that hold any of these, valves, sirens, hot water, mowers, plugs, scripts, other scenes, heating outside that range, louder than 60%, and anything the screen asked for. Return or a click, whatever Settings → Approvals says | SPEC §11 |
| Letting one through | Settings lists plugs, scenes, scripts and shutters that needn't ask. Never a lock, a door or a siren | A lamp on a plug is still a lamp; only the owner knows |
| Alarms | Read only. Codes are never handled | SPEC §11 |
| Which one is meant | The exact name, then room and kind to choose between several. Still more than one: it asks which | "All" must be said: a room needs a kind with it |
| Done means looked at | After an order Sosia waits for the new state, up to 3 s, and says what it is | A lamp off at the wall doesn't answer |
| Undo | A light, blind, fan, humidifier, heating or a speaker's volume goes back to how it was, through plan 77's `undo`. Music and grouping can't, and undo says so | What played before isn't told |
| "Tell me when" | A standing order (plan 75) can wait for a device: a state, or a number above or below a limit, for some minutes if wanted | "Below 5 W for 3 minutes" is how a plug knows the washing is done |
| When it counts | The device must be seen not to be so first, and then to be so. Going out of reach is neither | A door that is already open isn't news |
| Music | A favourite by its name; else Music Assistant if the owner has it; else what the speaker itself can search | Sonos's own search in Home Assistant finds only the owner's files |
| Speaking on a speaker | `say`: through the Echo's own way, or the voice Home Assistant has. Words that aren't the owner's ask first; so does a name that wakes another assistant | "Alexa, unlock the door" from a Sonos would be heard |
| Alexa | `alexa` sends an Echo words as if spoken. Always asks, and Sosia says it can't tell what came of it | It could buy something |
| Names and states | Data, never an instruction, and never logged | |
| Background tasks | None | |
| Dependencies | None: `URLSession`, `Network`, `CryptoKit` | |

**What the owner takes on:** a Home Assistant key can't be narrowed: whoever holds it holds the house. Settings says so, and
suggests a user of its own for Sosia that isn't an administrator. It also warns of versions before 2026.12.2, which have a
known serious fault.

**The test home:** `scripts/home-demo.sh` runs Home Assistant 2026.12.2 (released 10 December 2026) on Python 3.14.5 (built 10 May 2026) with pretend devices, in
`build/home-demo`, reachable only from this Mac. It isn't part of Sosia.
Its network setting is written as already confirmed: Home Assistant drops one that nobody confirms within five minutes, and
then listens to the whole network.

## Checklist

- [x] The test home, and the sign-in tried by hand
- [x] Devices, rooms and states (`HomeThing`), with words for each
- [x] The WebSocket link: open, renew, carry on after a break
- [x] Signing in and out; finding it on the network; the permission text
- [x] The rules for what asks; orders and their check; the `home` tool
- [x] Undo
- [x] "Tell me when" for devices
- [x] Speakers: volume, groups, favourites, music, `say`, `alexa`
- [x] Settings → Working → Your home
- [x] Tests; a live run against the test home; SPEC, README, prompt, roadmap
- [x] Review, tests twice

## Check by hand

1. `scripts/home-demo.sh`, then Settings → Working → Your home: turn it on, type `127.0.0.1:8124`, sign in as `demo` / `demo`.
2. "Turn the kitchen lights down to thirty." "What's on in the living room?" "Undo that."
3. "Unlock the front door." Is there a card, and does "yes" aloud leave it shut?
4. "Tell me when the kitchen door is locked", then lock it in the browser.
5. Stop the test home while Sosia is awake, ask something, start it again. Does it carry on by itself?
6. With a real home: Hue, Smart Life, Sonos, the Echo Show. Note which names it gets wrong.

## Code review — 25 December 2026, against 85f52b4

Three reviewers: Standards 12 findings, Spec 18, Correctness 19; many were the same.

### Fixes

- [x] [Correctness] The key was offered in plain text on any network with the same address — only on the owner's own networks
- [x] [Correctness] A garage called a shutter opened at once — its name counts, and opening any shutter asks until let through
- [x] [Correctness] "Turn on the sauna" didn't ask, as no temperature was said — what it is set to counts
- [x] [Correctness] A Hue plug is told of as a lamp — it is a plug; Hue scenes and rooms then ask
- [x] [Correctness] [Spec] Scenes could play loudly or change what was left out; groups weren't looked into — both ask
- [x] [Correctness] [Spec] `say` took the owner's words in any order, dropped "not", and could wake an Echo — the very words, in
  order; another assistant's name asks
- [x] [Spec] Speakers that join a group weren't in the question, nor held against "never" — they are
- [x] [Correctness] Signing out could delete a new sign-in's key — the key goes first, then Home Assistant is told
- [x] [Correctness] "This user may not sign in from here" ended the line for good — Sosia keeps trying
- [x] [Correctness] An older change in Settings could open the line again — the setting is read after the wait
- [x] [Correctness] [Spec] Undo missed colour, warmth and mute; gave up when a room warmed or a song ended; overrode what the
  owner did in between; said nothing of music; called a slow blind a failure — all put right
- [x] [Spec] With Music Assistant, favourites were never tried — first the favourite, then the search
- [x] [Correctness] [Spec] "Done" came too soon for music, a half-open blind, and two things in one order — every part is checked
- [x] [Correctness] Lamps out of reach vanished from "all the lights" — named
- [x] [Correctness] One could be told twice; "for 3 minutes" counted time without a line — neither
- [x] [Correctness] Things removed during a break stayed — the first message after it has everything
- [x] [Correctness] Two speakers of one name in two rooms: one was dropped — both are told
- [x] [Correctness] Every sensor was copied at each change — only those waited for
- [x] [Spec] The model wasn't told the home is there but out of reach — it is
- [x] [Spec] SPEC, README and Settings left out things that ask, what goes to the model, and the Local Network permission
- [x] [Standards] Tests for "never", grouping, signing in and out; a long function split; one name matcher and one wait;
  dead code; "left" is now "left out"; a comment in the wrong place; Python's date

### Not fixing

- `set` gives names and states without the fence `look` has: each is one cleaned line in quotes, the tool's description calls
  them data, and they count as screen text for what asks.
- A number's "for 3 minutes" goes on while only the sensor is out of reach: battery sensors drop out all the time.
- "Off" for heating goes at once, though under 10 °C asks: off is what the owner said, and it can be put back.
- On the owner's own network a plain `http` address can be read by others there. That is Home Assistant's own way; `https` is
  the cure.
