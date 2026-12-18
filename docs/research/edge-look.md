# Research: porting the Edge look to native macOS

**Date:** 2026-12-17
**Status:** research done. The shader port compiles and renders (checked, §3). Window, notch and capture behaviour are from the APIs and need checking on the real screen (§10).
**Covers:** SPEC §10 (Look 1, Edge), §8.2 point 3 (the ghost pointer), §11 (the confirm gate's on-screen part). Sources: `mockups/src/1-edge.html`, `mockups/src/shared/mock.js` and `mock.css`; Spark (the owner's own project): `frontend/src/pages/voice/orb.ts`, `docs/design/voice.md`, `docs/design/voice-concepts/1c-edge.html`.

## Summary

- Edge is five things: **the edge light**, **the island** under the notch (orb, state, words, Mute, Stop, the ask row), **the ghost pointer** with its click ripple, **the light round the target** while something waits for you, and **night mode**. Everything else in the mockup (the desktop, Mail, Notes, the Dock, the key-press pill, the story, the review bar) is mock-only (§1.9).
- **Render with Metal, driven by one display link, and only while awake.** Use plain `CAMetalLayer`s (no `MTKView`, no SwiftUI shaders) for the orb and the edge light; SwiftUI for the island's text and controls; Core Animation for the ghost pointer and ripple (its animations run in the render server, so they cost the app nothing per frame). Asleep, the panels are ordered out and the display link is stopped: zero frames (§2).
- **The Metal Toolchain is not installed** on this Mac (`xcrun metal` fails and says to run `xcodebuild -downloadComponent MetalToolchain`). Swift 6.4's SwiftPM *does* compile `.metal` resources into a metallib, so a `.metal` file in a package fails to build here too. **Compiling the shader source at run time with `MTLDevice.makeLibrary(source:)` needs no toolchain**, takes about 65 ms, and works. Recommend that, with a unit test that compiles it (§3.1).
- **The orb is ported and checked**: the GLSL became Metal Shading Language with four real changes (y flip, `pow` of a negative base, matrix constructors, no `degrees()`). Rendered offscreen, it matches Spark's orb (§3).
- **The edge light is one fragment shader on four thin strips** round the screen (about 20 pt deep), so the compositor only redraws the border. Its look was checked against headless Chrome: the mockup's "glow" is really a **crisp line plus a wider soft-coloured band with a hard inner edge**, not a diffuse halo, because CSS applies the blur before the mask (§4).
- **Levels flow lock-free.** AudioIO writes two `Atomic<UInt32>` floats (mic, playback) at 30–60 Hz; the display link reads them each frame. No main-thread hop per audio buffer (§4.4).
- **Two panels, not one.** A full-screen click-through panel for the light, pointer and drawings, and a small panel for the island that takes clicks. Neither becomes key, so the person's app keeps focus. Return and Esc for the confirm must come from Safety's event tap, which has to swallow them (§2.4, §6.5).
- **The island goes 10 pt below the menu bar, centred on the notch.** Use `safeAreaInsets.top` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea` when there is a notch, `frame.maxY − visibleFrame.maxY` when there isn't. Wake on the screen under the mouse (§5).
- **Ghost pointer motion** is 720 ms ease-in-out cubic with an upward arc of `min(46, 0.09 × distance)` pt; click is a 140 ms press to 0.84 and a 520 ms ripple. It must not slow actions: start the action when the pointer is about 80 % of the way there (§6).
- **Two gaps between the mockup and the spec** need the owner: the confirm question is in the island in the mockup but "next to the thing it's about" in the spec (recommend both, §6.5); and the narrow island clips "Drafting a reply" to "Drafting a r" with no ellipsis (fix natively, §1.3).

## 1. The visual spec, from the mockup code

All sizes are CSS px on a 1440 × 900 stage; on the Mac read them as points. Colours are sRGB.

### 1.1 Tokens

| Token | Day | Night |
|---|---|---|
| Orb deep `--o-deep` | `#173470` | `#4E6292` |
| Orb body `--o-body` | `#4F86DA` | `#9DAED4` |
| Orb light `--o-light` | `#F2F7FF` | `#E6ECF8` |
| Orb glow `--o-glow` | `#9CC2FF` | `#93A8D6` |
| Ink `--ink` | `#14171F` | `#F1F3F8` |
| Ink 2 `--ink-2` | `#4A5263` | `#B9C0CF` |
| Ink 3 `--ink-3` | `#7B8496` | `#8B93A5` |
| Glass fill `--glass` | `rgba(255,255,255,0.66)` | `rgba(34,37,46,0.62)` |
| Glass hairline `--glass-line` | `rgba(255,255,255,0.7)`, 0.5 px inset | `rgba(255,255,255,0.12)` |
| Glass shadow | `0 10 40 rgba(20,30,60,0.22)` | `0 10 40 rgba(0,0,0,0.5)` |
| Window `--win` (Stop's text) | `#FFFFFF` | `#1E2027` |
| Glass backdrop | blur 26 px, saturate 1.7 | same |

Curves: `--ease-out` = `cubic-bezier(0.2, 0.8, 0.2, 1)`; `--ease-drawer` = `cubic-bezier(0.32, 0.72, 0, 1)`. The pointer uses ease-in-out cubic (`p < 0.5 ? 4p³ : 1 − (−2p + 2)³ / 2`). Font: the system font (SF Pro).

Night mode is `data-sky="dark"`: every token above swaps, and the orb's `uNight` uniform eases to 1 at rate 2/s (quieter halo, no white rim). Natively, follow the system appearance (`NSApp.effectiveAppearance`).

### 1.2 States and what each one shows

The mockup's story runs these states: idle, listening, hearing (labelled "Listening"), working (labelled with the current step), speaking, waiting ("Waiting for you"). Spark's targets also have `thinking` (a band sweeps the orb); Sosia will have the same gap between the end of your turn and the first token, so keep it as an internal state (open question 1).

| State | Island label | Orb (targets, §3.3) | Edge light speed | Edge level | Other |
|---|---|---|---|---|---|
| idle | (overlay hidden) | slow, dim 0.1, glow 0.55 | — | — | everything fades out |
| listening | "Listening" | breathes: scale 1 ± 0.018, period 2π × 1.1 s | 40 °/s | mic (near 0) | |
| hearing | "Listening" | churns with the mic level | 40 + 170 × lv °/s | mic | caption "You …" |
| thinking | "Thinking" (proposed) | band sweeps (bandV 4.4) | 260 °/s (Spark's concept) | 0 | |
| working | the step, e.g. "Searching Mail" | turns fast, faint band | 150 °/s | 0 | ghost pointer shown |
| speaking | "Speaking" | swells with playback, up to +7.5 % | 40 + 170 × lv °/s | playback | caption, Sosia's words |
| waiting | "Waiting for you" | slow, greyer (dim 0.22), breathes 0.97 ± 0.012 | 30 °/s | 0 | edge to 0.22; light round the target; ask row |

The timer beside the label counts whole seconds since wake, `m:ss`.

### 1.3 The island

- **Position:** `top: 42` on a stage whose menu bar is 32, so **10 pt below the menu bar**; centred horizontally (the notch is centred). z above the edge light.
- **Size:** width **268** narrow, **500** wide. Wide while there is a caption (you or Sosia) or a confirm. Corner radius **24** narrow, **26** wide. Padding 4 top, 6 right, 4 bottom, 5 left. Height follows content: one row (min 40) plus the caption, plus the ask row.
- **Glass:** the tokens above. Natively, `NSVisualEffectView` with `blendingMode = .behindWindow` and **`state = .active`** (the panel is never key, and an inactive effect view draws flat grey), plus a fill to match the mockup's tint. macOS 26's Liquid Glass (`glassEffect`) is the alternative; it looks different (lensing) (open question 3).
- **Show and hide:** hidden is `translateY(−14) scale(0.7)`, opacity 0. Shown is identity, opacity 1. Transform, width and radius ease over **520 ms drawer**; opacity over **300 ms ease-out**. Hide runs the same in reverse.
- **Row:** a grid of `40 | 1fr | auto`, gap 6, min height 40, centred vertically.
  - **Orb cell** 36 × 36. The orb is 32 across with **halo 1.6**, so its drawable is **51.2 pt** square, centred on the cell, and **overflows the cell and the glass** (the halo spills over). Do not clip it.
  - **State line:** 13 pt semibold, ink; then the timer, 12 pt medium, ink-3, tabular figures, 8 pt gap. While a caption shows, the state line drops to **11.5 pt ink-2**.
  - **Caption:** 13.5 pt, line height 1.35, ink, at most 2 lines (max-height 40). Opens over 420 ms drawer (height) and 260 ms (opacity). Your words start with **"You"** in weight 650 at 62 % opacity, 6 pt gap. While you are still speaking, the last two words are provisional at 50 % opacity. Words appear one at a time.
  - **Buttons**, gap 4:
    - **Mute:** 32 × 32 circle, fill ink at 9 %, a 16 pt microphone glyph (the SVG in the mockup: a 4 × 7.5 rounded rect and a cup, 1.5 stroke).
    - **Stop:** a pill 32 high, padding 0 11, radius 16, gap 7, **12.5 pt semibold**, fill **ink**, text **win** (so dark on light by day, light on dark at night), then `esc esc` at 11 pt medium, 55 % opacity. *Changed in plan 11:* the words didn't fit, so Stop is now a 32 pt circle in **ink** with a `stop.fill` symbol in **win**, and "Esc twice" moves to its help and accessibility hint.
- **Ask row** (confirm only): under the row, 13 pt weight 550, ink, gap 8. Opens from 0 to 44 high over 420 ms drawer; padding becomes 8 6 6 9. Text first (fills), then two keys:
  - **`↩ Send`**: the `.k.pri` key: height 24, padding 0 9, radius 7, 12 pt semibold, fill **orb body**, text white; the glyph at 60 % opacity, medium.
  - **`esc Cancel`**: the same shape, fill current colour at 13 %.
- **Caption timing:** the caption stays up 800 ms after you stop and 1,100 ms after Sosia finishes a sentence, then clears, and the island narrows.
- **Fix natively:** the narrow island clips long step labels with no ellipsis ("Drafting a r" in the 8.0 s screenshot). Let the narrow width grow to fit the label, up to 500, and truncate the *tail* with an ellipsis beyond that. Long captions should show their **last** two lines (`truncationMode(.head)`), since the newest words matter most.

### 1.4 The edge light

From `.edge` and its `::before` and `::after`:

- A rounded rectangle the size of the screen, **corner radius 12** (the mock frame's). It fades in over **700 ms ease-out** when awake; **opacity 0.22** while a confirm waits; 0 asleep.
- **Colour:** a conic gradient centred on the screen, starting at angle `ea` (CSS: 0° is 12 o'clock, clockwise). Stops:

  | Angle | Colour |
  |---|---|
  | 0° | transparent |
  | 50° | glow at 95 % |
  | 110° | body at 85 % |
  | 170° | transparent |
  | 200° | transparent |
  | 260° | glow at 80 % |
  | 330° | transparent |

  So two lit arcs, one long (glow into body) and one short (glow), chase each other round the screen.
- **Line (`::before`):** a ring **3 + 3 × lv** wide, at full strength.
- **Band (`::after`, painted over the line):** a ring **6 + 10 × lv** wide, opacity **0.55 + 0.45 × lv**, with `blur(10 + 16 × lv)`.
- **Turning:** `ea` advances each frame by speed × dt: **150 °/s working, 30 °/s waiting, 40 + 170 × lv °/s otherwise.**
- **lv** is the voice level after smoothing: `approach(lv, target, 14/s)`.
- **What it really looks like.** CSS applies `filter` before `mask`, so the blur only softens the colours along the edge and pulls in transparency from beyond the screen edge. The ring's inner edge stays sharp. A 2× headless-Chrome screenshot shows exactly that: a crisp line, then a lighter band with a hard inner edge, at most 16 + 6 pt deep. The port below matches it. If the owner wants a soft glow inwards instead, that is a one-line change in the shader (open question 2).

### 1.5 The light round the target (confirm)

While a confirm waits (`body.confirm`), on the thing waiting (the reply box in the story):

- A ring **2 pt** wide, **3 pt outside** the target's frame, **radius 14**, the same conic gradient language turning with `ea` (stops: 0° transparent, 60° glow, 120° body, 180° transparent, 260° glow, 330° transparent; full strength).
- An outer glow: `box-shadow 0 0 34px 2px` in glow at 55 %.
- At the same time the edge light drops to 0.22 and turns at 30 °/s: "the light leaves the edge and gathers round what's waiting".

### 1.6 The ghost pointer and the click

- **Arrow:** a 20-unit SVG path `M3.5 2.2 16.6 9.4l-5.9 1.5-2.4 5.7z` drawn at 24 × 24 pt, offset (−4, −3), so its tip sits on the target point. Fill **orb body**; stroke **white 1.6** (units), round joins; drop shadow `0 2 5 rgba(10,30,80,0.4)`.
- **Shown** only while acting; fades in and out over **260 ms ease-out**.
- **Travel:** each move takes **720 ms**, ease-in-out cubic. Position = `from + (to − from) × p`, lifted up by `sin(π p) × min(46, 0.09 × distance)`: a gentle arc, higher for longer moves.
- **Click:** the arrow scales to **0.84 for 140 ms**. A **ripple** starts at the tip: a 44 pt circle, 2 pt border in orb body, fill glow at 35 %, scaling **0.35 → 1.25** and fading **1 → 0**, both linear over **520 ms**.
- In the story the click lands 650 ms after a move starts (the move is ~99 % done by then).
- Targets in the mockup are a point inside the element (`ax`, `ay` fractions, default centre). Natively: the centre of the AX frame, or the point the action uses.

### 1.7 The orb

Spark's shader and per-state targets, unchanged (§3). In the island it is 32 pt with halo 1.6 and a pixel cap of 60,000 (so 2× on Retina: about 102 px square). Its swell (`scale`) is a transform on its layer, not a uniform.

### 1.8 Wake and sleep timing

The overlay comes on (`on`) at the shortcut; the edge fades in over 700 ms and the island grows in over 520 ms. On sleep both reverse. The mockup's story has `on` from 1.0 s to 21.4 s and the state back to idle at 21.2 s.

### 1.9 Mock-only: do not port

- The fake desktop: wallpaper, menu bar, notch drawing, Mail, Notes, the Dock, the reply box and the receipt.
- The `#mbIcon` tint in the fake menu bar. (A real status item *could* tint itself orb-body while awake; that's the App module's choice.)
- The **key pill** ("you press ⌃ Space", "↩ Return") at the bottom: it shows the viewer what the person pressed.
- The story itself: `STATES`, `YOU`, `SAY`, `STEPS`, `CUR`, `CLICKS`, `TYPE`, `FLAGS`, `KEYS`, the simulated level (`level()`), the typing, `#park`.
- The review bar, `?at`, `?pause`, `?sky`, `?bare`, the `boot` class, `fit()` scaling.
- Keep the story's *timings* for the native debug player (§8.4).

## 2. Rendering on macOS 26

### 2.1 The options

| | SwiftUI shader (`ShaderLibrary`, `.colorEffect`/`.layerEffect`) | `MTKView` | Plain `CAMetalLayer` | Core Animation only (`CAGradientLayer` `.conic`, `CAShapeLayer` masks, blur filters) |
|---|---|---|---|---|
| Orb | Fits (52 pt view, `[[stitchable]]` function) | Fits | Fits | Can't: the orb is noise on a lit sphere |
| Edge light | A full-screen `.layerEffect` rasterises the whole screen-sized layer every frame | One full-screen view, or four | Four thin strips, one shader | A rotating conic layer masked to a ring. Turning can run in the render server. But a level-driven speed, width and blur means per-frame updates anyway, and a Core Image blur on a screen-sized layer is costly |
| Build | Needs a compiled metallib: **the Metal Toolchain, not installed here**; SwiftPM compiles `.metal` only with it (§3.1) | Runtime-compiled source works | Runtime-compiled source works | No shaders |
| Frame control | `TimelineView(.animation(paused:))` re-runs SwiftUI each frame | Own timer (`isPaused`, `preferredFramesPerSecond`) | Our display link, our draw | Render server; per-frame updates via our display link |
| Idle cost | Zero when paused | Zero when paused | Zero when we stop drawing | Zero |

### 2.2 Recommendation

- **Orb and edge light: `CAMetalLayer`s drawn by one `OverlayRenderer`**, one `MTLDevice`, one command queue, two pipelines compiled once at launch from source (§3.1). No `MTKView`: we want one clock for everything, and four strip layers for the edge.
- **One display link** from `NSView.displayLink(target:selector:)` (macOS 14+; it is a `CADisplayLink` that follows the view's screen). Each tick: read levels, step the animators, draw the orb, draw the four edge strips. `preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)`: the M3 Pro panel runs at 120 Hz, and 60 is plenty for this. Drop to 30 in Low Power Mode and while waiting (the light is at 0.22 and turning at 30 °/s).
- **Asleep is free:** when the state goes idle, run the 700 ms fade, then invalidate the display link and `orderOut` both panels. Nothing draws, nothing ticks. Wake creates nothing new: the panels, layers and pipelines are made at launch and reused.
- **Island chrome: SwiftUI** in an `NSHostingView`. It changes only on events (state, words, confirm), plus the timer once a second. Never per frame.
- **Ghost pointer, ripple, target ring: Core Animation layers** in the click-through panel. Moves and ripples are `CAKeyframeAnimation`/`CABasicAnimation`s, which run in the render server with no app work per frame. The target ring's turning gradient (30 °/s) can be a SwiftUI `AngularGradient` updated from the same display link, or a fifth draw of the edge shader (§6.4).
- **Colour:** set `metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)` and use `.bgra8Unorm` (not `_srgb`). The shader does its maths in gamma space, as WebGL did, so this keeps the colours identical on the P3 panel. `isOpaque = false`; the shaders output premultiplied alpha.
- **Budget to check (§8.4):** asleep, 0 % CPU and no GPU wake-ups; awake, a few per cent CPU on the M3 Pro and no dropped frames. Measure with Activity Monitor's Energy tab and `sudo powermetrics --samplers gpu_power,cpu_power -i 1000`.

### 2.3 The panels

Two `NSPanel`s per awake session, both on the active screen:

| Panel | Frame | Takes clicks | Holds |
|---|---|---|---|
| **Stage** | the whole screen | no (`ignoresMouseEvents = true`) | the four edge strips, the ghost pointer and ripple, highlight boxes, point markers, the target ring, the confirm tag (§6.5) |
| **Island** | the island plus room for its halo and shadow (about 540 × 160) | yes, its buttons | the island (SwiftUI) |

Why two: `ignoresMouseEvents` is all or nothing per window. Overriding `hitTest` to return `nil` does not pass clicks to other apps. Toggling `ignoresMouseEvents` from a mouse monitor is fragile.

Settings for both:

```swift
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }      // the person's app keeps focus
    override var canBecomeMain: Bool { false }
}

let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = false                             // the island draws its own
panel.level = .screenSaver                          // above menus, the menu bar and full-screen apps
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
panel.hidesOnDeactivate = false
panel.isFloatingPanel = true
panel.becomesKeyOnlyIfNeeded = true
panel.sharingType = .none                           // excluded from capture (debug: .readOnly, §8.4)
panel.animationBehavior = .none
```

The app runs as an accessory (`LSUIElement`), so it has no Dock icon and the panels never activate it.

**Capture exclusion, belt and braces:** set `sharingType = .none`, and also build Eyes' `SCContentFilter` with `excludingApplications: [Sosia's own SCRunningApplication]`. Reports say ScreenCaptureKit has not always honoured `sharingType` on recent macOS; the filter is certain. (Not verified here; it belongs to the Eyes plan.)

**Transparent margins:** whether clicks on the island panel's fully transparent margin fall through to the app below is not certain. If they don't, size the island panel to the island's current frame on every layout change (§10).

## 3. Porting the orb to Metal

### 3.1 How it gets compiled

Checked on this Mac:

- `xcrun --find metal` finds the compiler, but running it fails: *"cannot execute tool 'metal' due to missing Metal Toolchain; use: xcodebuild -downloadComponent MetalToolchain"*. Xcode 27 ships the Metal compiler as a separate download.
- A SwiftPM target with `resources: [.process("Shaders.metal")]` (tools 6.2, `swift build`) runs `CompileMetalFile` with `metal -c -target air64-apple-macos26.0 … -fmetal-math-mode=fast` and **fails for the same reason**. So SwiftPM does compile `.metal` into the resource bundle's `default.metallib`, but only with the toolchain installed.
- **`MTLDevice.makeLibrary(source:options:)` compiles the same source at run time with no toolchain**: 63–80 ms on the M3 Pro, both pipelines built.

Recommendation: keep the shader as a Swift string (`OverlayShaders.source`) and compile it once at launch, off the wake path. A unit test compiles it and builds both pipelines, so a typo fails `swift test`, not the first wake. If the owner later installs the toolchain, the same file can move to a `.metal` resource with no code change in the shaders. SwiftUI `ShaderLibrary` would also need it: it loads compiled metallibs only.

### 3.2 What changed from GLSL

| GLSL (Spark) | Metal | Why |
|---|---|---|
| `gl_FragCoord.xy`, y up | `[[position]]`, y down; flipped: `fc = (pos.x, res.y − pos.y)` | The light comes from the top left and the band's axis tilts up; without the flip the orb is lit from below |
| `pow(dot(n, ax), 2.0)` | `d * d` | `dot` can be negative; `pow` of a negative base is NaN in Metal (WebGL happened to tolerate it) |
| `mat3(9 scalars)` | `float3x3(float3, float3, float3)` | Both are column-major; written as three columns |
| `pow(dif, 22.0)`, `pow(1.0 − z, 2.3)` | `powr` | Base is never negative; `powr` is the fast form |
| `degrees()` (edge shader) | multiply by 57.2957795 | MSL has no `degrees()` |
| `uniform` globals | one `constant` struct at `buffer(0)` | Set with `setFragmentBytes` (under 4 KB, no buffer to manage) |
| WebGL `premultipliedAlpha: true` | layer `isOpaque = false`, blend `one, oneMinusSourceAlpha` | The shader already outputs premultiplied colour |

### 3.3 Uniforms and per-state targets

Uniforms (one struct, 112 bytes; the Swift mirror is checked with `MemoryLayout`): `res` (drawable px), `time` (drift clock), `r` (1 / halo), `level`, `warp`, `bright`, `band`, `bandT` (band angle), `dim`, `glowA`, `night`, and the four palette colours `deep`, `body`, `light`, `glow`.

Targets (Spark's `targets()`; `now` in ms; defaults speed 0.35, warp 1, bright 1, band 0, bandV 1.6, dim 0, glow 0.85, scale 1):

| State | Changes from the defaults |
|---|---|
| idle | speed 0.18, glow 0.55, dim 0.1 |
| listening | scale 1 + 0.018 sin(now / 1100) |
| hearing | speed 0.45 + 0.7 lv, warp 1 + 1.5 lv, glow 0.9 + 0.5 lv, scale 1 + 0.035 lv |
| thinking | band 0.95, bandV 4.4, speed 0.8, warp 1.25, glow 1 |
| speaking | speed 0.55 + 0.4 lv, warp 1.1 + 0.8 lv, bright 1 + 0.16 lv, glow 0.95 + 0.6 lv, scale 1 + 0.075 lv |
| working | speed 1.25, warp 1.35, band 0.18, bandV 1.2 |
| waiting | speed 0.16, dim 0.22, glow 0.6, scale 0.97 + 0.012 sin(now / 900) |

Smoothing, per second (`c + (t − c)(1 − e^(−rate·dt))`, dt capped at 80 ms): speed 3, warp 6, bright 8, band 4, dim 3, glow 6, scale 10 (30 with Reduce Motion), level 12, flash 2.2, night 2. `time += dt × speed`; `bandT += dt × bandV` (× 0.3 with Reduce Motion), wrapped at 2π. Start `time` at a random 0–40 and `bandT` at 0–6 so it never opens on the same frame. Reduce Motion: scale 1, warp 1, speed 0.04 (Spark's rule: no drift or swell; brightness and the band only).

### 3.4 The shader source (checked)

Compiled with `makeLibrary(source:)` and rendered offscreen to PNG on this Mac (orb at idle, speaking, working and night; the full edge at 3024 × 1964). The orb matches Spark's. Kept in the scratchpad as `Shaders.metal`; it holds the edge shader too (§4).

```metal
// Sosia overlay shaders: Spark's orb (ported from GLSL) and the edge light.
#include <metal_stdlib>
using namespace metal;

// ---------- shared ----------
struct VOut { float4 position [[position]]; };

// One triangle that covers the whole drawable; no vertex buffer.
vertex VOut fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut o; o.position = float4(p * 2.0 - 1.0, 0.0, 1.0); return o;
}

// ---------- the orb ----------
struct OrbUniforms {
    float2 res;      // drawable size in pixels
    float  time;     // drift clock, seconds scaled by speed
    float  r;        // sphere radius as a share of half the drawable: 1 / halo
    float  level;    // smoothed voice level 0...1
    float  warp, bright, band, bandT, dim, glowA, night;
    float3 deep, body, light, glow;   // sRGB 0...1, as in Spark (not linear)
};

static float h3(float3 p) {
    p = fract(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}
static float n3(float3 x) {
    float3 i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f);
    float a = mix(mix(h3(i), h3(i + float3(1,0,0)), f.x), mix(h3(i + float3(0,1,0)), h3(i + float3(1,1,0)), f.x), f.y);
    float b = mix(mix(h3(i + float3(0,0,1)), h3(i + float3(1,0,1)), f.x), mix(h3(i + float3(0,1,1)), h3(i + float3(1,1,1)), f.x), f.y);
    return mix(a, b, f.z);
}
static float fbm(float3 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { s += a * n3(p); p = p * 2.02 + float3(1.7, 9.2, 3.1); a *= 0.5; }
    return s / 0.9375;
}
// GLSL mat3(...) takes columns; so does float3x3(float3, float3, float3).
static float3x3 rotY(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
static float3x3 rotX(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1, 0, 0), float3(0, c, s), float3(0, -s, c)); }

// fc: the pixel's position with y UP (GLSL gl_FragCoord convention). Returns premultiplied RGBA.
static float4 orbColour(float2 fc, constant OrbUniforms& u) {
    float half_ = 0.5 * min(u.res.x, u.res.y);
    float2 p = (fc - 0.5 * u.res) / half_;
    float2 q = p / u.r; float r = length(q);
    float e = max(r - 1.0, 0.0);
    float halo = (exp(-e * (6.0 + 4.0 * u.night)) * (0.62 - 0.28 * u.night)
                + exp(-e * (2.2 + 1.2 * u.night - u.level)) * (0.42 + 0.45 * u.level) * (1.0 - 0.4 * u.night)) * u.glowA;
    halo *= 1.0 - smoothstep(0.62 / u.r, 0.98 / u.r, r);
    float4 H = float4(u.glow * halo, halo);
    if (r > 1.0) return H;
    float z = sqrt(max(0.0, 1.0 - r * r));
    float3 n = float3(q, z);
    float3 sp = rotX(0.35) * rotY(u.time * 0.16) * n;
    float t = u.time;
    float3 w = float3(fbm(sp * 1.6 + float3(0.0, 0.0, t * 0.10)),
                      fbm(sp * 1.6 + float3(5.2, 1.3, -t * 0.08)),
                      fbm(sp * 1.6 + float3(2.1, 7.7, t * 0.07)));
    float f = fbm(sp * 2.2 + (w - 0.5) * u.warp * 2.6 + float3(0.0, t * 0.05, 0.0));
    float g = fbm(sp * 4.2 + (w - 0.5) * 1.5 - float3(t * 0.07));
    float3 L = normalize(float3(-0.45, 0.6, 0.66));
    float dif = clamp(dot(n, L), 0.0, 1.0);
    float3 col = mix(u.deep, u.body, smoothstep(0.22, 0.78, f));
    col = mix(col, u.light, smoothstep(0.52, 0.98, f * 0.72 + g * 0.42) * 0.9);
    col *= 0.8 + 0.32 * dif;
    col += u.light * powr(dif, 22.0) * (0.28 - 0.16 * u.night);
    float3 ax = normalize(float3(sin(u.bandT), 0.42, cos(u.bandT)));
    float dn_ = dot(n, ax);                         // GLSL had pow(dot, 2.0): negative base is NaN in Metal
    float band = exp(-(dn_ * dn_) * 70.0) * u.band;
    col = mix(col, u.light, clamp(band, 0.0, 1.0) * 0.85);
    float fr = powr(1.0 - z, 2.3);
    col = mix(col, mix(u.glow, float3(1.0), 0.45 - 0.3 * u.night), fr * (0.55 - 0.3 * u.night));
    col *= u.bright * (1.0 - 0.12 * u.night);
    col = mix(col, float3(dot(col, float3(0.299, 0.587, 0.114))), u.dim);
    float a = 1.0 - smoothstep(1.0 - 1.5 / (u.r * half_), 1.0, r);
    float4 o = float4(clamp(col, 0.0, 1.0), 1.0) * a + H * (1.0 - a);
    // dither, so the glow's long falloff doesn't band
    float d = fract(52.9829189 * fract(dot(fc, float2(0.06711056, 0.00583715)))) - 0.5;
    o.rgb = clamp(o.rgb + d / 255.0, 0.0, o.a);
    return o;
}

fragment float4 orb_fragment(VOut in [[stage_in]], constant OrbUniforms& u [[buffer(0)]]) {
    // Metal's [[position]] has y down; the GLSL shader expects y up (its light comes from the top left).
    float2 fc = float2(in.position.x, u.res.y - in.position.y);
    return orbColour(fc, u);
}

// ---------- the edge light ----------
struct EdgeUniforms {
    float2 res;        // drawable size in pixels (the whole screen)
    float2 origin;     // this drawable's top-left within the screen, pixels (0 for one full-screen layer)
    float2 screen;     // the screen's size in pixels
    float  scale;      // pixels per point
    float  radius;     // the screen's corner radius, points
    float  angle;      // the conic gradient's start, radians, clockwise from 12 o'clock
    float  opacity;    // whole light: 0 asleep, 1 awake, 0.22 while confirming
    float  line;       // crisp line width, points: 3 + 3 lv
    float  band;       // wider band width, points: 6 + 10 lv
    float  blur;       // the band's blur, points: 10 + 16 lv (CSS blur radius = standard deviation)
    float  bandAlpha;  // 0.55 + 0.45 lv
    float3 glow, body; // palette colours (sRGB 0...1)
};

// Signed distance to a rounded box centred at 0 (negative inside).
static float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The mockup's conic gradient, premultiplied: stops in degrees, colour-mix alphas from the CSS.
static float4 conic(float deg, float3 glow, float3 body) {
    const float  s[8] = { 0, 50, 110, 170, 200, 260, 330, 360 };
    const float  a[8] = { 0, 0.95, 0.85, 0, 0, 0.80, 0, 0 };
    float4 c[8];
    c[0] = float4(0); c[1] = float4(glow * a[1], a[1]); c[2] = float4(body * a[2], a[2]); c[3] = float4(0);
    c[4] = float4(0); c[5] = float4(glow * a[5], a[5]); c[6] = float4(0); c[7] = float4(0);
    for (int i = 0; i < 7; i++) {
        if (deg <= s[i + 1]) return mix(c[i], c[i + 1], (deg - s[i]) / (s[i + 1] - s[i]));
    }
    return float4(0);
}

// Approximate normal CDF (for the CSS blur pulling transparency in from beyond the screen's edge).
static float phi(float x) { return 0.5 * (1.0 + tanh(0.7978845608 * (x + 0.044715 * x * x * x))); }

fragment float4 edge_fragment(VOut in [[stage_in]], constant EdgeUniforms& u [[buffer(0)]]) {
    float2 px = in.position.xy + u.origin;                 // pixel in screen space, y down
    float2 pt = (px - 0.5 * u.screen) / u.scale;           // points from the centre
    float2 halfSize = 0.5 * u.screen / u.scale;
    float inside = -sdRoundBox(pt, halfSize, u.radius);    // points inwards from the edge
    float reach = max(u.line, u.band) + 1.0;
    if (inside > reach) return float4(0);                  // most of the screen: nothing to do
    float deg = fmod((atan2(pt.x, -pt.y) - u.angle) * 57.2957795 + 720.0, 360.0);   // MSL has no degrees()
    float4 c = conic(deg, u.glow, u.body);
    float aa = 1.0 / u.scale;                              // one pixel, in points
    float lineCov = clamp((u.line - inside) / aa + 0.5, 0.0, 1.0);
    float bandCov = clamp((u.band - inside) / aa + 0.5, 0.0, 1.0);
    float fade = phi(max(inside, 0.0) / max(u.blur, 0.001));   // as the CSS: half strength at the very edge
    float4 bandC = c * bandCov * fade * u.bandAlpha;
    float4 lineC = c * lineCov;
    float4 o = bandC + lineC * (1.0 - bandC.a);            // the band is painted over the line (CSS ::after over ::before)
    return o * u.opacity;
}
```

### 3.5 The Swift side (checked)

Compiles under `-swift-version 6`. A run of 120 frames speaking at level 0.7 gives glow 1.37, scale 1.05 and edge opacity 1, as expected.

```swift
/// What the overlay shows. One word and one motion each (SPEC §10).
public enum OverlayPhase: Sendable, Equatable {
    case idle, listening, hearing, thinking, working, speaking, waiting
}

/// Two voice levels, written by AudioIO on its own thread at 30–60 Hz, read by the overlay's display link.
/// Lock-free: each level is a Float's bits in an Atomic.
public final class VoiceLevels: Sendable {
    private let micBits = Atomic<UInt32>(0)
    private let playBits = Atomic<UInt32>(0)
    public init() {}
    public func setMic(_ v: Float) { micBits.store(min(max(v, 0), 1).bitPattern, ordering: .relaxed) }
    public func setPlayback(_ v: Float) { playBits.store(min(max(v, 0), 1).bitPattern, ordering: .relaxed) }
    public var mic: Float { Float(bitPattern: micBits.load(ordering: .relaxed)) }
    public var playback: Float { Float(bitPattern: playBits.load(ordering: .relaxed)) }
}

/// Exponential approach, frame-rate independent (Spark's approach()). rate is per second, dt in seconds.
@inline(__always) func approach(_ c: Float, _ t: Float, _ rate: Float, _ dt: Float) -> Float {
    c + (t - c) * (1 - exp(-rate * dt))
}

/// Matches the shader's OrbUniforms field for field (checked by a MemoryLayout test: size 112, deep at 48).
struct OrbUniforms {
    var res: SIMD2<Float>; var time: Float; var r: Float; var level: Float
    var warp: Float; var bright: Float; var band: Float; var bandT: Float; var dim: Float; var glowA: Float; var night: Float
    var deep: SIMD3<Float>; var body: SIMD3<Float>; var light: SIMD3<Float>; var glow: SIMD3<Float>
}

struct OrbPalette: Sendable {
    var deep, body, light, glow: SIMD3<Float>
    static func hex(_ h: UInt32) -> SIMD3<Float> { SIMD3(Float((h >> 16) & 255), Float((h >> 8) & 255), Float(h & 255)) / 255 }
    /// Spark's own blues: ink by day, pearl at night.
    static let ink = OrbPalette(deep: hex(0x173470), body: hex(0x4F86DA), light: hex(0xF2F7FF), glow: hex(0x9CC2FF))
    static let pearl = OrbPalette(deep: hex(0x4E6292), body: hex(0x9DAED4), light: hex(0xE6ECF8), glow: hex(0x93A8D6))
}

/// Spark's per-state targets (orb.ts targets()), unchanged. now is in milliseconds, as in Spark.
struct OrbTargets {
    var speed: Float = 0.35, warp: Float = 1, bright: Float = 1, band: Float = 0, bandV: Float = 1.6
    var dim: Float = 0, glow: Float = 0.85, scale: Float = 1

    static func of(_ phase: OverlayPhase, level lv: Float, now: Double) -> OrbTargets {
        var t = OrbTargets()
        switch phase {
        case .idle: t.speed = 0.18; t.glow = 0.55; t.dim = 0.1
        case .listening: t.scale = 1 + 0.018 * Float(sin(now / 1100))
        case .hearing: t.speed = 0.45 + 0.7 * lv; t.warp = 1 + 1.5 * lv; t.glow = 0.9 + 0.5 * lv; t.scale = 1 + 0.035 * lv
        case .thinking: t.band = 0.95; t.bandV = 4.4; t.speed = 0.8; t.warp = 1.25; t.glow = 1
        case .speaking: t.speed = 0.55 + 0.4 * lv; t.warp = 1.1 + 0.8 * lv; t.bright = 1 + 0.16 * lv; t.glow = 0.95 + 0.6 * lv; t.scale = 1 + 0.075 * lv
        case .working: t.speed = 1.25; t.warp = 1.35; t.band = 0.18; t.bandV = 1.2; t.glow = 0.85
        case .waiting: t.speed = 0.16; t.dim = 0.22; t.glow = 0.6; t.scale = 0.97 + 0.012 * Float(sin(now / 900))
        }
        return t
    }
}

/// State → targets → smoothed values → uniforms. One per orb. Called once a frame by the display link.
struct OrbAnimator {
    var speed: Float = 0.3, warp: Float = 1, bright: Float = 1, band: Float = 0, dim: Float = 0
    var glow: Float = 0.7, scale: Float = 1, level: Float = 0, flash: Float = 0, night: Float = 0
    var time = Float.random(in: 0..<40)          // drift clock
    var bandT = Float.random(in: 0..<6)          // band angle, wrapped
    let halo: Float                              // canvas = halo × sphere diameter (island: 1.6)

    init(halo: Float = 1.6) { self.halo = halo }

    mutating func step(dt rawDt: Double, now: Double, phase: OverlayPhase, level rawLevel: Float, dark: Bool, reduceMotion: Bool) {
        let dt = Float(min(rawDt, 0.08))         // a long gap moves it on by one frame, not by the gap
        let lv = min(max(rawLevel, 0), 1)
        var T = OrbTargets.of(phase, level: lv, now: now)
        if reduceMotion { T.scale = 1; T.warp = 1; T.speed = 0.04 }
        speed = approach(speed, T.speed, 3, dt)
        warp = approach(warp, T.warp, 6, dt)
        bright = approach(bright, T.bright + 0.35 * flash, 8, dt)
        band = approach(band, T.band, 4, dt)
        dim = approach(dim, T.dim, 3, dt)
        glow = approach(glow, T.glow + 0.6 * flash, 6, dt)
        scale = approach(scale, T.scale + 0.06 * flash, reduceMotion ? 30 : 10, dt)
        level = approach(level, lv, 12, dt)
        flash = approach(flash, 0, 2.2, dt)
        night = approach(night, dark ? 1 : 0, 2, dt)
        time += dt * speed
        bandT = (bandT + dt * T.bandV * (reduceMotion ? 0.3 : 1)).truncatingRemainder(dividingBy: 2 * .pi)
    }

    /// The swell (scale) is a layer transform, not a uniform, as in Spark.
    func uniforms(drawablePixels: SIMD2<Float>, palette: OrbPalette) -> OrbUniforms {
        OrbUniforms(res: drawablePixels, time: time, r: 1 / halo, level: level, warp: warp, bright: bright, band: band,
                    bandT: bandT, dim: dim, glowA: glow, night: night,
                    deep: palette.deep, body: palette.body, light: palette.light, glow: palette.glow)
    }
}

/// CSS cubic-bezier(), for the mockup's two curves.
struct UnitBezier: Sendable {
    let cx, bx, ax, cy, by, ay: Double
    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        cx = 3 * x1; bx = 3 * (x2 - x1) - cx; ax = 1 - cx - bx
        cy = 3 * y1; by = 3 * (y2 - y1) - cy; ay = 1 - cy - by
    }
    func callAsFunction(_ x: Double) -> Double {
        var t = x
        for _ in 0..<8 {                           // Newton on x(t) = x
            let e = ((ax * t + bx) * t + cx) * t - x
            let d = (3 * ax * t + 2 * bx) * t + cx
            if abs(e) < 1e-5 || abs(d) < 1e-6 { break }
            t -= e / d
        }
        t = min(max(t, 0), 1)
        return ((ay * t + by) * t + cy) * t
    }
    static let easeOut = UnitBezier(0.2, 0.8, 0.2, 1)      // --ease-out
    static let drawer = UnitBezier(0.32, 0.72, 0, 1)       // --ease-drawer
}

/// Matches the shader's EdgeUniforms (size 96, glow at 64).
struct EdgeUniforms {
    var res: SIMD2<Float>; var origin: SIMD2<Float>; var screen: SIMD2<Float>
    var scale: Float; var radius: Float; var angle: Float; var opacity: Float
    var line: Float; var band: Float; var blur: Float; var bandAlpha: Float
    var glow: SIMD3<Float>; var body: SIMD3<Float>
}

/// The edge light: turns with the voices; fades in over 700 ms; dims to 0.22 while something waits for you.
struct EdgeAnimator {
    var angleDeg: Double = 0
    var level: Float = 0
    var opacity: Float = 0
    private var fadeFrom: Float = 0, fadeTo: Float = 0, fadeStart: Double = 0

    mutating func setTarget(opacity target: Float, now: Double) {
        guard target != fadeTo else { return }
        fadeFrom = opacity; fadeTo = target; fadeStart = now
    }

    /// level: the louder of the two voices, already gated by phase (mic while listening or hearing, playback while speaking).
    mutating func step(dt: Double, now: Double, phase: OverlayPhase, level lv: Float, reduceMotion: Bool) {
        level = approach(level, min(max(lv, 0), 1), 14, Float(min(dt, 0.08)))
        let degPerSec: Double = switch phase {
        case .working: 150
        case .waiting: 30
        case .thinking: 260                       // Spark's concept; not in the Sosia mockup
        default: 40 + 170 * Double(level)
        }
        if !reduceMotion { angleDeg = (angleDeg + degPerSec * min(dt, 0.08)).truncatingRemainder(dividingBy: 360) }
        let p = min(max((now - fadeStart) / 0.7, 0), 1)
        opacity = fadeFrom + (fadeTo - fadeFrom) * Float(UnitBezier.easeOut(p))
    }

    func uniforms(screenPoints: CGSize, scale: CGFloat, cornerRadius: Float, strip: CGRect, palette: OrbPalette) -> EdgeUniforms {
        let s = Float(scale), lv = level
        return EdgeUniforms(res: SIMD2(Float(strip.width) * s, Float(strip.height) * s),
                            origin: SIMD2(Float(strip.minX) * s, Float(strip.minY) * s),
                            screen: SIMD2(Float(screenPoints.width) * s, Float(screenPoints.height) * s),
                            scale: s, radius: cornerRadius, angle: Float(angleDeg * .pi / 180), opacity: opacity,
                            line: 3 + 3 * lv, band: 6 + 10 * lv, blur: 10 + 16 * lv, bandAlpha: 0.55 + 0.45 * lv,
                            glow: palette.glow, body: palette.body)
    }
}

/// Which level moves things (Spark's call.js: the louder voice; here gated by phase so room noise
/// doesn't move the light while Sosia works).
func drivingLevel(_ phase: OverlayPhase, _ levels: VoiceLevels) -> Float {
    switch phase {
    case .listening, .hearing: levels.mic
    case .speaking: max(levels.playback, levels.mic * 0.6)   // barge-in still shows
    default: 0
    }
}
```

Drawing one orb frame, in outline:

```swift
// in OverlayRenderer.drawOrb(into layer: CAMetalLayer, animator: OrbAnimator, palette: OrbPalette)
guard let drawable = layer.nextDrawable() else { return }       // drawableSize = 52 pt × backingScaleFactor
let pass = MTLRenderPassDescriptor()
pass.colorAttachments[0].texture = drawable.texture
pass.colorAttachments[0].loadAction = .clear
pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
let cmd = queue.makeCommandBuffer()!
let enc = cmd.makeRenderCommandEncoder(descriptor: pass)!
enc.setRenderPipelineState(orbPipeline)
var u = animator.uniforms(drawablePixels: SIMD2(Float(layer.drawableSize.width), Float(layer.drawableSize.height)), palette: palette)
enc.setFragmentBytes(&u, length: MemoryLayout<OrbUniforms>.stride, index: 0)
enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
enc.endEncoding()
cmd.present(drawable)
cmd.commit()
// the swell: a transform, with implicit animations off
CATransaction.begin(); CATransaction.setDisableActions(true)
layer.setAffineTransform(CGAffineTransform(scaleX: CGFloat(animator.scale), y: CGFloat(animator.scale)))
CATransaction.commit()
```

`layer.maximumDrawableCount = 2` is enough; `framebufferOnly = true`; `pixelFormat = .bgra8Unorm`.

## 4. The edge light

### 4.1 Shape and shader

The edge shader (in §3.4) draws the mockup's look analytically, with no mask and no blur pass:

- **Distance:** a signed distance to the screen's rounded rectangle (`sdRoundBox`), turned into "points inwards from the edge".
- **Colour:** the conic gradient from §1.4, angle measured clockwise from 12 o'clock round the screen's centre, stops interpolated in premultiplied colour as CSS does.
- **Line:** full colour where `inside < 3 + 3 lv`, anti-aliased over one pixel.
- **Band:** colour × `0.55 + 0.45 lv` where `inside < 6 + 10 lv`, times a fade that reproduces what the CSS blur does at the outer edge (half strength at the very edge, rising inwards with σ = `10 + 16 lv`). Painted over the line, as `::after` is over `::before`.
- **Whole light:** × opacity (0 → 1 over 700 ms ease-out; 0.22 while confirming).
- **Early out:** any pixel deeper than the widest ring returns transparent at once.

The corner radius should match the display. The mockup uses 12. Built-in MacBook Pro panels have rounded top corners (about 10 pt by eye); external displays are square. Start with 10 on built-in and 0 on external, and check by eye (§10).

### 4.2 Four strips, not one full-screen layer

The light is at most 16 pt + 1 pt deep. Drawing a screen-sized layer every frame makes WindowServer recomposite the whole screen every frame. Instead, put four `CAMetalLayer`s in the stage panel:

- top and bottom: full width × 20 pt;
- left and right: (height − 40) × 20 pt.

Each draws the same pipeline with its own `origin` uniform (its offset in screen pixels), so the four join seamlessly. On a 1512 × 982 pt screen that is about 100,000 pt² against 1.5 million: roughly a fifteenth of the pixels and of the compositing. The orb is one more small layer. With Increase Contrast or Reduce Transparency, the same strips draw (§7).

### 4.3 Frame rate

60 fps while awake (`preferredFrameRateRange` 30…60, preferred 60); 30 fps while waiting and in Low Power Mode (`ProcessInfo.processInfo.isLowPowerModeEnabled`, watch `NSProcessInfoPowerStateDidChange`). Stop entirely asleep. When the light is fully faded (opacity 0) and the orb is hidden, skip the draws even if the link is still running for the fade-out.

### 4.4 How the levels flow in

- **AudioIO** measures two levels per buffer: the mic's (after voice processing) and playback's (what Sosia is saying). It writes them into a shared `VoiceLevels` object (§3.5): two `Atomic<UInt32>` holding a `Float`'s bits, from the `Synchronization` module (macOS 15+). Lock-free and `Sendable`, so the audio thread never waits and never hops to the main actor.
- **Mapping:** AudioIO publishes 0…1, not dB. Start with RMS in dBFS mapped linearly from −50 dB → 0 to −10 dB → 1, clamped; tune by eye against the mockup's simulated range (0.16–1.0 while speaking).
- **Which level drives the light:** Spark's call takes the louder of the two voices. With Sosia, gate by state so room noise doesn't move the light while it works: the mic while listening or hearing; playback while speaking (plus a share of the mic, so barge-in shows); nothing otherwise. `drivingLevel()` in §3.5.
- **Smoothing:** the display link reads the raw level each frame and smooths it (rate 14/s for the edge, 12/s for the orb). AudioIO doesn't smooth.
- **Muted:** the level is 0 (Spark's concept does the same).

## 5. The island under the notch

### 5.1 Which screen

Wake on **the screen under the mouse** (`NSEvent.mouseLocation`, then the `NSScreen` whose frame contains it). That is where the person is looking, and it is the screen the shortcut was pressed on in practice. `NSScreen.main` (the key window's screen) is a fallback. Stay on that screen for the whole session; don't follow the mouse mid-sentence. Rebuild on `NSApplication.didChangeScreenParametersNotification`.

### 5.2 Where on it

```swift
struct IslandPlacement {
    /// The island's top-centre, in AppKit global coordinates (y up).
    static func anchor(on screen: NSScreen) -> CGPoint {
        let f = screen.frame
        let gap: CGFloat = 10                                   // mockup: 42 − 32
        if screen.safeAreaInsets.top > 0,                        // a notch
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let notchMidX = (left.maxX + right.minX) / 2        // the notch's centre (the screen's centre in practice)
            return CGPoint(x: notchMidX, y: f.maxY - screen.safeAreaInsets.top - gap)
        }
        var menuBar = f.maxY - screen.visibleFrame.maxY         // 0 when the menu bar hides itself
        if menuBar <= 0 { menuBar = NSStatusBar.system.thickness }
        return CGPoint(x: f.midX, y: f.maxY - menuBar - gap)
    }
}
```

- The notch's width is `right.minX − left.maxX`. The island (268 pt narrow) is always wider than a notch (about 185–200 pt), so it simply centres under it. Nothing needs the width except a possible future "grow out of the notch" animation.
- `auxiliaryTopLeftArea`/`auxiliaryTopRightArea` are given in the screen's own coordinates on some systems and global on others; take only their widths and the screen's `frame` if in doubt (check on the real Mac, §10).
- Full-screen apps hide the menu bar; the notch stays. `safeAreaInsets.top` is still right, so the island sits under the notch, over the app.
- **Not verified here:** this shell's session reported one screen, "Built-in Display", 2294 × 1432 at 1× with no safe-area insets and a 30 pt menu bar. That is not what the M3 Pro's notched panel normally reports, so the session was probably seeing a different display set-up. Check on the Mac itself.

### 5.3 Multiple displays

- The island and the edge light go on the active screen only.
- The ghost pointer, highlights and confirm tag go wherever their target is. Create a stage panel for each screen at wake (cheap: they are empty and click-through), and give each drawing to the panel whose screen contains it. A pointer move between screens hands over at the boundary; for a prototype, jumping to the other panel at the start of the move is fine.

## 6. Ghost pointer, ripple, highlights, markers, confirm

### 6.1 Coordinates

Accessibility and `CGEvent` use **global top-left points**: (0, 0) is the top-left of the primary screen (`NSScreen.screens[0]`, the one with the menu bar), y down. AppKit uses **global bottom-left**: (0, 0) the bottom-left of the same screen, y up. Panels' content views here are flipped (y down), so:

```swift
enum ScreenSpace {
    /// The primary screen's height: the pivot between the two systems.
    @MainActor static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// An AX / CGEvent rect (top-left, y down) to AppKit global (bottom-left, y up).
    @MainActor static func appKit(fromAX r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// An AX point to a flipped view covering `screen` (y down from the screen's top-left).
    @MainActor static func local(fromAX p: CGPoint, on screen: NSScreen) -> CGPoint {
        let topLeftAX = CGPoint(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY)
        return CGPoint(x: p.x - topLeftAX.x, y: p.y - topLeftAX.y)
    }
}
```

Everything Hands and Eyes hand to the overlay stays in AX coordinates; the overlay converts at the last moment. Points are points; Core Animation handles Retina.

### 6.2 The pointer and ripple

- **Layers:** a `CAShapeLayer` for the arrow (the SVG path scaled by 1.2, tip at the layer's anchor), fill orb body, stroke white 1.92 pt, round joins, shadow (offset 0, 2 down; radius about 2.5; colour `rgba(10,30,80,0.4)`). A `CAShapeLayer` circle for the ripple.
- **Move:** a `CAKeyframeAnimation` on `position` along a quadratic curve from start to target whose control point is the midpoint lifted by `2 × min(46, 0.09 × distance)` (that gives the mockup's peak lift exactly at the middle), duration 0.72 s, timing `CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)` (ease-in-out cubic). Set the model `position` to the target first, so the layer stays there. A new move mid-flight starts from `presentation()?.position`.
- **Click:** a keyframe on `transform.scale`: 1 → 0.84 at once, hold 140 ms, back to 1. The ripple: a group of `transform.scale` 0.35 → 1.25 and `opacity` 1 → 0, linear, 0.52 s, at the tip.
- **Show and hide:** opacity 0 ↔ 1 over 260 ms ease-out (`controlPoints: 0.2, 0.8, 0.2, 1`). Shown from the first action of a turn until the turn ends.
- **Where it starts:** the mockup parks it at a fixed point. Natively, start it at the real mouse position the first time in a turn (it "steps out of" your pointer), then from wherever it last was.
- **Never slow an action down.** The animation is for reading, not a gate. The spec wants one AX action in 150 ms. `pointer.move(to:)` returns when the pointer is about 80 % there (or at once if it is already within 40 pt), and Hands acts then. For short hops, scale the duration down: `clamp(240 ms, 720 ms, 240 + 0.6 × distance ms)`. In a batch (§9.2 of the spec) the pointer may lag behind the actions; that's fine.
- **When Hands moves the real pointer** (`CGEvent`, SPEC §8.2 point 2), the ghost should be at the same spot first, so the two coincide.
- Everything in the stage panel is above all windows (`.screenSaver` level). The real cursor is drawn above that by the system, which is right.

### 6.3 Highlight boxes and point markers

Not in the Edge mockup (Look 2 and 4 hint at them), so keep them in Edge's language and small:

- **Highlight box:** a rounded rect 3 pt outside the AX frame, radius `min(14, height / 2)`, 2 pt stroke in orb body at 85 %, glow fill at 12 %, fades in 200 ms ease-out, gone 1.5 s after the action or when replaced.
- **Point marker:** a 10 pt dot in orb body with a 2 pt white ring and the ripple's glow, plus an optional label in a small glass tag (Look 4's tag: padding 7 × 11, radius 13, 12.5 pt semibold).
- Both live in the stage panel, in AX coordinates converted as in §6.1, and clear on stop, sleep, or a new turn.

### 6.4 The light round the target

The ring from §1.5. Two ways, both cheap:

- **SwiftUI:** `RoundedRectangle(cornerRadius: 14).strokeBorder(AngularGradient(stops: …, center: .center, angle: .degrees(ea − 90)), lineWidth: 2)` plus `.shadow(color: glow.opacity(0.55), radius: 17)`. SwiftUI's 0° is 3 o'clock, CSS's is 12, hence −90°. Updated from the display link while a confirm waits (30 °/s).
- **The edge shader again,** with the target's rect instead of the screen's and a 2 pt line, as a fifth small layer. Same code, exact same look.

Prefer the SwiftUI version first; it's 10 lines.

### 6.5 The confirm row beside the target

- **The mockup** puts the question and keys in the island ("Send this reply to Dana? ↩ Send · esc Cancel") and only the light round the target.
- **The spec** (§10, §11) says the question appears next to the thing it's about.
- **Recommendation: both.** The island's ask row stays (it's always findable, top centre). Beside the target, a small glass **confirm tag**: the two keys (`↩ Send`, `esc Cancel`, the `.k` styles from §1.3) and, if room, the short question. Place it 12 pt to the right of the ring, vertically centred; flip to the left if it would leave the screen's visible frame; else below; clamp inside the visible frame. Look 4's tag is the style. The owner decides (open question 4).
- **Keys:** the panels never take key focus, so Return and Esc go to the person's app. Safety's active `CGEventTap` (it already needs one for Esc-Esc and for "your input wins") must **consume** Return and Esc while a confirm waits, so Return doesn't type a newline into the reply. The overlay only shows; Safety decides. Clicking the tag's keys works too (the tag sits in a panel that takes clicks: put it in the island panel's sibling, or give the confirm tag its own tiny clickable panel).

## 7. Accessibility of the overlay

- **VoiceOver:** the edge, orb, pointer, ripple and rings are decoration (`accessibilityHidden`/`isAccessibilityElement = false`). The island is a group labelled "Sosia" with the state as text, and real buttons: "Mute microphone" and "Stop" (help: "Esc twice"). On a state change and on every confirm, post an announcement: `NSAccessibility.post(element: islandView, notification: .announcementRequested, userInfo: [.announcement: "Waiting for you. Send this reply to Dana?", .priority: NSAccessibilityPriorityLevel.high.rawValue])`. Don't announce captions: Sosia is already speaking them.
- **Reduce Motion** (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`): the orb follows Spark's rule (no drift or swell; brightness and band only). The edge light stops turning (fixed angle) and changes only in brightness with the level. The pointer jumps to the target with a 150 ms cross-fade instead of travelling; the ripple becomes a single 200 ms fade. The island fades instead of scaling.
- **Increase Contrast** (`accessibilityDisplayShouldIncreaseContrast`): the island gets an opaque fill (`--win`) and a 1 pt border in ink at 30 %; Stop keeps its contrast already. The edge drops the translucent band and draws the line at full strength, 1 pt wider. The pointer's white stroke goes to 2.5 pt.
- **Reduce Transparency** (`accessibilityDisplayShouldReduceTransparency`): the island's glass becomes solid `--win`.
- Watch `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification` on `NSWorkspace.shared.notificationCenter` and re-read all three.

