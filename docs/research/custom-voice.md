# A voice of Sosia's own

Researched 22 December 2026. The question: can Sosia speak with a voice made for it, on the device, with
nothing streamed?

## What we want

- A voice designed outside Sosia, for example in ElevenLabs.
- Sosia speaks with it through Phonon, on the Mac. No text leaves the machine.
- A fresh clone of the repo gets the voice.

## How Phonon voices work

| Fact | Source |
|---|---|
| A voice is one file, `NAME.safetensors`, holding an `emb` tensor of shape 1 × 125 × 512. It is 256,080 bytes. | The files in `phonon-31m-en-coreml/voices/` |
| Voices in the model folder's `voices/` are listed by `tts.voices` and chosen with `setVoice`. | `ios/PhononTTS/README.md` in `xn-ptts` 0.8.4 |
| A voice is made from 10 seconds of speech. Every path trims longer audio to 10 seconds. | `ptts/examples/create_voice.rs`, `scripts/clone-voice.py` |
| The clip must be at least 2.5 seconds. | `audio_prompt_min_duration` in the model's `config.json` |

Longer audio does not help. A better 10 seconds does: clean, continuous, in the tone Sosia should have.

## Test: cloning on the Mac

Tried on an M3 Pro with `ptts` 0.8.4 from PyPI and the public `gradium/phonon-31m-en` model.

- `supports_voice_cloning` is `False`.
- `clone_voice` fails: "this checkpoint has no speaker encoder, so it cannot clone voices".
- `model.safetensors` holds 185 tensors: the flow model and the Mimi decoder. There is no encoder, though
  `config.json` describes one (`speaker_mimi`).

So the public weights cannot make a voice. Gradium keeps the encoder on its servers. The package README says
the same: "the Mimi and speaker encoders are not released".

## The routes

| Route | Account | Cost | Runs where | State |
|---|---|---|---|---|
| A. Gradium, free plan | Gradium | Free | Cloning on Gradium's servers, once. Speaking on the Mac. | Tried. It works. |
| B. Kyutai Pocket TTS | Hugging Face, to accept the terms | Free | All on the Mac | A new voice engine. Much more work. |
| C. A catalog voice | None | Free | All on the Mac | Works today. Not a voice of our own. |

### A. Gradium's free plan

- The free plan keeps 3 custom voices, designed from a description or cloned from a short sample. No card is
  asked for, by Gradium's own pages.
- `scripts/clone-voice.py speaker.wav --lang en -o Sosia.safetensors` uploads the clip, waits, and writes
  the voice file. It needs `GRADIUM_API_KEY`.
- Gradium Studio can also design a voice from a description, with "Download for Phonon" on the voice.
- Commercial use starts at the XS plan (9 dollars a month in December 2026). Sosia is not sold, so the free
  plan fits for now.

Not checked: the exact terms on commercial use. Read the live pricing page before relying on them.

#### Tried on the free plan, 22 December 2026

A 15-second clip of Sosia's present voice was cloned and loaded back into Sosia.

| Step | Result |
|---|---|
| `clone-voice.py clip.wav --lang en` on a free account | Worked. The voice file came back in seconds. |
| The file it writes | A `speaker_wavs` tensor, 1 × 512 × 125. Not what Sosia's Core ML runtime reads: that wants `emb`. |
| `create_voice --input that.safetensors --output NAME.safetensors` | Converts it with the public model's weights, on the Mac. Needs a Rust build of the `xn-ptts` checkout, about 2 minutes. |
| The result copied to the model folder's `voices/` | `sosia-say --phonon-voice NAME` speaks with it. Its audio differs from the default voice's, and the default is the same on every run. |

Two things to know:

- A name that is not in `voices/` does not fail. Phonon speaks with the bundle's first voice instead.
- Each clone takes one of the 3 custom voices. A downloaded voice still counts after it is deleted, until the
  month's credits renew.

### B. Kyutai Pocket TTS

Phonon is built on Pocket TTS. Pocket TTS clones a voice on the device: `pocket-tts export-voice` turns a
recording into a voice file.

