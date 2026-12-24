# Plan 78: a download anyone can open

**Date:** 2026-12-24
**Goal:** Somebody without Xcode, the Command Line Tools or a Terminal downloads Sosia from GitHub, opens it, and it
sets itself up.
**Based on:** the owner's request, and what `scripts/build-app.sh` makes today: an 85 MB app that holds everything but
Parakeet and Phonon.

## Design

| Decision | Choice | Why |
|---|---|---|
| Signing | The owner's own "Sosia Development" certificate, not a paid Developer ID | The owner's choice, for now. The first opening needs System Settings → Privacy & Security → Open Anyway |
| What is given out | `Sosia-<version>.dmg`, with a link to Applications, and its SHA-256 | It is how Mac apps are usually handed over. `hdiutil` comes with macOS |
| Speech models | Sosia downloads them itself, after a click, from the same pinned addresses the scripts use | 765 MB is a lot to take without asking |
| Checking | Size and SHA-256 before a file is used. Only https, also after a redirect | The same rule as the scripts |
| Stopped half way | The part stays and the next try carries on from it, also after quitting | A slow line shouldn't start again |
| Where it shows | "Get Sosia ready", first in Settings → This Mac. It goes once everything is done | The first launch opens there already |
| The model | The same place says whether the chosen model can be reached, and leads to Settings → Model | Without one, Sosia can hear but not think |
| Wrong folder | Opened from the disk image or from Downloads, macOS runs a hidden copy. Sosia says to move it to Applications | Permissions and "Start when you log in" need one lasting place |
| Beta | The file is named `-beta`, and a note beside the app says so and how to press Open Anyway | The owner doesn't want it to look finished |
| The debugging table | Stripped from the copy that is given out | It lists every source file by its path on the owner's Mac |
| Hearing without a restart | The models load as soon as they are in | Settings count at once |
| Licences | The full text for each part inside the app | Giving out a built app makes this a duty |
| Updates | Not built: a new version is downloaded by hand | Later, if people use it |
| Other Macs | Apple silicon and macOS 26 or later only | The voice and the look need them |

The certificate runs out on 18 December 2027. A version signed with another certificate asks for the permissions again.

## Checklist

- [x] `PinnedDownload`: resumes, checks size and hash, https only; tests against a local fake
- [x] `ModelStore` says what is missing or wrong; `PhononVoice` installs from the downloaded zip
- [x] `SpeechSetup`: one button for hearing and the voice, progress, cancel, errors in plain words
- [x] "Get Sosia ready" in Settings, the welcome's words, the dot on the tab
- [x] Hearing and the voice start without a restart; no script names in what Sosia says
- [x] Licence texts in the app
- [x] `scripts/release.sh`: refuses an unsaved tree, ad-hoc signing or a personal path; makes the disk image and hash
- [x] A real download on this Mac into an empty folder, stopped half way and carried on
- [x] README and roadmap
- [x] Review, tests twice

## Check by hand

1. On another Mac, or in a new user account: download, drag to Applications, open, Open Anyway.
2. Press Download. Quit half way, open again, and carry on.
3. Allow each permission, wake Sosia and talk, without a restart in between.
4. Without Claude Code or the ChatGPT app: does Settings say what to do?

## Code review — 24 December 2026, against 44da3a0

### Fixes
- [x] [Correctness] The finished download was hashed on the main thread, so Stop could wait most of a second. It is hashed off it.
- [x] [Correctness] A file already here was hashed again at every look while another was to come. It is remembered.
- [x] [Correctness] "Carry on" could be pressed before it did anything. It shows once it works.
- [x] [Correctness] A download stopped at the very start could wait for ever. How it ended is kept for whoever waits.
- [x] [Correctness] Quitting while the voice unpacked left up to 210 MB behind. The next try clears it.
- [x] [Correctness] The microphone is only turned on after the download if the last wake left it off, so a turn already begun isn't dropped.
- [x] [Correctness] `release.sh` always makes a release build, and stops if the app's files aren't those in `scripts/release-files.txt`.
- [x] [Spec] Parakeet's licence text (CC BY 4.0) is in the app.

### Not checked yet
- The whole journey on a Mac as a new user: open the image, Open Anyway, download, permissions, talk.
