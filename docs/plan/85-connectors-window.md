# Plan 85: connectors anyone can use

**Date:** 2026-12-25
**Goal:** Press Connect, sign in in the browser, and say "add oat milk to my shopping list".
**Based on:** `docs/research/connectors.md` and `docs/design/connectors.html`, design C.

**The owner's decisions, 25 December:** design C, a window of its own, opened from the menu, by asking, or from one row in
Settings. The home moves in. Six services: Notion, Todoist, Linear, Granola, Evernote and GitHub. Looking things up in a
connected service needs no question; adding and changing asks, unless let through; deleting and sharing always ask.

## Design

| Decision | Choice | Why |
|---|---|---|
| The window | "Connectors", 900 by 640. One service at a time: three things to say, what Sosia may do, and the logos along the bottom | Design C |
| Where it opens from | The menu, above Settings; one row in Settings → Working; "show me my connectors"; the card when a service is needed | |
| What moves | "Your home" and the Connectors form leave Settings | Working had nine sections |
| The line | The same client as plan 74, over `https` instead of a program's input and output | One client to look after |
| Protocol | The older greeting first. A server that doesn't know it gets the 2026-07-28 kind | Four open servers asked today speak both **[checked]**. The research had it the other way round; a newer server turns the greeting down at once, so asking it first costs one short trip, while some older ones answer a request without a greeting unclearly |
| Signing in | The browser, back to `127.0.0.1`, PKCE. Sosia registers itself with the service on the spot | No secret in Sosia. Nothing has to be published first |
| GitHub | A short code to type on its page. Sosia is registered there since 25 December, with keys that last eight hours | GitHub takes no app it doesn't know |
| Keys | One Keychain entry a service, with all that belongs to it. Renewed one at a time, and saved before use | An old key used twice ends some connections |
| Signed out | The window says so, and in a conversation a card offers to sign in again and carries on | |
| Which tools only look | A list in Sosia for each of the six: changes by their full names, looks by the first word (`get`, `list`, `search`, `find`). What isn't on it asks. So does a change that sends something further: somebody to give it to, to share it with, or an order to delete | A service's own word isn't trusted |
| Always asks | Deleting, sharing, merging, invitations, setting another assistant to work, and what a list doesn't name | |
| Suggested by the screen | Asks, whatever is let through | SPEC §11 |
| What is sent | Shown line by line, in words, not as code | |
| Long lists and answers | `tools` gives each name with a line about it; `about` gives one in full. 12,000 characters of an answer, then `more` | Notion has some 69 tools. Plan 74 showed the model 8 of 24 |
| Not connected yet | Asked for by name, a card: "Connect Notion?" A click or Return, never the voice. Said no to, it isn't offered again until the owner next asks for something | |
| Your own | "+": a web address or a program. Every use asks | Sosia has no list for it |
| Dependencies | None. The logos' shapes are copied from Simple Icons 16.41.0, released 13 December 2026 | |

**Left out:** the name of the account (each service tells it another way); connectors for background tasks (plan 74);
warning when a tool's description changes: the six have fixed addresses, and Sosia goes by its own list, not by what the
description says.

**What the owner takes on:** what Sosia reads in a service goes to the model, and somebody else's words in it could try to
steer Sosia. They are fenced as data. With "Add and change" let through, such a try could add or change something there;
that is why it asks at first.

## Checklist

- [x] The web line: JSON and event streams, both protocol editions, signed out, busy, too long, Stop
- [x] Signing in: finding the way, registering, PKCE, the sender checked, five minutes at most
- [x] Signing in with a code, for GitHub
- [x] Keys: kept, renewed one at a time, forgotten on disconnect
- [x] The six services: words, tool lists, logos and their notices
- [x] The `connector` tool: free looks, `about`, `more`, the connect card, `show`
- [x] The window, day and night: before, signing in, connected, signed out, the home, your own
- [x] Settings → Working: one row. The menu. "Show me my connectors"
- [x] What was there before carries over: the home, and programs added under plan 74
- [x] Tests; both protocol editions against open servers; the whole sign-in against a pretend service
- [x] SPEC, README, notices, roadmap, prompt
- [x] Review, and its fixes

## Check by hand

1. Connect each service you use. Does the window say so without a click? GitHub: yes, 25 December.
   Notion: yes, 26 December, once a pop-up blocker was off (see below).