- Its cloning weights are gated on Hugging Face: accept the terms, then log in. The licence is CC BY 4.0.
- Its voice files are for its own models. Phonon has its own encoder (`mimi_speaker`), so a Pocket TTS voice
  will most likely not work in Phonon. This is a reading of the configs, not a test.
- So Sosia would have to speak with a Pocket TTS model, not Phonon 31m. The `xn-ptts` README says Pocket TTS
  checkpoints load "when they supply their own config, tokenizer JSON, weights, and voices", and its Core ML
  export supports them. That means converting the config and tokenizer and exporting a bundle. None of this
  is tried.
- The main model is 100 million parameters against Phonon's 31 million. Smaller English ones exist (18, 7 and
  2 million).
- Unofficial "ungated" copies of the weights exist. They get round Kyutai's terms. Do not use them.

### C. A catalog voice

The bundle already holds about 40 English voices, and Gradium's catalog about 100. Changing voice is a
one-word change. It is not Sosia's own voice.

## Getting the voice to another machine

A voice file is 256 KB and is part of Sosia's identity, as the icon is. The owner chose to commit it. The repo is
public, so the voices are public too. Plan 45 builds them into the app, and Sosia puts them in the model folder
itself, as `scripts/fetch-phonon.sh` replaces that folder whole.

## Outcome

The voices, "Deep calm man" and "Low calm woman", were made in ElevenLabs, and the clones were made on Gradium.

A voice file is made for one model: a new Phonon model needs the conversion run again, from the file Gradium returned.
Those files and the ElevenLabs clips are in `docs/design/voices/` on the owner's Mac only; git ignores them.

## Words Phonon says wrongly

From the owner: it can't say "deleted", "saucepan" and "democracies". Checked on 23 December 2026 by speaking words
with each voice and writing down the sounds with a phonetic recogniser (`facebook/wav2vec2-lv-60-espeak-cv-ft`).
Ordinary recognisers don't show it: they guess the likely word. The fault is Phonon's, the same in Maeve as in
Sosia's own voices. Phonon takes no phonetic spelling, so the fix is to respell the word.

| Word | Phonon says | Respelt |
|---|---|---|
| deleted (on its own) | dell-it-id | deleeted |
| democracies | dem-a-cra-sees | di-mockracies |
| saucepan | saw-sa-pan | sauce pan |
| epitome | a-pet-um | epittomee |
| Greenwich | green-itch | Grenidge |
| hyperbole | hyper-bowl | hyperbolly |
| margarine | with a hard g | marjarine |
| plough | pluff | plao |

The last five came from a sweep of 331 common words in Deep calm man, beside Apple's British voice.

### The wider sweep (plan 53)

The owner heard "Esc" and "The U.K. system" go wrong and asked for a wider net.

| Step | What |
|---|---|
| Spoken | About 33,000 words in Deep calm man: the commonest English words, British spellings, names, places, foods, medicines, computing words, keys, initials |
| Compared | The sounds heard, beside the CMU Pronouncing Dictionary. British sounds were given by hand where they differ |
| Tried | About 1,250 suspects in two sentences and alone, each with one to six respellings |
| Kept | Respellings heard right, or nearer right, in all three voices |

What it showed:

- **A capital matters.** "nathaniel" and "adhd" go wrong; "Nathaniel" and "ADHD" don't. Names must be tried with theirs.
- **Silent and British spellings are the largest group**: cheque ("cheek"), calves ("cows"), litre, ploughed, gaol,
  foetal, anaemia, sceptic, medieval.
- **A hyphen steers it**: "dill-emma", "un-red". Too many slow it down, and a short piece at the end is sometimes read
  as the word "dash".
- **The recogniser has habits of its own**: it writes "queue" and "barbecue" alike, without the y, so that is no sign
  of a fault. A word alone is heard less well than in a sentence.

- **A single letter goes wrong at the end of a phrase**: "Press U." was "Press united", "Command V" was "Command vay"
  and "Press P." was "Press pay". Fixed for E, J, P, Q, R, T, U, V and W. The rest are right as they are. A capital
  matters here too: "Yoo" is right and "yoo" isn't.

