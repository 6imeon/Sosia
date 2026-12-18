# Research: a logo for Sosia

**Date:** 2026-12-18
**Question:** what should Sosia's logo be? Five ideas for the owner to choose from.

## Summary

- Sosia needs two marks: an **app icon** (Finder, Settings, the login item) and a **one-colour menu-bar mark**,
  since Sosia lives in the menu bar. Today the menu bar shows the `waveform` SF Symbol and the app has no icon.
- The strongest material is what Sosia already shows: the orb, the edge light and the ghost pointer, in the
  Edge look's blues (`Tokens.swift`: deep `#173470`, body `#4F86DA`, light `#F2F7FF`, glow `#9CC2FF`).
- The name helps too. *Sosia* is Italian and Latin for a double or lookalike. It comes from Plautus'
  *Amphitruo*, where the god Mercury takes the shape of the servant Sosia.
- Five ideas are drawn in `docs/design/logo/`, each as an icon and a menu-bar mark. They are shown together on a
  private canvas made for the owner during plan 11; the SVGs here are the source. Choosing one, and making the real icon, is a later step.

## What a macOS icon needs now

| Need | Source | What it means for Sosia |
|---|---|---|
| Layered icons | Apple's HIG and Icon Composer docs | macOS 26 icons are a background layer plus one or more foreground layers. The system renders the layers as Liquid Glass, with highlights, translucency and shadow. Foreground art goes in as SVG. |
| One design on every platform | HIG | Only the Mac matters for Sosia, so this rule doesn't constrain us. |
| Reads at 16–32 px | Inkbot Design, Adobe on 2026 trends | The icon shows small in Settings lists and Spotlight. Thin lines and fine detail disappear at that size. |
| Menu-bar mark | HIG, menu bar extras | One colour, drawn as a template image so macOS tints it for light and dark bars. About 18 pt. |

## What AI logos look like, and what to avoid

- A 2026 survey of AI company logos found they converge on circles, central negative space, radial curves and
  gradients. An orb alone risks looking like every other assistant.
- 2026 trend reports ask for simple, adaptive marks that also work in motion. Sosia's orb already moves, so a
  mark that comes from it can come alive in the island.
- Stay clear of other assistants' marks: Siri's coloured orb, ChatGPT's knot, and anything of Skydive's.
  SPEC §14 says take Skydive's behaviours, never its look.

## The five ideas

| # | Idea | File | What it says | Strength | Risk |
|---|---|---|---|---|---|
| 1 | The double | `1-double.svg` | A glowing orb and its glass echo overlap; the overlap lights up. | The name's meaning and the orb people already know. | Orbs are common among AI apps. |
| 2 | The second pointer | `2-second-pointer.svg` | Sosia's pointer leads with a click ripple; the user's pointer follows as an outline. | Says what Sosia does at a glance. The arrow is the ghost pointer's own path (edge-look.md §6.2). | Pointer icons are common in screen tools. |
| 3 | The edge light | `3-edge-light.svg` | A screen lit round its edge, with the island and orb at the top. | It is how Sosia looks when awake. | The glow softens at 16 px. |
| 4 | Voice into action | `4-s-wave.svg` | An S that starts as sound bars and ends in a click ripple. | A letter mark that can lead a wordmark. | Busiest at small sizes. |
| 5 | Talk and point | `5-talk-and-point.svg` | A speech bubble whose tail is a pointer's tip, with the orb inside. | Friendly and plain. | Without the sharp tail it reads as a chat app. |

Each has a menu-bar mark beside it (`*-glyph.svg`), drawn in black for template use.

| 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|
| ![The double](../design/logo/1-double.svg) | ![The second pointer](../design/logo/2-second-pointer.svg) | ![The edge light](../design/logo/3-edge-light.svg) | ![Voice into action](../design/logo/4-s-wave.svg) | ![Talk and point](../design/logo/5-talk-and-point.svg) |

## The owner's choice

On 18 December 2026 the owner chose none of the five: the orb itself is the logo and the icon. Plan 12 and
`docs/research/transcript-voice-icon.md` §3 carry it out. Steps 2 and 3 below were followed, with the orb in
place of a drawn idea. Step 1 was cut down: the icon is one orb layer on a solid fill, built by hand rather than
in Icon Composer, and its clear and tinted looks have not been checked.

The same day the owner picked from the canvas: the full-bleed app icon, the colour orb in the menu bar, and the
orb with the word "Sosia" as the logo. Plan 13 and `docs/research/transcript-voice-icon.md` §4 carry it out.
The colour orb replaces the advice above for a one-colour template mark: macOS allows a colour menu bar image,
and plan 12's template disc stays as the fallback.

## After the owner chooses

1. Separate the chosen idea into a background layer and foreground layers. Build the `.icon` in Icon Composer,
   and check it in the light, dark, clear and tinted looks.
2. Add the icon to the bundle in `scripts/build-app.sh`, and set `CFBundleIconFile` (or `CFBundleIconName` for
   an asset catalogue).
3. Replace the `waveform` symbol in `AppDelegate.buildStatusItem` with the menu-bar mark as a template image.

## Sources

- [Apple: App icons (Human Interface Guidelines)](https://developer.apple.com/design/human-interface-guidelines/app-icons)
- [Apple: Creating your app icon using Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer)
- [Apple: Icon Composer](https://developer.apple.com/icon-composer/)
- [Inkbot Design: Logo design trends 2026](https://inkbotdesign.com/logo-design-trends/)
- [DEV Community: Top logo design trends in 2026](https://dev.to/pixel_mosaic/top-logo-design-trends-in-2026-69d)
- [Adobe Express: Logo trends](https://www.adobe.com/uk/express/discover/ideas/logo/trends)
- [Why AI logos look alike (Korean)](https://braindetox.kr/posts/ai_logo_design_convergence_2026.html)
