# Cameras through Home Assistant

**Date:** 2026-12-25. Read from the source of Home Assistant 2026.12.2, its web page's own player, and `python-ring-doorbell`.

## What Ring gives

| Question | Answer |
|---|---|
| Is Ring in Home Assistant? | Yes, an integration of its own: [Ring](https://www.home-assistant.io/integrations/ring/). The owner signs in to Ring there, not in Sosia |
| What each camera becomes | Two things: `live_view`, and `last_recording`, which is off until turned on there and needs a paid Ring plan |
| How the live picture comes | WebRTC only ([source](https://github.com/home-assistant/core/blob/2026.12.2/homeassistant/components/ring/camera.py)). There is no still picture of the live view: a still is taken from the last recording |
| Path of the video | From Ring to this Mac. Home Assistant only passes the messages that set it up |
| Battery | A live view wakes the camera and keeps it awake for as long as it is asked for. Home Assistant sets no end |

Other cameras: Home Assistant says for each which ways it has (`camera/capabilities`): `web_rtc`, `hls`, or none. Its usual set-up
turns most into WebRTC. All but a few give a still picture at `/api/camera_proxy/<id>`.

## How a live picture is set up

Over the WebSocket Sosia already has open:

1. `camera/webrtc/get_client_config` gives the servers that help two machines find each other.
2. `camera/webrtc/offer` with the player's offer. It is a subscription: `session`, then `answer` and `candidate`s come back as events.
3. `camera/webrtc/candidate` sends ours, once the session has a name. Ring needs `sdpMLineIndex` with each.
4. `unsubscribe_events` ends it, and Home Assistant hangs up on Ring.

## What plays it on a Mac

| Way | Verdict |
|---|---|
| WebKit (`WKWebView`), which has WebRTC built in | **Chosen.** Apple's own, nothing to add, and the same engine that plays Ring in Safari |
| Google's WebRTC library | About 10 MB more, from somebody else's builds |
| Home Assistant's own page in a web view | It would need the owner's sign-in there, and shows far more than a camera |

The page in it is Sosia's own, a few lines. It gets only the set-up messages, never the key or where Home Assistant is, and may load nothing.
