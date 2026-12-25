import AppKit
import Brain
import WebKit

/// Plays one camera's live picture (plan 84), with WebKit's own WebRTC. The page in it is Sosia's: it gets the messages that
/// set the picture up, never the key or where Home Assistant is, and may load nothing. There is no sound.
protocol CameraPlaying: AnyObject {
  var view: NSView { get }
  /// Makes the offer.
  func start(_ setup: JSONValue)
  func answer(_ sdp: String)
  func candidate(_ candidate: JSONValue)
  func close()
}

enum CameraEvent: Equatable {
  case offer(String)
  case candidate(JSONValue)
  /// The picture's width by its height.
  case shape(Double)
  case playing
  case ended
}

final class CameraPlayer: NSObject, CameraPlaying, WKNavigationDelegate, WKScriptMessageHandler {
  private let web: WKWebView
  private let heard: (CameraEvent) -> Void
  /// What came before the page was there.
  private var early: [(String, [String: Any])]? = []
  private var watching: Task<Void, Never>?
  var view: NSView { web }

  init(_ heard: @escaping (CameraEvent) -> Void) {
    self.heard = heard
    let settings = WKWebViewConfiguration()
    settings.websiteDataStore = .nonPersistent()
    settings.mediaTypesRequiringUserActionForPlayback = []
    settings.preferences.javaScriptCanOpenWindowsAutomatically = false
    // Any size: its card gives it another.
    web = WKWebView(frame: CGRect(x: 0, y: 0, width: 444, height: 250), configuration: settings)
    super.init()
    web.navigationDelegate = self
    web.underPageBackgroundColor = .black
    // It holds this strongly, until `close`.
    settings.userContentController.add(self, name: "sosia")
    web.loadHTMLString(Self.page, baseURL: nil)
  }

  func start(_ setup: JSONValue) { run("start(JSON.parse(setup))", ["setup": setup.line]) }
  func answer(_ sdp: String) { run("await answer(sdp)", ["sdp": sdp]) }
  func candidate(_ candidate: JSONValue) { run("await candidate(JSON.parse(one))", ["one": candidate.line]) }

  func close() {
    web.configuration.userContentController.removeScriptMessageHandler(forName: "sosia")
    web.navigationDelegate = nil
    watching?.cancel()
    early = nil
    // Hangs up now, not when the view happens to go.
    web.callAsyncJavaScript("stop()", in: nil, in: .page)
    web.loadHTMLString("", baseURL: nil)
    web.removeFromSuperview()
  }

  private func run(_ code: String, _ words: [String: Any]) {
    if early != nil {
      early?.append((code, words))
    } else {
      web.callAsyncJavaScript(code, arguments: words, in: nil, in: .page)
    }
  }

  func webView(_: WKWebView, didFinish _: WKNavigation!) {
    let waiting = early ?? []
    early = nil
    for (code, words) in waiting { run(code, words) }
  }

  func webViewWebContentProcessDidTerminate(_: WKWebView) { heard(.ended) }

  /// The page is the only one there will ever be.
  func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
  }

  func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let said = message.body as? [String: Any], let kind = said["kind"] as? String else { return }
    switch kind {
    case "offer": if let sdp = said["sdp"] as? String { heard(.offer(sdp)) }
    case "candidate":
      if let one = (said["one"] as? String).flatMap(JSONValue.parse) { heard(.candidate(one)) }
    case "shape":
      if let width = said["width"] as? Double, let height = said["height"] as? Double, width > 0, height > 0 {
        heard(.shape(width / height))
      }
    case "playing":
      heard(.playing)
      watch()
    case "ended": heard(.ended)
    default: break
    }
  }

  /// A line can stay up with nothing coming, and a picture that stands still must not pass for a live one. Looked at from
  /// here, as WebKit slows a page's own clocks when it isn't in view.
  private func watch() {
    guard watching == nil else { return }
    watching = Task { [weak self] in
      var (last, still) = (-1, 0)
      while still < 3 {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, let web = self?.web else { return }
        let bytes = try? await web.callAsyncJavaScript("return await received()", contentWorld: .page) as? Int
        still = (bytes ?? last) > last ? 0 : still + 1
        last = max(last, bytes ?? last)
      }
      if !Task.isCancelled { self?.heard(.ended) }
    }
  }

  static let page = """
    <!doctype html><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy"
      content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; media-src blob: mediastream:">
    <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}video{width:100%;height:100%;object-fit:contain}</style>
    <video autoplay muted playsinline></video>
    <script>
    const video = document.querySelector("video");
    const say = (kind, more) => window.webkit.messageHandlers.sosia.postMessage({kind, ...more});
    let line = null, early = [];
    video.onresize = () => say("shape", {width: video.videoWidth, height: video.videoHeight});
    video.onplaying = () => say("playing");
    // How much of the picture has come so far.
    async function received() {
      let bytes = 0;
      for (const one of (await line.getStats()).values())
        if (one.type === "inbound-rtp" && one.kind === "video") bytes += one.bytesReceived;
      return bytes;
    }
    async function start(setup) {
      line = new RTCPeerConnection(setup.configuration || {});
      if (setup.dataChannel) line.createDataChannel(setup.dataChannel);
      line.ontrack = (event) => {
        // The sound is asked for, as Ring wants it to be, and left out.
        if (event.track.kind !== "video") return;
        video.srcObject = new MediaStream([event.track]);
        video.play().catch(() => {});
      };
      line.onicecandidate = (event) => {
        if (event.candidate && event.candidate.candidate) say("candidate", {one: JSON.stringify(event.candidate.toJSON())});
      };
      line.onconnectionstatechange = () => {
        // One that is only "disconnected" often comes back. If it doesn't, nothing more comes, and Sosia notices.
        if (["failed", "closed"].includes(line.connectionState)) say("ended");
      };
      line.addTransceiver("audio", {direction: "recvonly"});
      line.addTransceiver("video", {direction: "recvonly"});
      try {
        await line.setLocalDescription(await line.createOffer());
        say("offer", {sdp: line.localDescription.sdp});
      } catch { say("ended"); }
    }
    async function answer(sdp) {
      if (!line || line.signalingState !== "have-local-offer") return;
      try { await line.setRemoteDescription({type: "answer", sdp}); } catch { return say("ended"); }
      const waiting = early;
      early = null;
      for (const one of waiting) await candidate(one);
    }
    async function candidate(one) {
      if (early) return early.push(one);
      if (one.sdpMid == null && one.sdpMLineIndex == null) one.sdpMid = "0";
      try { await line.addIceCandidate(one); } catch {}
    }
    function stop() {
      video.srcObject = null;
      if (line) line.close();
    }
    </script>
    """
}
