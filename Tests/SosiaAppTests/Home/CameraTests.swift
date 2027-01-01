import AppKit
import Brain
import Synchronization
import Testing
import WebKit
import WidgetFacts

@testable import SosiaApp

/// A camera whose side the test plays.
private nonisolated final class FakeLine: CameraLine {
  private struct State {
    var sent: [String] = []
    var hungUp: [Int] = []
    var sink: AsyncStream<JSONValue>.Continuation?
    var next = 0
  }
  private let state = Mutex(State())
  let live: Bool
  let picture: Data?

  init(live: Bool = true, picture: Data? = nil) { (self.live, self.picture) = (live, picture) }

  var sent: [String] { state.withLock { $0.sent } }
  var hungUp: [Int] { state.withLock { $0.hungUp } }
  func say(_ message: JSONValue) { state.withLock { _ = $0.sink?.yield(message) } }
  func breaks() { state.withLock { $0.sink?.finish() } }

  func isLive(_ camera: String) async throws -> Bool { live }
  func setup(for camera: String) async throws -> JSONValue { ["configuration": [:]] }
  func offer(_ offer: String, to camera: String) async throws -> (number: Int, answers: AsyncStream<JSONValue>) {
    let (stream, sink) = AsyncStream<JSONValue>.makeStream()
    let number = state.withLock { state in
      state.sent.append("offer \(offer)")
      state.sink = sink
      state.next += 1
      return state.next
    }
    return (number, stream)
  }
  func candidate(_ candidate: JSONValue, to camera: String, session: String) async throws {
    state.withLock { $0.sent.append("\(session) \(candidate["candidate"]?.string ?? "")") }
  }
  func hangUp(_ number: Int) async { state.withLock { $0.hungUp.append(number) } }
  func still(of camera: String) async throws -> Data {
    guard let picture else { throw HomeLink.Failure.away("the camera gave no picture") }
    return picture
  }
}

private final class FakePlayer: CameraPlaying {
  let view = NSView()
  let heard: (CameraEvent) -> Void
  var took: [String] = []
  var isClosed = false
  init(_ heard: @escaping (CameraEvent) -> Void) { self.heard = heard }
  func start(_ setup: JSONValue) { took.append("start") }
  func answer(_ sdp: String) { took.append("answer \(sdp)") }
  func candidate(_ candidate: JSONValue) { took.append("candidate \(candidate["candidate"]?.string ?? "")") }
  func close() { isClosed = true }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct CameraTests {
  private final class Rig {
    var cards: [Int: WidgetCard] = [:]
    var views: [Int: NSView] = [:]
    var players: [FakePlayer] = []
    var next = 0
    var isAllowed = true
    var isAway = false
    let line: FakeLine
    private(set) var cameras: CameraCards!

    init(_ line: FakeLine) {
      self.line = line
      cameras = CameraCards(
        screen: .init(
          start: { [self] in
            next += 1
            return next
          },
          show: { [self] id, card in
            cards[id] = card
            return true
          },
          close: { [self] id in
            cards[id] = nil
            cameras.closed(id)
          }, player: { [self] id, view in views[id] = view }), line: line,
        isAllowed: { [self] _ in isAllowed }, isAway: { [self] in isAway },
        makePlayer: { [self] heard in
          let player = FakePlayer(heard)
          players.append(player)
          return player
        })
    }

    var words: String? { if case .words(let words)? = cards[1]?.camera?.state { words } else { nil } }

    func until(_ isSo: () -> Bool) async -> Bool {
      for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(10)) }
      return isSo()
    }

