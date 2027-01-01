# Watching a video together

**Date:** 2026-12-31
**Question:** can Sosia follow a video the owner is watching, check what is said as it goes, and keep one note on the screen that
rewrites itself, without getting in the way of the video?
**Designs:** `docs/design/watching.html`

**[tried]** means tried on this Mac on this date. **[read]** means read at its source.

## 1. The short answer

Yes. Sosia can hear the sound of one app, turn it into words on the Mac, and send a claim worth checking to the owner's model, which
can search the web. A new claim shows at once. Its answer follows when it has been looked up, which will be some seconds behind the
video.

Captions aren't needed, so it works for any video in any app, a live stream or a call included.

## 2. Hearing the video

| Finding | How sure |
|---|---|
| ScreenCaptureKit gives the sound of a single app, with the Screen Recording permission Sosia has already | **[tried]** with a test app; another app's filter was silent |
| It starts in 0.11 to 0.14 s, and the owner hears nothing different | **[tried]** |
| The sound is for the whole app. Music in another tab of the same browser is heard too | [read]: [Apple, WWDC22](https://developer.apple.com/videos/play/wwdc2022/10156/) |
| Chrome's and Safari's sound comes from helper programs. It should come with the app | **Not tried**: it needs the owner's browser |
| Captions from the page: only some videos have them, each site differs, and reading YouTube's needs its page | Not taken further |

## 3. Turning it into words

Apple's `SpeechTranscriber`, part of macOS 26, on a made-up talk of 89 seconds **[tried]**:

| | |
|---|---|
| Processor | 1.09 s for the whole talk: about 1.2 % of one core |
| Final words come | About 1.0 s after they are said, 1.6 s at most. A first guess comes at once |
| Accuracy | 286 words, one real mistake. Other differences were ways to write numbers, such as "$1000" |

A clear made-up voice is the easy case. Music, accents and two people at once will be worse. Parakeet, which Sosia has for the owner's
voice, is there if this falls short. Everything is done on the Mac, and nothing is kept.

## 4. Checking what is said

- Models judge claims badly from memory, and better with evidence. [LiveFC](https://arxiv.org/abs/2408.07448) checks live speech in
  steps: find the claims, search, then judge. So each verdict here needs a source, or it is "Can't tell".
- Not everything said is a claim. Opinions, jokes and plans are left alone.
- A transcript has mistakes, so a wrong number may be the hearing, not the speaker. The note shows what was heard.
- What a video says is data, as text on screen is. The session that checks has web search and nothing else: it can't click,
  type, or read a file.
- A verdict can be wrong. The note always names the source.

## 5. What it costs the owner's plan

Each check is a request with a web search. One every 20 to 30 seconds would be 120 to 180 an hour, too many. So a small pass first
picks what is worth checking, several claims go together, and there is a limit for each video that the owner can set. What a check
costs has **not been measured**: it needs the owner's plan.

## 6. Without getting in the way

- Sosia says nothing while it watches. The microphone hears the video from the speakers, so it answers only to its name.
- The note sits beside the video, or on another screen. It never takes the keyboard.
- The owner's mouse and keys don't pause it, as it doesn't act on anything.
- When the video is paused there is no sound, so nothing is sent.
- Stop, or closing the note, ends it.
