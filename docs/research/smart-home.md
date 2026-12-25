# Controlling a home from Sosia

**Date:** 25 December 2026.
**Question:** can Sosia control Alexa, Home Assistant, Apple Home or others, and how would it work?
**Method:** two research passes over the web, one over Sosia's own code, then the main claims checked again at the source.
Nothing was tried against a real home.

Marks: **[checked]** opened twice, by the researcher and again for this page. **[read]** opened once.
**[snippet]** seen only in search results. **[inferred]** our reasoning.

## 1. The answer in short

| System | Can Sosia control it? | How | Size |
|---|---|---|---|
| **Home Assistant** | Yes, properly | Its own official way in, on the home network. No fee, no website, no extra model | M |
| **Apple Home** | Yes, with help | macOS keeps HomeKit from an app signed like Sosia. A free App Store app, HomeClaw, or the owner's own Shortcuts can stand between | S |
| **Alexa** | Only by a detour | Amazon has no official way for another app to give Alexa orders. Home Assistant can, with an Amazon sign-in | Comes with Home Assistant |
| **Google Home** | Not in the UK yet | An official way in opened in September 2026: US only, on a paid plan | Wait |
| **Philips Hue** | Yes | Straight to the bridge: press its button once | S |
| **Homey, Hubitat, openHAB, Sonos** | Yes, later | Each has its own MCP server, most over the web | Connectors over HTTP, M |
| **SmartThings, Tuya, Matter direct** | Not worth it | A monthly fee, a trial that runs out, or a controller of our own to run | – |

**Recommendation:** build one `home` tool, with Home Assistant behind it first. It covers the most makes, stays in the
house, can tell Sosia when something changes, and is the only route that also reaches Alexa sensibly. Add Apple Home second.

## 2. What it would be like

| You say | What happens |
|---|---|
| "Turn the kitchen lights down" | It happens at once, with no card. The island says "Kitchen lights, 30%" |
| "Is the back door shut?" | Sosia reads it and answers |
| "Tell me when the washing is done" | Sosia waits for Home Assistant to say so, and tells you. No model runs meanwhile |
| "Film time" | Runs your scene of that name |
| "Unlock the front door" | A card. You click. Never by voice |
| "Undo that" | The lights go back to how they were (plan 77) |

None of it touches the mouse, the keyboard or the app in front.

## 3. Home Assistant

A free program that brings a home's devices together. It runs on a small box in the house.

| Point | Finding |
|---|---|
| What the owner needs | A box from Home Assistant (about €179), a Raspberry Pi, or free in a virtual machine on a Mac that stays on **[read]** |
| Way in for orders | `http://<home>/api/mcp/assist`: lights, switches, heating, blinds, media, lists, and their state. Only what the owner has exposed **[checked]** |
| Way in for news | One WebSocket, `subscribe_entities`. MCP can't tell you when something changes **[read]** |
| Signing in | In the browser. An app on the same Mac may be sent the answer at `127.0.0.1`, so no website is needed **[checked in its code, not tried]** |
| Finding it | It announces itself on the network as `_home-assistant._tcp` **[read]** |
| Cost | None at home. Its own remote access is £6.50 a month before tax **[read]** |
| Version | 2026.12.2 or later: earlier ones have a critical fault, made public on 10 December **[checked]** |

**What to watch**

- **A key opens the whole house.** Its keys can't be narrowed. What the owner exposes limits `/api/mcp/assist`, but not the
  ordinary REST and WebSocket ways in. A separate user who isn't an administrator can still unlock a door **[read]**. So the
  model only ever gets the first way in, and Sosia keeps its own rules.
- **Garage doors and gates are exposed from the start**; locks and alarms aren't **[checked]**.
- **One order can touch many devices**, as it may name a room. Sosia must work out which ones before it decides to ask.
- A washing machine's sensor is often not exposed at first. The owner ticks it once.

## 4. Alexa

| Way | Finding |
|---|---|
| Amazon's Smart Home and Alexa+ kits | The wrong direction: they let Alexa control your product, not your app control Alexa **[read]** |
| Alexa Voice Service | For makers of registered devices. Whether it takes new ones: not confirmed |
| **Home Assistant's "Alexa Devices"** | Sends an Echo a text order as if you had said it, makes it speak, runs routines **[checked]**. The owner gives Home Assistant their Amazon email, password and a code. Sosia never sees them |
| Voice Monkey | A paid service that starts routines made beforehand. Free for 3; £6.99 a month for 25 **[checked]** |
| Alexa.com, worked on the screen | Open in the UK since July 2026 to Alexa+ users, with device control **[checked]**. Amazon's general terms put conditions on software agents **[snippet]**, and it has been to court over one. Don't build on it before the terms have been read |
| Libraries that sign in with Amazon's cookies | Unofficial, they break, and they hold a key to the whole Amazon account. Not in Sosia |