- **A capital can spoil an ordinary word**: "Paused" is "powzed" and "Secret" is "saycret", but "paused" and "secret"
  are right. Phonon puts a capital on the first word itself, unless a mark comes first. A comma there stops it, and
  the speech starts about 6 ms later. Of 48 words that went wrong at the start, 36 were right with the comma and a
  small letter. Words must be tried first in a sentence, last in one and by themselves, as well as
  inside one: "Click Rename to go on" was right and "Click Rename" wasn't.
- **The standard voice is least steady in its first two words**: "Your name is Sam" was "your nine", and "What's your
  name?" was right. A comma first helps, and "naym" with it is right in all three voices.

Left as they are:

- "Rating" and "Android" at the start of a sentence, in some voices.
- "dove", "epidural", "vehicular", "urethra", "bourgeoisie", "ophthalmologist" and "telephony": no respelling tried
  was right.
- "analyses" as a noun: the verb is spelt the same.
- American sayings: schedule, leisure, zebra, missile, vitamin, tomato, lieutenant, advertisement, borough, thorough.

### The first word of a sentence (plan 120)

The owner heard "taller" go wrong. In the middle of a sentence it is right. As the first word it is "teller" in Deep calm
man and "tuller" in Low calm woman.

It was missed for two reasons. The wider sweep put each word inside a sentence, in one voice. The later pass for first words
took only the commonest words, about 8,000, and "taller" is about the 10,800th.

| Step | What |
|---|---|
| Spoken | 15,727 words as the first word of a sentence, in both voices: the 10,803 commonest, and 4,924 of their forms (-er, -est, -ing, -ed, -ly, -s) |
| Heard | By the phonetic recogniser, and by Apple's British one for what looked wrong. No person has listened to the list |
| Heard again | 709 suspects in four more sentences, first, middle and last; 2,219 weaker ones in two more, first and middle |
| Tried | Respellings for about 540 words, each first, middle and last in both voices |
| Kept | 195 entries |
| Checked | 89 ordinary sentences in both voices: Apple's recogniser wrote 55 of the 178 wrongly before and 10 after. Nine of the ten sound the same as what was meant ("8" for "ate"); the other is "alive" |

What it showed:

- **Forms of a word go wrong when the word doesn't**: quieter ("quater"), timer ("temmer"), headers ("haters").
- **A plural made from a respelling must be heard too.** "premmiss" made "premises" lose its end, and "mynders" fell
  apart. Both plurals have their own entry.
- **-ist is safer than -est at the end of a respelling**: "whytest" was "y test", "white-ist" is right.

**What was left, with a comma and a small letter.** 102 words no respelling had put right, and their forms, were tried as the first
word in five sentences, in both voices. 42 are now in `SmallLetters.swift`: each was heard better by both recognisers, and no
worse in either voice. Many come fully right: alive, denies, denial, eggs, ninth, vacant, arrogant, envelope, divides, fatigue. "Taller"
takes both the respelling and the comma, as on its own it was still "toller".

| Checked, both voices | Written wrongly before the comma | After |
|---|---|---|
| The 89 sentences above (178 lines) | 10 | 9 |
| 55 more, for these words (110 lines) | 41 | 15, five of them only "9" for "nine" and the like |

The comma moves the start of the speech by about 1 ms. Other openings were tried and left out: dots are read out as "dot", a
dash adds a sound, and a word said first and cut off ("So,") mended some words and spoiled others, for a longer wait.

Still wrong as the first word:

- **The last L is lost, or the vowel is off**: fall, wall, crawl, pull, pool, fool, wool. "Call" is better, not right.
- column, war, warn, worn, boiler, width, cared, pint, squad, onion, ounce, gulf (as "golf").
- Better, not right: opera, thrower, oily, uglier, sour, null.

Only suspects were heard in the middle and at the end, so a word wrong only there, in Low calm woman, could still be missed.

## Sources

- `xn-ptts` 0.8.4: `README.md`, `scripts/clone-voice.py`, `ptts/examples/create_voice.rs`, `ios/PhononTTS/README.md`
- https://huggingface.co/gradium/phonon-31m-en
- https://gradium.ai/pricing and https://gradium.ai/pricing-faq
- https://github.com/kyutai-labs/pocket-tts