## 8. Recommendations for the plan

### 8.1 Overlay module layout

```
Sources/Overlay/
  Overlay.swift              public API: the @MainActor Overlay object other modules call (§8.3)
  OverlayModel.swift         @Observable state the SwiftUI island reads (phase, label, caption, ask, timer)
  Panels/
    OverlayPanel.swift       the NSPanel subclass and its settings (§2.3)
    StagePanel.swift         full screen, click-through; hosts StageView
    IslandPanel.swift        small, clickable; hosts the SwiftUI island; placement (§5)
    ScreenSpace.swift        AX ↔ AppKit ↔ local conversions (§6.1)
  Render/
    OverlayShaders.swift     the Metal source as a string (§3.4)
    OverlayRenderer.swift    device, queue, two pipelines, draw(orb:), draw(edgeStrip:)
    FrameClock.swift         the display link: start on wake, stop after the fade; frame-rate range
    OrbAnimator.swift        targets, smoothing, uniforms (§3.5)
    EdgeAnimator.swift       angle, level, fade, uniforms (§3.5)
    VoiceLevels.swift        the two atomics AudioIO writes (§4.4)
    UnitBezier.swift
  Views/
    StageView.swift          layer-hosting NSView: four edge strips, pointer layer, drawings layer
    OrbLayerView.swift       NSViewRepresentable wrapping the orb's CAMetalLayer, for the island
    IslandView.swift         SwiftUI: row, caption, buttons, ask row
    GhostPointer.swift       the arrow and ripple layers and their animations (§6.2)
    Drawings.swift           highlight boxes, point markers, target ring, confirm tag
  Style/
    Tokens.swift             the day/night colours, curves, sizes from §1 in one place
  Debug/
    StoryPlayer.swift        plays the mockup's story natively (§8.4)
Tests/OverlayTests/
  ShaderCompileTests.swift   the source compiles; both pipelines build; uniform struct layouts
  AnimatorTests.swift        targets per state; smoothing; fade timing; Reduce Motion
  ScreenSpaceTests.swift     AX ↔ local with a fake two-screen layout
  RenderSnapshotTests.swift  offscreen renders of the orb and an edge strip to PNG; non-blank, symmetric checks
```

