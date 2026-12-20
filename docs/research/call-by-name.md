# Call by name: answer only when called, and wake by name

**Date:** 2026-12-20
**Asked by the owner:** in Skydive "you can tell it only respond when I call you by name, and you can also tell it
that you will call it a specific name and it remembers it". Is this a wake word? It should be an option, not the
default. It should work while Sosia sleeps too: "if I tell it don't respond unless I mention you, it stops
responding, but as soon as I mention it, it responds and does the action. Also, if it goes to sleep and I mention
it, it comes back up."

## 1. What Skydive does

Skydive is the voice computer-use mode in the ChatGPT Mac app. It launched on 14 Dec 2026.

| Question | What the sources say |
|---|---|
| A "name only" mode | Not documented anywhere. The owner's experience matches the model following a spoken instruction for the rest of the session: it hears everything, and chooses to stay quiet. OpenAI's live-model guide shows the same idea done in a prompt ("Stay silent … wait until they ask"). |
| A custom name that it remembers | Not documented. Lasting preferences go in custom instructions (Settings → Integrations → Skydive). There is a "reset Skydive's memory" option, but the docs don't say what it holds. |
| How it hears | A cloud speech-to-speech model: audio goes "straight into the model as a stream of audio tokens". No on-device recogniser. |
| When it listens | Only while voice mode is on, and then all the time ("background listening counts even when you're not speaking"). Mute, ⌘D or ending voice stops it. |
| Asleep | When the session ends, nothing listens. |

**So it is not a wake word.** A wake word is a small detector that listens while the assistant is otherwise off.
Skydive has none, which is why at least three unofficial add-ons exist:

- jnsahaj/skydive-wake uses Apple's on-device recogniser while Skydive is off. It shows the orange mic dot.
- altryne/wake-dive uses a small microWakeWord model for "Hey Skydive".
- suleimandoescsec/skydive-voice-wake does the same on Windows.

What the owner asks for has two parts:

1. **Awake:** answer only speech that has the name in it. That is a filter on turns. Skydive gets it from the
   model's own judgement; Sosia can do it before the model, which is cheaper and more reliable.
2. **Asleep:** waking when the name is said. That is a wake word, and an open-vocabulary one, because the owner
   chooses the name.

Other assistants: Siri answers only "Siri" or "Hey Siri"; Alexa offers a fixed list (Alexa, Amazon, Echo,
Computer, Ziggy). Custom wake words for ChatGPT are a standing community request with no answer.

## 2. Ways to hear a name the owner chooses

| Way | Any name, no training? | Notes |
|---|---|---|
| **Sosia's own listener, then match the name in the words** | Yes | Silero VAD already gates speech. Parakeet already writes each turn. Matching the name in the text needs no new model and no new dependency. |
| sherpa-onnx open-vocabulary keyword spotting | Yes | A small streaming model (about 19 MB, English). v2.0.4, 9 Dec 2026, Apache-2.0. Worth it only if idle power turns out to matter. It would be a new dependency and a new model file. |
| sherpa-onnx hotwords (biasing recognition) | Yes | Only for some transducer models with beam search. Not confirmed for Parakeet TDT. |
| Apple SpeechTranscriber | Yes | No vocabulary biasing (only DictationTranscriber takes contextual strings). It would be a second recogniser beside Parakeet. |
| openWakeWord, microWakeWord | No | One trained model per phrase. |
| Picovoice Porcupine | No | Needs Console training and a key. Free keys stopped working on 30 Jun 2026, per a forum report. |
| Snowboy, Mycroft Precise | No | Dead projects. |

**Choice: Sosia's own listener, then a match on the words.** It is what one open-source assistant (murmur-core)
does with Whisper. It costs a Parakeet decode for each stretch of speech, including the TV and other people.
Silero VAD itself costs under 1 ms per 30 ms of audio. If the idle cost is too high, sherpa-onnx keyword spotting
can be put in front later, with the listener confirming.

## 3. Matching the name in what Parakeet writes

Parakeet doesn't know the name, and it writes what it hears. Tried on this Mac, with Apple's voice saying the
phrases through Sosia's listener (`sosia-sim`):

| Said | Written |
|---|---|
| Sosia, open Safari. | Soja, Open Safari. |
| Hey Sosia, what time is it? | Hey Soja, what time is it? |
| Can you help me with this, Sosia? | Can you help me with this, soja? |
| Nova, close the window. | Nova, close the window. |
| So see a film tonight? | So see a film tonight. |
| Hey Sasha, open Mail. | Hey Sasha, open mail. |