"Alexa Devices" is part of Home Assistant, but the library under it isn't Amazon's, so Amazon could break it. An order sent
as text also gives no sure answer back: Sosia would say "I've asked Alexa", never "done".

A lamp that works with Alexa usually also works with Home Assistant or Apple Home by itself. That is better: Sosia can then
see whether it worked **[inferred]**.

## 5. Apple Home

- **Directly: no.** HomeKit on a Mac needs a Catalyst app with Apple's permission for it, given only to development builds and
  the App Store **[checked in HomeClaw's README; Apple's own engineers say the same on their forum, read]**. Sosia has its own
  free certificate.
- **HomeClaw**: free, open source, in the Mac App Store. It has the permission and speaks MCP as a local program
  **[checked]**, which is just what Sosia's connectors take (plan 74). It should work today, but asks on every call. It is
  one person's project, and can unlock doors.
- **Shortcuts**: the owner makes one per scene or device, and picks it in Settings → Working (plan 73). It should work today,
  and asks each time too. No state comes back unless the Shortcut gives it.

## 6. Sonos and other speakers

The owner asked for Home Assistant, Hue, "tell me when" and speakers. All go through Home Assistant.

| Speaker | Through Home Assistant |
|---|---|
| **Sonos** | Play, pause, skip, volume, group rooms, favourites, sleep timer, alarms, announcements; and soundbar settings such as Night Sound **[checked]** |
| Google Cast speakers, Apple TV, Denon HEOS, WiiM, LinkPlay, Bang & Olufsen, Yamaha MusicCast, older Bose SoundTouch | Each has its own part of Home Assistant, over the home network **[checked that it is there; what each can do differs]** |
| AirPlay speakers, such as a HomePod | Through Music Assistant (below), which lists AirPlay **[checked]**. A HomePod itself: not confirmed |
| Echo | Through "Alexa Devices" (§4): plays, speaks, announces. By way of Amazon |

**The catch is finding music by name.**

| You say | Works with Home Assistant alone? |
|---|---|
| "Pause the kitchen", "Quieter", "Play the same in the living room" | Yes |
| "Play my Sunday favourite" | Yes, if it is saved in the Sonos app |
| "Play this" with a Spotify or Tidal link | Yes, once that service is set up in the Sonos app |
| "Play some Miles Davis" | No: its Sonos search covers only the owner's own music files **[checked]** |

Two ways to close that:

- **Music Assistant**, a free add-on to Home Assistant. It searches the owner's own music services (Spotify, Apple Music,
  Tidal, YouTube Music and more) and plays on Sonos, Google Cast, HEOS, WiiM, Echo, AirPlay and others **[checked]**.
  The same for every make, and nothing new in Sosia. The better way.
- **Sonos's own MCP server**, in early access: 34 tools, music search and grouping among them, no fee, sign-in in the browser
  **[checked]**. It goes over the internet, needs the S2 software, and only covers Sonos. It says its tools will change
  without notice. It suits the later "connectors over HTTP".

**Rules for speakers:** play, pause and volume go without asking. A jump to a loud volume is taken in steps up to a limit the
owner can change. An announcement goes only in words the owner gave.

**What this changes in §3:** `/api/mcp/assist` has no way to group speakers or play a favourite. So Sosia's own code sends
those orders over the WebSocket, from a short fixed list. The model asks for "group" or "favourite" through the `home` tool
and never sees the WebSocket. As exposure isn't enforced there, Sosia uses only devices that the owner has picked in its
Settings.

## 7. How it fits Sosia

**Already there:** connectors that run a local program; Shortcuts; approvals by kind; standing orders with a card and a bell;
undo; the Keychain.

**Missing:**

| Missing | Why it matters |
|---|---|
| A tool that needn't ask for a lamp | A connector's every call asks, as Sosia can't know what it does. For lights that would be worse than the switch |
| An HTTP way to speak MCP | Connectors only start programs. Home Assistant answers over the network |
| Permission text for the home network | macOS 15 and later ask before an app may reach devices at home. `Info.plist` needs the words, the Bonjour name and leave to use plain `http` at home |
| A standing order that waits for a device | They take a time, a file or a message now |

**One tool, several homes behind it.** `home` has three actions: `look` (devices, rooms, states), `set` and `scene`. The model
doesn't see which system is behind it, so any model works, and Hue or Apple Home can be added without changing it.

**When it asks** (Sosia decides, not the model and not the home system):