### 8.2 View tree

```
StagePanel (per screen, click-through, .screenSaver)
└── StageView (layer-hosting NSView, flipped)
    ├── edgeTop / edgeBottom / edgeLeft / edgeRight   CAMetalLayer ×4   (active screen only)
    ├── drawingsLayer                                  highlight boxes, markers, target ring (SwiftUI in an NSHostingView is fine)
    ├── rippleLayer                                    CAShapeLayer
    └── pointerLayer                                   CAShapeLayer
IslandPanel (active screen, clickable, .screenSaver)
└── NSHostingView(IslandView)
    └── IslandView
        ├── glass: NSVisualEffectView (.behindWindow, state .active) + tint, radius 24/26
        ├── HStack: OrbLayerView (36 cell, 51.2 drawable, unclipped) · state + timer / caption · Mute · Stop
        └── ask row (confirm only)
ConfirmTag (beside the target; in a small clickable panel or the island panel's sibling)
```

### 8.3 State model and how other modules drive it

One `@MainActor final class Overlay`, created by App at launch. Other modules call it; it never calls them except through two closures.

```swift
@MainActor public final class Overlay {
    public let levels = VoiceLevels()                        // AudioIO writes here from any thread

    public var onStop: (() -> Void)?                         // App wires these to Safety
    public var onMuteToggle: (() -> Void)?

    public func wake(on screen: NSScreen? = nil)             // App, on ⌃Space
    public func sleep()                                      // App, when the conversation ends
    public func setPhase(_ phase: OverlayPhase, step: String? = nil)   // Listener, Brain, Hands, Speaker
    public func showCaption(_ who: CaptionSource, words: String, provisionalTail: Int = 0)  // Listener (you), Speaker (Sosia)
    public func clearCaption(after: Duration)                // 0.8 s you, 1.1 s Sosia
    public func movePointer(to axPoint: CGPoint) async       // Hands; returns at ~80 % (§6.2)
    public func click(at axPoint: CGPoint)                   // Hands, after the action
    public func hidePointer()
    public func highlight(_ axRect: CGRect, id: String)      // Hands / Brain's point_at tool
    public func mark(_ axPoint: CGPoint, label: String?, id: String)
    public func clearDrawings()
    public func showConfirm(_ question: String, target axRect: CGRect?)   // Safety
    public func hideConfirm()                                 // Safety, on Return / Esc / stop
}
```