2. "What's due today?" with Todoist connected: no question, and the right tasks?
3. "Add oat milk to my shopping list": does the card show just what will be added?
4. Ask for something in a service you haven't connected. Press Connect. Does Sosia carry on?
5. Disconnect one, and look on the service's own page: is Sosia gone from the list?
6. Is your home still connected, with what you let through and left out?

## Code review — 2026-12-25, against 0a44062

### Fixes

- [x] [Correctness] Stop during a sign-in asked for in conversation left that service stuck — `ConnectorsModel` counts its turns
- [x] [Correctness] The owner's clicks in the browser were taken for a takeover — the screen is handed over first
- [x] [Correctness] A page holding U+2028 was lost, as `lines` parts text there — events are read by the byte
- [x] [Correctness, Spec] "Add and change" let through could give a task away or bin a page — what is sent is looked at too
- [x] [Spec] Wildcards let a service's new tools through as changes — changes go by their full names. Looks keep the first
  word, as Linear and Granola publish no list and a question at every look would be worse
- [x] [Correctness] An older program called "Notion" hid the real one — it becomes "Notion (yours)", and one in use goes first
- [x] [Correctness] A stopped sign-in could leave Sosia let in at the service, and so could an old key — both are given back
- [x] [Correctness, Spec] Turned away with a new key too, or an open server that now wants one, still showed Connected — both
  show as signed out, and the card offers to sign in, for the owner's own too
- [x] [Correctness] A spoken "stop" left the sign-in waiting — it ends with the turn
- [x] [Correctness] Cancel on one page ended another's sign-in, and showed its fault — each page has its own
- [x] [Correctness] The home could stop being looked for as its page opened — the model decides, not the view
- [x] [Correctness] A locked Keychain read as signed out, and a key that couldn't be removed said nothing — both are said
- [x] [Correctness] The size limits came after the reading — they count as it comes
- [x] [Correctness, Standards] "Nothing was done… it may have been done" — `Failure.refused` is for what certainly wasn't
- [x] [Correctness] A renewal could overwrite a new sign-in — it is ended first
- [x] [Spec] A signed-out home showed Connected, and one turned off "Connecting…" — both say so, with "Sign in again"
- [x] [Spec] Calls let through weren't in the action log
- [x] [Spec] The home's warning about its key, and how many things a connector can do, were lost in the move
- [x] [Spec] The connect card didn't say when the screen had suggested it
- [x] [Spec] The notices inside the app, the macOS question about the network, and old mentions of Settings
- [x] [Standards] SPEC's table, how many services were ready (six, once GitHub was registered), the order of the two editions, and the logos' release date
- [x] [Standards] One redirect blocker in Brain, one way to compare names, one place for a page's logo and a tool's kind
- [x] [Found while registering] GitHub's own words for a key that has run out weren't known: Sosia never asked to sign in
  again
- [x] [Standards] CLAUDE.md said kinds are let through only in Settings → Approvals — changed with the owner's yes

### Not fixing

- `Connector` as an enum of a program or an address: the saved format would have to change for no gain the owner sees
- The client reading the line's own words from a field: a line carries text only, and a server can't write that field
- `HomeSignIn` and `ServiceSignIn` share their helpers but not their steps: Home Assistant registers nothing and has no
  sender to check

## After the owner's try, 26 December

Notion's page said "Return to your AI tool", and Sosia waited on. That is what the page says when nothing happened for 30
seconds. Its Continue presses a link of its own making to another site, and the pop-up blocker Poper Blocker cancels such a
press without a word. Safari, and Chrome without the blocker, came through.

- [x] The waiting screen says a pop-up blocker can stop the page, and so does the message when no answer comes in five minutes
- [x] The page the browser ends on shows Sosia's own orb, in the owner's colour, drawn by the app; it had a plain blue ball

## The question, in plain words, 26 December

The owner asked for a line on a Notion page and was shown `command: insert_content` and a page's id. Every question that
took more than a line looked as bare.

- [x] One sheet for every longer question: what is asked, what it is about in a box, a warning first when there is one, the
  keys along the bottom. A short question keeps its one line
- [x] A service's question is a sentence ("Add to a page in Notion?") with a label for each thing sent. All that is sent is
  still shown: only what the sentence says already is left out
- [x] A page is shown by its name. Sosia keeps the names from the service's own answers, and looks up one it hasn't met, if
  the owner lets it look without asking. Without a name, the id is shown
- [x] Tests, and pictures in light and dark
- [x] By hand: the owner asked for something on a Notion page, and says it works well
