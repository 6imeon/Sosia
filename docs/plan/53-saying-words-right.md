# Plan 53: Saying words right

**Date:** 2026-12-23
**Status:** built and reviewed; hand tests at the end
**Based on:** `docs/research/custom-voice.md`, "Words Phonon says wrongly". From the owner: "esc" should be said
"escape", "The U.K. system" has something odd in it, and "create a wider net so catch more words and fix them".

## Goal

Sosia says keys, initials, units, file names and everyday words as a person would, in each of its Phonon voices.

## Design

| Question | Choice | Why |
|---|---|---|
| Keys, menus, units, abbreviations, initials | `Shorthand`, run by `Speakable` ahead of Spark's rules | Every voice reads "Ctrl+C" or "U.K." badly. Spark's rules would read "1080p" as pence. |
| "The U.K. system" cut in two | `ReplyChunker` no longer ends a sentence at initials or an abbreviation before a name | The cut was most of the odd sound; the stops were the rest. |
| File names | `FileNames`, for Phonon only | Spark's rules keep a file's name as written. |
| A letter by itself ("Press U", "⌘V") | `LoneLetters`, for Phonon only | It said "united" and "vay". Found while checking the finished build. |
| Words said wrongly | More entries in `Pronunciations`, and one rule for counties ("-shire") | As in plan 45. |
| "resume", "refuse bin", "lead pipe", "sea bass" | `Heteronyms` | They depend on the words around them. |
| When a respelling goes in | Heard right, or nearer right, in all three voices in a sentence | One voice can hide a fault. |
| American sayings (schedule, vitamin) | Left | An accent, not a mistake. |

No new dependency.

## Checklist

- [x] `sosia-say --batch`: speak many lines to files through the reply path.
- [x] `Shorthand`, with tests.
- [x] `ReplyChunker`: initials and abbreviations.
- [x] `FileNames`, with tests.
- [x] `Heteronyms`: four more words, with tests.
- [x] `LoneLetters`, with tests.
- [x] A sweep of about 33,000 words in Deep calm man.
- [x] `Pronunciations`: the new table, each entry heard in all three voices.
- [x] The finished build heard again in all three voices, the owner's two examples included.
- [x] Research, roadmap, SPEC §6.2.
- [x] Review.

## Hand tests (at the end)

1. Ask "How do I close a window that's stuck?" and listen for "escape" and "command".
2. Ask Sosia to say "The U.K. system": no gap and nothing odd in the middle.
3. Ask "What are the shortcuts for paste, underline and print?" and listen for the letters V, U and P.
4. Ask it to say "The cheque is in Worcestershire", "photo.png" and "Resume the video".

## Code review — 2026-12-23, against 4b663bb

### Fixes

- [x] [Correctness] "plug-ins" became "plug-Insert", and "opt-in" became "Option in" — the risky key names need a real
  key on the other side of a hyphen.
- [x] [Correctness] "Est. 2 hours" was "Established" — only before a year; otherwise "estimated".
- [x] [Correctness] A sentence after "U.K." ran on when it opened with "Please", "Last" and the like — more opening
  words, and any capital ends a sentence after "Ltd." or a unit. "Open" is out, for "the U.S. Open".
- [x] [Correctness] "Hold ⌘, click the file" was read as the shortcut for Settings — not after "hold", nor before
  another action or key.
- [x] [Correctness, Spec] "Your latest resume" was said as the verb — only where it is plainly the verb.
- [x] [Correctness] "A £10 min spend" was "pounds minutes" — money is left to Spark's rules.
- [x] [Correctness] "Their lead shot up" and "you can refuse collection" were respelt — both rules narrowed.
- [x] [Correctness] "⌘-click" kept its hyphen, and "⌘ + S" was "plus S".
- [x] [Correctness] "Settings > iCloud" had no pause, and ".ie" became "that is".
- [x] [Correctness] "A 5 ft fence" was "five feet fence".
- [x] [Correctness] "lingerie" and "envoy" were not as the British say them. [Spec] Nor was "zsh": now "zed shell".
- [x] [Correctness] `sosia-say --batch`: Windows line ends, and blank lines that shifted the numbers.
- [x] [Spec] "9 A.M. Bring a ticket" was no longer cut, as Spark cuts it.
- [x] [Spec] "Mt.", "Capt.", "Inc.", "Co.", "vol.", "dept." and the like are written out too.
- [x] [Spec] "backup.tar.gz" has both its dots.
- [x] [Spec] "wav" as "wav" did nothing, and "➜" could never match: both gone.
- [x] [Standards, Spec] Sosia's changes to Spark's rules are stated in the two file headers and SPEC §6.2.
- [x] [Standards, Spec] "telephony" is back in the research's list of words left.
- [x] [Standards] The spelt endings sit in one list, `swift-format-ignore` is gone, and comments tie the abbreviation
  lists together and tell the two `keptStop`s apart.

Found while fixing: single letters that end a phrase, above. ".zshrc" lost the space before its dot.

### Not fixing

- "Python > Java" is said with a pause, as a menu is — the text alone doesn't tell them apart, and Sosia talks about
  menus far more often.
- min and hr are in both unit tables — Spark's leaves the stop of "30 min.", and its table stays as ported.
- "W.H.O." and "I.T." — heard: all three voices spell them out.
- ".zshrc" itself — the letters have no good reading, and it is rare in speech.

## After the first try — 2026-12-23

The owner heard "paste" said wrongly. It was "past" at the start of a sentence, where the sweep had not listened.

- [x] About 8,000 words heard again as the first word of a sentence, and about 1,000 suspects in two longer ones.
- [x] `SmallLetters`: about 170 words Phonon says rightly only without their capital ("Paused", "Disabled", "Secret",
  "Social"), at the start or as a button's name. Tested, and heard in all three voices.
- [x] `Pronunciations`: "paste", "pasted", "pasting", "website" and "kilobyte".

A capital is kept for every other word. Names need theirs, and some respellings go wrong without one ("Simeon",
"Albuquerque"), so there is a list and not a rule. "Rating" and "Android" have no respelling that is right everywhere.

Then "rename" was still wrong in "Click Rename", with nothing after it.

- [x] About 160 button and menu words heard after "Click", with and without their capital, in all three voices.
- [x] `SmallLetters`: about 40 more ("Restart", "Retry", "Reconnect", "Customise", "Enable").
- [x] `Pronunciations`: "rename", "renamed", "renaming". `Heteronyms`: "duplicate" as a button's name, and "resume" by
  itself.

Then "name" was wrong: "Say name" was "sigh nine" in the standard voice, and "Your name is Sam" was "your nine".

- [x] `OpeningName`: "name" as the second word is spelt "naym", with a comma first. `SmallLetters`: "name" and "named".

"Name" was already right further into a sentence. "Your game" goes wrong the same way, and no spelling tried was right
each time. "File name" looks like "final name" to the recogniser, but so does the Mac's own voice saying it.