    /// Up to a live picture. `isAsked`: its card has a player already, and gets no other.
    func play(_ door: HomeThing, isAsked: Bool = false) async -> CameraEnd {
      async let end = cameras.show(door, patience: .seconds(5))
      let count = players.count
      if !isAsked { _ = await until { players.count > count } }
      players.last?.heard(.offer("mine"))
      let sent = line.sent.count
      _ = await until { line.sent.count > sent || line.sent.last == "offer mine" }
      players.last?.heard(.shape(0.75))
      players.last?.heard(.playing)
      return await end
    }
  }

  private let door = HomeThing(id: "camera.door", name: "Front Door", state: "idle")

  @Test func aLivePictureIsSetUpInOrder() async throws {
    let rig = Rig(FakeLine())
    async let end = rig.cameras.show(door, patience: .seconds(5))
    #expect(await rig.until { rig.players.first?.took == ["start"] })
    let player = try #require(rig.players.first)
    #expect(rig.words == "Asking the camera for its picture…" && rig.views[1] === player.view)
    // Before the session has a name, ours wait.
    player.heard(.candidate(["candidate": "a"]))
    player.heard(.offer("mine"))
    #expect(await rig.until { rig.line.sent == ["offer mine"] })
    rig.line.say(["type": "session", "session_id": "s1"])
    #expect(await rig.until { rig.line.sent == ["offer mine", "s1 a"] })
    player.heard(.candidate(["candidate": "b"]))
    rig.line.say(["type": "answer", "answer": "theirs"])
    rig.line.say(["type": "candidate", "candidate": ["candidate": "c"]])
    #expect(await rig.until { player.took == ["start", "answer theirs", "candidate c"] })
    #expect(await rig.until { rig.line.sent.last == "s1 b" })
    player.heard(.shape(0.75))
    player.heard(.playing)
    #expect(await end == .live)
    #expect(rig.cards[1]?.camera == .init(.live, shape: 0.75) && rig.cards[1]?.stay == .untilClosed)
    // The model hears that it is there, not what is on it.
    #expect(rig.cards[1]?.summary == "a camera's live picture, which only the user can see")

    // Asked for again, it is the same card.
    #expect(await rig.cameras.show(door) == .live && rig.players.count == 1 && rig.next == 1)
    #expect(rig.cameras.hide(["garden"], room: nil) == 0 && rig.cameras.hide([], room: "Hall") == 0)
    // By what the owner calls it, whatever became of the home since.
    #expect(rig.cameras.hide(["the front door camera"], room: "all") == 1)
    #expect(player.isClosed && rig.views[1] == nil)
    #expect(await rig.until { rig.line.hungUp == [1] })
  }

  @Test func oneThatEndsCanBeShownAgain() async throws {
    let rig = Rig(FakeLine())
    #expect(await rig.play(door) == .live)
    rig.line.say(["type": "error", "message": "Live View connection closed"])
    #expect(await rig.until { rig.words == "The picture stopped." })
    let first = try #require(rig.players.first)
    #expect(first.isClosed && rig.cards[1]?.buttons.map(\.action) == [.camera])
    // What the old one still says is nothing to the new.
    rig.cameras.again(1)
    #expect(await rig.until { rig.players.count == 2 })
    first.heard(.playing)
    first.heard(.ended)
    #expect(rig.words == "Asking the camera for its picture…")
    #expect(await rig.play(door, isAsked: true) == .live && rig.players.count == 2)

    rig.cameras.endAll("It ended when the screen went off.")
    #expect(rig.words == "It ended when the screen went off." && rig.players.allSatisfy(\.isClosed))
    #expect(await rig.until { rig.line.hungUp == [1, 2] })
    // Left out meanwhile, the button brings nothing.
    rig.isAllowed = false
    rig.cameras.again(1)
    #expect(await rig.until { rig.words == "It’s left out in Connectors." } && rig.players.count == 2)
  }

  @Test func nobodyThereAndLeftOutEndIt() async throws {
    let rig = Rig(FakeLine())
    rig.isAway = true
    #expect(await rig.cameras.show(door) == .failed("The screen is locked or off.") && rig.players.isEmpty)
    rig.isAway = false
    #expect(await rig.play(door) == .live)
    // Left out while it shows.
    rig.isAllowed = false
    #expect(await rig.until { rig.words == "It’s left out in Connectors." && rig.players[0].isClosed })
    #expect(await rig.until { rig.line.hungUp == [1] })
  }

  @Test func whyThereIsNoneIsSaid() async throws {
    let rig = Rig(FakeLine())
    async let end = rig.cameras.show(door, patience: .seconds(5))
    #expect(await rig.until { rig.players.count == 1 })
    rig.players[0].heard(.offer("mine"))
    #expect(await rig.until { rig.line.sent.count == 1 })
    rig.line.say(["type": "error", "message": "it is <asleep>"])
    #expect(await end == .failed("The camera said: it is asleep"))
    let broken = Rig(FakeLine())
    #expect(await broken.play(door) == .live)
    broken.line.breaks()
    #expect(await broken.until { broken.words == "The line to Home Assistant broke." })
  }

  @Test func oneWithoutALivePictureShowsStills() async throws {
    let image = NSImage(size: CGSize(width: 40, height: 30), flipped: false) { box in
      NSColor.red.setFill()
      box.fill()
      return true
    }
    let data = try #require(image.tiffRepresentation)
    let rig = Rig(FakeLine(live: false, picture: data))
    #expect(await rig.cameras.show(door) == .still)
    #expect(rig.cards[1]?.camera?.state == .still(data) && rig.cards[1]?.source == "Still pictures, not live")
    let none = Rig(FakeLine(live: false))
    #expect(await none.cameras.show(door) == .failed("The camera gave no picture."))
    let odd = Rig(FakeLine(live: false, picture: Data("no picture".utf8)))
    #expect(await odd.cameras.show(door) == .failed("The camera gave no picture."))
  }

  /// The real player, against another WebKit view that plays the camera.
  @Test func thePlayerPlays() async throws {
    let window = NSWindow(
      contentRect: CGRect(x: -3000, y: -3000, width: 500, height: 800), styleMask: .borderless, backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    let camera = WKWebView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
    window.contentView?.addSubview(camera)
    window.orderFrontRegardless()
    defer { window.close() }
    camera.loadHTMLString(Self.cameraPage, baseURL: nil)
    var isReady = false
    // On a busy Mac WebKit alone can take some seconds to start.
    for _ in 0..<750 where !isReady {
      isReady = (try? await camera.evaluateJavaScript("typeof offered") as? String) == "function"
      try await Task.sleep(for: .milliseconds(20))
    }
    try #require(isReady)
    var events: [CameraEvent] = []
    let player = CameraPlayer { events.append($0) }
    window.contentView?.addSubview(player.view)
    player.start(["configuration": [:]])
    func first<Found>(_ find: (CameraEvent) -> Found?) async -> Found? {
      for _ in 0..<1500 {
        if let found = events.lazy.compactMap(find).first { return found }
        try? await Task.sleep(for: .milliseconds(10))
      }
      return nil
    }
    let offer = try #require(await first { if case .offer(let sdp) = $0 { sdp } else { nil } })
    // Sound and picture are both asked for, and only to be received.
    #expect(offer.contains("m=audio") && offer.contains("m=video") && !offer.contains("a=sendrecv"))
    let answer = try await camera.callAsyncJavaScript(
      "return await offered(sdp)", arguments: ["sdp": offer], in: nil, contentWorld: .page)
    player.answer(try #require(answer as? String))
    #expect(await first { $0 == .playing ? true : nil } == true, "\(events)")
    #expect(await first { if case .shape(let shape) = $0 { shape } else { nil } } == 0.5)
    // The line stays up and nothing more comes: it doesn't pass for live.
    _ = try await camera.evaluateJavaScript(
      "line.getSenders().find((one) => one.track?.kind === 'video').replaceTrack(null); 1")
    #expect(await first { $0 == .ended ? true : nil } == true)
    // The page is all there is: it goes nowhere.
    let web = try #require(player.view as? WKWebView)
    _ = try? await web.evaluateJavaScript("location.href = 'https://example.com/'")
    try await Task.sleep(for: .milliseconds(200))
    #expect(web.url?.absoluteString == "about:blank")
    player.close()
    #expect(web.superview == nil)
  }

  private static let cameraPage = """
    <canvas width="120" height="240"></canvas><script>
    const canvas = document.querySelector("canvas"), pen = canvas.getContext("2d");
    let count = 0;
    setInterval(() => { pen.fillStyle = `hsl(${count++ * 9},90%,50%)`; pen.fillRect(0, 0, 120, 240); }, 40);
    async function offered(sdp) {
      const line = window.line = new RTCPeerConnection();
      await line.setRemoteDescription({type: "offer", sdp});
      const stream = canvas.captureStream(25);
      line.addTrack(stream.getVideoTracks()[0], stream);
      await line.setLocalDescription(await line.createAnswer());
      if (line.iceGatheringState !== "complete") {
        await Promise.race([new Promise((go) => line.onicegatheringstatechange = () =>
          line.iceGatheringState === "complete" && go()), new Promise((go) => setTimeout(go, 2000))]);
      }
      return line.localDescription.sdp;
    }
    </script>
    """
}
