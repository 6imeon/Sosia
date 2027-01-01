# Plan 114: news on a card

**Date:** 2026-12-31
**Goal:** "What's in the news?" shows the top headlines on a card, and a click or "open the second one" opens the story.
**Based on:** `docs/research/news.md` and `docs/design/news.html`.
**Status:** built; the owner's checks are left.

## The owner's choices, 31 December

1. The card: B, the paper.
2. The free source: BBC News, with NPR beside it.
3. The myFT link: an option. Without it the FT gives its front page and sections.

## Design

| Decision | Choice | Why |
|---|---|---|
| Where it is set up | "News" in the Connectors window, a switch for each source, all off at first | The owner's idea; it sends something, so it starts off |
| How it is asked for | A card tag, `<card news="ft"/>`, with `about="markets"` | As every live card |
| Opening and reading aloud | A `news` tool, by number or by a word in the headline | It answers without a word of the story |
| An address of the owner's | In the Keychain, a site's they add too | Some hold a private code, and each says what somebody reads |
| What the model hears | Which source, how many, that only the card names them | The FT's rule on AI; the calendar's way |
| The subscription | The FT checks it, in the browser | Sosia takes no sign-in |
| Finding a word, opening by number, reading aloud | On this Mac | The model doesn't have the words |
| Kept | The switches; the name and domain of a site the owner adds; and in the Keychain the myFT link and that site's address | No headline is kept anywhere. An address can hold a private code, a domain can't |
| Dependencies | None: Foundation reads XML | |

## Checklist

- [x] The owner has chosen
- [ ] The terms of the FT and the BBC read by a person, and noted in the research
- [x] Reading a feed: size, entities, plain words, links to the publisher only, times
- [x] The sources: FT with its sections, BBC, NPR, one the owner adds
- [x] The myFT link: only from `ft.com`, in the Keychain, removed with one click
- [x] The card, day and night, at every size (plan 115)
- [x] "Open the second one", "read them to me", "news about oil"
- [x] Nothing of a story in the model's messages, the transcript or the recap: tests look for a made-up headline in each. Nothing
  writes one to a log, the diary or the disk
- [x] "News" in the Connectors window, off at first, saying what is sent; a row in Settings → Widgets leads there
- [x] Offered once when asked for while off, by a click
- [x] SPEC, README, handbook, prompt, what's new, roadmap
- [x] Every ready feed tried for real through Sosia's own code, counts only
- [x] Review, and its fixes
- [x] Tried by the owner on 1 January 2027 (the test given: ask for the news, click a story): "news works too"
- [ ] By hand, the rest: "open the second one"; "read them to me", and cutting in; an FT story
  with the subscription; the myFT link

**Different from the design:** each story but the big first one has a small number beside its time, as "open number four" was a guess in two columns. A
long headline is smaller. The card stays until it is closed: a minute and a half was too short to read a story and come back.

**Pictures** were left out with design B, so nothing but the feed is fetched.

**The FT asks feed readers to wait 15 minutes between fetches.** That is for programs that fetch by themselves. Sosia fetches only when
the owner asks, and keeps nothing, so each ask fetches again.

## Code review — 31 December 2026, against 4d3ec10

Of plans 114, 115 and 116 together, by three separate readers: rules, what was asked, and faults.

### Fixes

- [x] [Correctness, Spec] An opened story went to the model with the owner's next words, as the window in front does. A page of that
  site is now left out until they ask about it. A browser whose address can't be read counts as one
- [x] [Correctness, Spec] A headline with `<`, `>` or an unseen character could be recorded once read aloud: it was known again by its text. The
  words are now marked when they are queued, and no event has them
- [x] [Correctness, Spec] A `|` in one headline kept the whole reading silent, and the model was told it was being read
- [x] [Correctness] A feed could be made to hold the app still for minutes, Stop too. Tags come out in one pass, away from the main thread
- [x] [Correctness] A feed could name "com" as its site, so any link would open. It can name only where it is itself
- [x] [Correctness] A feed of links to many sites was taken, then showed nothing. It is refused when added, saying why
- [x] [Correctness] `news` opened a page the screen suggested without asking, and in the middle of a background task's step
- [x] [Correctness] A paper that didn't answer was said to have nothing on a subject. One missing address stopped the whole search
- [x] [Correctness] "The Times" gave the Financial Times. A site called only "Top Stories" couldn't be asked for
- [x] [Correctness] "Not now" to one paper told the model there was no news, with another on. A paper turned off with its card still up
  couldn't be named
- [x] [Correctness] A card made bigger could take a click meant for what was under it (plan 115)
- [x] [Correctness, Spec] The scan left out tests and Markdown (plan 116)
- [x] [Spec] A site's own title went to the model. It hears the address
- [x] [Spec] The first offer didn't say what a publisher sees. A paper refused was on the next offer
- [x] [Spec] Cut off while reading, the model heard that nothing had been heard
- [x] [Spec] "Always bigger" had no end; "always" left out cards sized by themselves; "all" told one card's size (plan 115)
- [x] [Spec, Standards] SPEC lacked both tools and the size of cards. The plan, the research and Settings said less was kept or known than is so
- [x] [Standards] The number of stories in three places; two types for a story; the log's rule hung on another argument; small names

**Found on the way, from before:** talked over twice, the note of what the owner had heard was lost. The first now stands.

### Not fixing

- `WidgetKind.news` has its own switches, so five places name it: one rule for both would hide that a paper isn't a kind of card.
- The offers of papers and of kinds look alike: what they save and say differs, and joined they would be harder to read.
- Some of `WidgetKind.news`'s words aren't shown: every kind that sends something must have them.