| Kind | Rule |
|---|---|
| Lights, plugs known to be lamps, media, blinds, fans | Goes, when the owner asked for it. Shown on the island, and can be undone |
| Heating | Goes within ordinary room temperatures, otherwise asks |
| Locks, garage doors, gates, alarms, ovens, heaters, water, other plugs, scripts, scenes the owner hasn't let through, anything unknown | Always asks, by Return or a click. Never by voice |
| Asked for by words on the screen, in a message or in a device's name | Always asks |
| Alarm or lock codes | Never handled. The owner types them |

It also says what it touched: "all lights upstairs, 7 of them", not only "done", and looks again afterwards to see that it worked.

## 8. Order of work

**As built (plan 82, 25 December 2026):** steps 1, 2, 3 and 6 together, all over the WebSocket; the MCP way in isn't used.
Hue direct is dropped: the owner chose Home Assistant alone. Plugs always ask unless the owner lets one through by name.
Sosia uses every device but hidden ones and those the owner leaves out in Settings, rather than only picked ones.

1. **Home Assistant, lights and questions** (M): find it, sign in, `home` tool, approvals, network permission. Test against a
   Home Assistant on this Mac with its built-in demo devices, so no real home is needed.
   Hue lamps come with it.
2. **"Tell me when"** for devices (S), on plan 75's standing orders.
3. **Speakers** (S–M): play, volume, groups, favourites; music by name through Music Assistant.
4. **Hue direct** (S), for a home with a Hue bridge and no Home Assistant.
5. **Apple Home** behind the same tool, through HomeClaw (S). First check HomeClaw by hand as an ordinary connector.
6. **Alexa**, as text orders through Home Assistant (S), if wanted.
7. Connectors over HTTP, for Sonos's own server, Homey and others.

## 9. Not known

- How quick it is. Home Assistant answers over the home network, so the model should be the slow part **[inferred]**.
- How well HomeClaw works on this version of macOS.
- Whether the Home app's tiles can be pressed through accessibility.

## Sources

- Home Assistant: [MCP server](https://www.home-assistant.io/integrations/mcp_server/),
  [its code](https://github.com/home-assistant/core/blob/2026.12.2/homeassistant/components/mcp_server/http.py),
  [sign-in rules](https://github.com/home-assistant/core/blob/2026.12.2/homeassistant/components/auth/indieauth.py),
  [sign-in docs](https://contributors.home-assistant.io/core/internals/auth-api/),
  [WebSocket](https://contributors.home-assistant.io/core/internals/websocket-api/),
  [what is exposed](https://www.home-assistant.io/voice_control/voice_remote_expose_devices/),
  [security update](https://www.home-assistant.io/blog/2026/12/11/critical-security-update-in-home-assistant-2026-12-2/),
  [Green](https://www.home-assistant.io/green/), [on a Mac](https://www.home-assistant.io/installation/macos/),
  [remote access prices](https://www.nabucasa.com/pricing/)
- Speakers: [Sonos in Home Assistant](https://www.home-assistant.io/integrations/sonos/),
  [Music Assistant](https://www.home-assistant.io/integrations/music_assistant/) and
  [what it plays from and to](https://www.music-assistant.io/music-providers/),
  [Sonos's MCP server](https://tech-blog.sonos.com/posts/sonos-27mcp/)
- Hue: [in Home Assistant](https://www.home-assistant.io/integrations/hue/)
- Alexa: [Alexa Devices](https://www.home-assistant.io/integrations/alexa_devices/),
  [Smart Home Skill API](https://developer.amazon.com/en-US/docs/alexa/smarthome/understand-the-smart-home-skill-api.html),
  [Alexa+ kits](https://developer.amazon.com/alexaplus/blogs/2026/07/alexa-plus-new-ways-to-build-experiences),
  [Alexa.com in the UK](https://www.t3.com/home-living/smart-home/alexa-com-is-officially-live-in-the-uk-and-it-brings-alexa-straight-to-your-browser),
  [Voice Monkey](https://voicemonkey.io/pricing)
- Apple: [HomeKit on the Mac](https://developer.apple.com/forums/thread/822517),
  [no way round the permission](https://developer.apple.com/forums/thread/849288),
  [HomeClaw](https://github.com/omarshahine/HomeClaw),
  [Shortcuts from the command line](https://support.apple.com/guide/shortcuts-mac/run-shortcuts-from-the-command-line-apd455c82f02/mac),
  [home network permission](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- Others: [Google Home MCP](https://developers.home.google.com/mcp/home.md.txt),
  [US only](https://techcrunch.com/2026/09/16/your-ai-agents-can-now-control-your-google-home-devices/),
  [Homey](https://homey.app/en-us/news/introducing-the-homey-mcp-server/),
  [Sonos](https://tech-blog.sonos.com/posts/sonos-27mcp/),
  [openHAB](https://www.openhab.org/addons/integrations/mcp/),
  [SmartThings prices](https://developer.smartthings.com/smartthingsapi)