So plain letter-by-letter distance isn't enough: "Soja" is two edits from "Sosia". At one edit "Sofia" would match,
and Sofia is a common name. A match has to weigh sounds:

- **Half cost:** a vowel for a vowel, a vowel or an "h" added or dropped, and a consonant for one that sounds like
  it (s, z, j, x, c, sh, ch, zh; c, k, g, q; b, p; d, t, th; f, v, ph; m, n; l, r).
- **Full cost (1.5):** any other change.
- **How much is allowed:** counted in sounds, after "sh", "ph", "th" and the like become one and doubled
  consonants are one: 3 sounds or fewer, 0.5; 4 or 5, 1; 6 to 8, 1.5; 9 or more, 2.
- **Words run together:** Parakeet may split a name ("So see a") or join two words. Windows of one word fewer to
  one more than the name are joined and compared. Those that don't have the name's own word count get 0.5 less.

With these, "Soja" (1: j for s, an i dropped) and "Sosha" match "Sosia". "Sofia" (f for s is a full cost),
"Sasha" (1.5) and "So see a" (joined, so allowed only 0.5) do not. Research on wake words says the same:
look-alike words cause false accepts, and cutting false accepts raises false rejects. The thresholds are tested
with these cases, and tuned by hand at the end.

A name that is a short everyday word ("Max", "Will") would match too often. Sosia refuses common words, and asks
for a name of at least three letters. Parakeet writes only Latin letters, so a name in another script would never be
heard: Sosia asks for letters a to z, accents allowed.

## 4. What the Mac allows

| Topic | Finding |
|---|---|
| The orange dot | It shows the whole time the microphone is open. It can't be hidden on the main display. So the option says so, plainly. |
| A menu-bar app holding the mic | No documented time limit. To be checked by hand over a long sleep. |
| Voice processing | Sosia's microphone uses Apple's voice processing (echo cancelling), which also ducks other audio a little (`duckingLevel: .min`). Left on while asleep, it would turn the owner's music down all day. Asleep, Sosia needs a plain input: no voice processing and no output. Nothing plays while asleep, so there is no echo to cancel. |
| Permission | The microphone permission Sosia already asks for on the first wake. Turning the option on asks for it if it isn't given yet. |
| Bluetooth headsets | Opening a headset's microphone can switch it to its hands-free profile, which lowers what it plays. Likely with the listen mode too. To be checked by hand. |

## 5. Privacy

Listening while asleep means everything said near the Mac reaches Parakeet, on the Mac. So:

- It stays off by default.
- Words heard while asleep that don't have the name are dropped at once: never shown, kept, logged or sent.
- Awake, speech without the name is dropped the same way, as a backchannel is now.
- The model can't turn listening while asleep on by itself: the owner must have asked in their own words, as with
  the screen limit (plan 28). A web page that says "always listen" changes nothing.

## Sources

- openai.com/index/meet-skydive (14 Dec 2026, updated 18 Dec)
- help.openai.com/en/articles/20001745-using-skydive-on-your-mac
- learn.chatgpt.com/docs/features/skydive
- developers.openai.com/api/training/gpt-live/4-customizing-gpt-live
- github.com/jnsahaj/skydive-wake, github.com/altryne/wake-dive, github.com/suleimandoescsec/skydive-voice-wake
- community.openai.com/t/custom-wake-word-for-chatgpt-let-users-choose-their-own-assistant-name/1411192
- home-assistant.io/voice_control/about_wake_word, home-assistant.io/voice_control/create_wake_word
- k2-fsa.github.io/sherpa/onnx/kws/index.html, github.com/k2-fsa/sherpa-onnx/releases
- developer.apple.com/forums/thread/811083 (contextual strings only for DictationTranscriber)
- community.home-assistant.io/t/fyi-picovoice-confirmed-free-tier-accesskeys-will-stop-working-after-june-30-2026/1012744
- docs.rs/murmur-core/0.1.3 (wake phrase by edit distance on Whisper's words)
- arxiv.org/pdf/2109.09958v1, arxiv.org/pdf/2302.08950v3 (false accepts and rejects)
- support.apple.com/en-gb/118449 (the orange dot)
- github.com/snakers4/silero-vad (VAD cost)