Who calls what:

| Module | Calls |
|---|---|
| App | `wake`, `sleep`; wires `onStop`, `onMuteToggle` |
| AudioIO | `levels.setMic`, `levels.setPlayback` (any thread, 30–60 Hz) |
| Listener | `setPhase(.listening/.hearing)`, `showCaption(.you, …)` |
| Brain | `setPhase(.thinking/.working, step:)` |
| Speaker | `setPhase(.speaking)`, `showCaption(.sosia, …)` |
| Hands | `movePointer`, `click`, `highlight`, `mark`, `hidePointer` |
| Safety | `showConfirm`/`hideConfirm`, `setPhase(.waiting)`; receives `onStop` |

Phase changes are the only thing that need ordering; everything else is idempotent. Keep `Overlay` free of business logic: it shows what it's told.

### 8.4 Order of work and how to check it

1. **Panels and placement.** Both panels, click-through stage, island placement on the mouse's screen, wake/sleep fade. A plain rounded rect for the island. Check: clicks pass through the stage; the island's buttons work; the person's app keeps focus; nothing shows in a screenshot (`screencapture`), as `sharingType = .none` should do.
2. **Renderer and orb.** Runtime-compiled shaders, the display link, the orb in the island. Tests: shader compiles; uniform layouts; an offscreen render is not blank.
3. **Edge light.** Four strips, levels from a fake `VoiceLevels` driven by the mockup's `level()` function.
4. **Island in full.** SwiftUI row, caption, buttons, ask row, widths and curves, night mode.
5. **Ghost pointer, ripple, drawings, target ring, confirm tag,** with the AX conversions.
6. **Accessibility and preferences** (§7).
7. **Story player and visual check:**
   - `Sosia --debug-story [--at ms] [--pause] [--dark]` (or a hidden menu item) plays the mockup's 22.5 s story natively: `STATES`, `YOU`, `SAY`, `STEPS`, `CLICKS`, `FLAGS` and `level()` copied from `mock.js`. Pointer targets are fixed points scaled from the 1440 × 900 stage to the real screen. No Mail needed.
   - In debug builds an environment switch (`SOSIA_OVERLAY_CAPTURABLE=1`) sets `sharingType = .readOnly`, or `screencapture` sees nothing.
   - Screenshot at the chapters (wake 600, talk 2100, act 6100, speaking 13500, confirm 15000/15500, sent 17600), day and night: `--at <ms> --pause`, then `screencapture -x -D 1 shot.png`.
   - Reference shots of the mockup from headless Chrome, which works on this Mac: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --window-size=1440,900 --virtual-time-budget=1500 --screenshot=out.png "file://…/mockups/1-edge.html?at=13500&pause=1&bare=1"` (add `--force-device-scale-factor=2` for detail). Note: under headless virtual time the mock's reply box (a CSS animation) doesn't appear; that's the fake desktop, not the look.
   - Compare side by side by eye (the island, the light's depth and colours, the pointer). Pixel diffs won't work: the desktops differ.
   - Energy: idle 60 s and awake 60 s with `powermetrics`; idle must show no Sosia GPU or display-link activity.

## 9. What was checked, and how

- **Shader compile:** `MTLDevice.makeLibrary(source:)` plus both render pipelines, 63–80 ms. Scratchpad: `/private/tmp/claude-501/s/498792260002/scratchpad/edge/rt/compile.swift`.
- **Offscreen renders** of the orb (idle, speaking, working, night) and the full edge at 3024 × 1964: `rt/render.swift`; PNGs in `rt/`. The orb looks like Spark's.
- **Uniform layouts:** `OrbUniforms` 112 bytes (palette at 48), `EdgeUniforms` 96 bytes (colours at 64) in Swift, matching Metal's rules.
- **Swift driver** compiles under Swift 6 language mode: `rt/Drive.swift`.
- **SwiftPM `.metal` handling:** `edge/spm/`, fails without the toolchain as described.
- **Mockup reference screenshots:** `edge/shots/`, including 2× crops of the edge that show the crisp inner edge.

## 10. Not verified (check on the Mac)

- Notch metrics: this session's `NSScreen` reported no notch (§5.2).
- Whether clicks on the island panel's transparent margins fall through (§2.3).
- Whether ScreenCaptureKit honours `sharingType = .none` on macOS 26.6 (exclude the app in the filter anyway).
- The built-in display's real corner radius for the edge light.
- `NSVisualEffectView` behind-window blur in a `.screenSaver`-level non-activating panel (expected to work with `state = .active`).
- Real power numbers.

## Open questions

1. **A "Thinking" state?** Spark's orb has one (a sweeping band) and Sosia has the same gap between your turn and the first token. The spec's list has six states. Recommend adding it as a seventh, labelled "Thinking".
2. **The edge's glow:** keep the mockup's crisp-edged band exactly, or soften its inner edge into a real glow? The port matches the mockup; softening is a one-line change.
3. **Island glass:** the mockup's frosted glass (`NSVisualEffectView` plus tint) or macOS 26's Liquid Glass? Recommend the mockup's for the prototype.
4. **Confirm placement:** island only (the mockup), beside the target only (the spec), or both (recommended)?
5. **Ghost pointer pace:** may actions run before the pointer arrives (recommended: at ~80 %), or must the pointer always arrive first?
6. **Metal Toolchain:** install it (`xcodebuild -downloadComponent MetalToolchain`) and use a `.metal` resource, or keep run-time compilation (recommended; nothing to install)?
