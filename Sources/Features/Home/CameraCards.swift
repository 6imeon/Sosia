import AppKit
import Brain
import WidgetFacts
import os

/// What became of asking for a camera's picture.
nonisolated enum CameraEnd: Equatable, Sendable {
  case live, still
  /// Not there yet: its card says so, and what comes of it.
  case coming
  /// Why not, in words.
  case failed(String)
  /// The owner stopped or closed it.
  case gone
}

/// The cameras on cards (plan 84). The pictures are for the owner alone: they aren't kept, logged or given to the model.
final class CameraCards {
  struct Screen {
    var start: () -> Int
    /// False when the card has gone.
    var show: (Int, WidgetCard) -> Bool
    var close: (Int) -> Void
    var player: (Int, NSView?) -> Void
  }

  private struct Card {
    var thing: HomeThing
    var camera: String { thing.id }
    var shape = 16.0 / 9
    /// Never `gone`: then the card isn't here.
    var end = CameraEnd.coming
    var player: (any CameraPlaying)?
    /// The number of the request that keeps the live picture up.
    var request: Int?
    var session: String?
    /// Our candidates from before the session had a name.
    var early: [JSONValue] = []
    var work: Task<Void, Never>?
    var clock: Task<Void, Never>?
    /// Which try this is: what an older one still says is not listened to.
    var turn = 0
  }

  /// A camera on a battery wakes first.
  static let liveLimit: Duration = .seconds(30)
  static let stillEvery: Duration = .seconds(2)
  /// The owner may have walked off, and nothing else ends it on a Mac whose screen never sleeps.
  static let longest: Duration = .seconds(600)
  private static let log = Logger(subsystem: "app.sosia", category: "home")

  private let screen: Screen
  private let line: any CameraLine
  private let makePlayer: (@escaping (CameraEvent) -> Void) -> any CameraPlaying
  /// Whether the owner still lets Sosia look at it.
  private let isAllowed: (String) -> Bool
  /// Whether the screen is locked or off.
  private let isAway: () -> Bool
  private var cards: [Int: Card] = [:]
  private var watching: [Task<Void, Never>] = []

  init(
    screen: Screen, line: any CameraLine, isAllowed: @escaping (String) -> Bool,
    isAway: @escaping () -> Bool = { false },
    makePlayer: @escaping (@escaping (CameraEvent) -> Void) -> any CameraPlaying = { CameraPlayer($0) }
  ) {
    (self.screen, self.line, self.isAllowed, self.isAway, self.makePlayer) = (
      screen, line, isAllowed, isAway, makePlayer
    )
  }

  /// Locked, or no light on the screen.
  static func isScreenAway() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool == true || CGDisplayIsAsleep(CGMainDisplayID()) != 0
  }

  /// Nobody is looking once the screen locks or sleeps, and a camera on a battery would go on.
  func endWhenAway() {
    let away: [(NotificationCenter, Notification.Name)] = [
      (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")),
      (NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidSleepNotification),
      (NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification),
    ]
    watching = away.map { center, name in
      Task { [weak self] in
        for await _ in center.notifications(named: name).map({ _ in () }) {
          self?.endAll("It ended when the screen went off.")
        }
      }
    }
  }

  // MARK: The owner's asking

  /// Shows it on a card, and waits `patience` for the picture.
  func show(_ camera: HomeThing, patience: Duration = .seconds(6)) async -> CameraEnd {
    let id: Int
    if let old = cards.first(where: { $0.value.camera == camera.id }) {
      id = old.key
      if old.value.end == .live || old.value.end == .still { return old.value.end }
      if old.value.end != .coming { begin(id) }
    } else {
      id = screen.start()
      cards[id] = Card(thing: camera)
      begin(id)
    }
    let end = ContinuousClock.now + patience
    while cards[id]?.end == .coming, ContinuousClock.now < end, !Task.isCancelled {
      try? await Task.sleep(for: .milliseconds(50))
    }
    return cards[id]?.end ?? .gone
  }

  /// Takes away those showing that the names fit, or are in the room; with neither, all. Returns how many went.
  func hide(_ names: [String], room: String?) -> Int {
    let going = cards.filter { _, card in
      (names.isEmpty || names.contains { HomeThing.isCamera(card.thing, called: $0) })
        && (room.map { HomeOrder.isEverywhere($0) || HomeOrder.isIn(card.thing, $0) } ?? true)
    }.keys
    going.forEach(screen.close)
    return going.count
  }

  /// The owner's click on "Show again".
  func again(_ id: Int) { if let card = cards[id], case .failed = card.end { begin(id) } }

  /// The card has gone.
  func closed(_ id: Int) {
    stop(id)
    cards[id] = nil
  }

  func endAll(_ why: String) {
    for (id, card) in cards where card.end == .live || card.end == .coming || card.end == .still { fail(id, why) }
  }

  // MARK: One picture

  private func begin(_ id: Int) {
    stop(id)
    // A lock or a sleep that came before is not told of again.
    if isAway() { return fail(id, "The screen is locked or off.") }
    if let camera = cards[id]?.camera, !isAllowed(camera) { return fail(id, "It’s left out in Connectors.") }
    guard var card = cards[id] else { return }
    card.turn += 1
    card.end = .coming
    let (turn, camera) = (card.turn, card.camera)
    card.clock = Task { [weak self] in await self?.watch(id, camera) }
    card.work = Task { [weak self, line] in
      do {
        if try await line.isLive(camera) {
          let setup = try await line.setup(for: camera)
          guard !Task.isCancelled else { return }
          self?.play(id, turn, setup)
        } else {
          try await self?.stills(id, turn, camera)
        }
      } catch {
        guard !Task.isCancelled else { return }
        self?.fail(id, Self.words(error))
      }
    }
    cards[id] = card
    draw(id)
  }

  /// Ends what the owner no longer wants, or isn't there to see.
  private func watch(_ id: Int, _ camera: String) async {
    let start = ContinuousClock.now
    while !Task.isCancelled, let card = cards[id] {
      let time = ContinuousClock.now - start
      if !isAllowed(camera) { return fail(id, "It’s left out in Connectors.") }
      if card.end == .coming, time > Self.liveLimit { return fail(id, "No picture came.") }
      if time > Self.longest { return fail(id, "It ended after ten minutes.") }
      try? await Task.sleep(for: .seconds(1))
    }
  }

  /// Is this still the try that `turn` was?
  private func isNow(_ id: Int, _ turn: Int) -> Bool { cards[id]?.turn == turn }

  private func play(_ id: Int, _ turn: Int, _ setup: JSONValue) {
    guard isNow(id, turn) else { return }
    let player = makePlayer { [weak self] event in self?.heard(id, turn, event) }
    cards[id]?.player = player
    screen.player(id, player.view)
    player.start(setup)
  }

  private func heard(_ id: Int, _ turn: Int, _ event: CameraEvent) {
    guard isNow(id, turn), let card = cards[id] else { return }
    switch event {
    case .offer(let sdp): cards[id]?.work = Task { [weak self] in await self?.ask(id, turn, card.camera, sdp) }
    case .candidate(let one):
      if let session = card.session { send([one], card.camera, session) } else { cards[id]?.early.append(one) }
    case .shape(let shape):
      cards[id]?.shape = shape
      draw(id)
    case .playing:
      guard card.end == .coming else { return }
      cards[id]?.end = .live
      draw(id)
    case .ended: fail(id, card.end == .live ? "The picture stopped." : "The picture couldn’t get through.")
    }
  }

  /// Sends the offer, and hands the player what comes back for as long as the picture is up.
  private func ask(_ id: Int, _ turn: Int, _ camera: String, _ sdp: String) async {
    do {
      let (request, answers) = try await line.offer(sdp, to: camera)
      guard isNow(id, turn), !Task.isCancelled else { return await line.hangUp(request) }
      cards[id]?.request = request
      for await said in answers {
        guard isNow(id, turn), let card = cards[id] else { return }
        switch said["type"]?.string {
        case "session":
          guard let session = said["session_id"]?.string else { continue }
          cards[id]?.session = session
          cards[id]?.early = []
          send(card.early, camera, session)
        case "answer": if let answer = said["answer"]?.string { card.player?.answer(answer) }
        case "candidate": if let one = said["candidate"] { card.player?.candidate(one) }
        case "error":
          let why = said["message"]?.string.map(HomeThing.plain) ?? ""
          return fail(
            id,
            card.end == .live ? "The picture stopped." : why.isEmpty ? "The camera said no." : "The camera said: \(why)"
          )
        default: continue
        }
      }
      if isNow(id, turn), !Task.isCancelled { fail(id, "The line to Home Assistant broke.") }
    } catch {
      if isNow(id, turn), !Task.isCancelled { fail(id, Self.words(error)) }
    }
  }

  private func send(_ candidates: [JSONValue], _ camera: String, _ session: String) {
    guard !candidates.isEmpty else { return }
    // In their order. One that is refused leaves the others.
    Task { [line] in for one in candidates { try? await line.candidate(one, to: camera, session: session) } }
  }

  private func stills(_ id: Int, _ turn: Int, _ camera: String) async throws {
    var missed = 0
    while isNow(id, turn), !Task.isCancelled {
      do {
        let data = try await line.still(of: camera)
        guard isNow(id, turn), !Task.isCancelled else { return }
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else {
          throw HomeLink.Failure.away("the camera gave no picture")
        }
        missed = 0
        cards[id]?.shape = image.size.width / image.size.height
        cards[id]?.end = .still
        draw(id, still: data)
      } catch {
        // One that doesn't come is no news, once there is a picture.
        missed += 1
        if cards[id]?.end != .still || missed > 1 { throw error }
      }
      try await Task.sleep(for: Self.stillEvery)
    }
  }

  private func fail(_ id: Int, _ why: String) {
    guard cards[id] != nil else { return }
    stop(id)
    cards[id]?.end = .failed(why)
    // Never what the camera is called, nor its words.
    Self.log.info("a camera's picture ended")
    draw(id)
  }

  /// Ends the picture, and the camera's side of it.
  private func stop(_ id: Int) {
    guard let card = cards[id] else { return }
    card.work?.cancel()
    card.clock?.cancel()
    card.player?.close()
    if card.player != nil { screen.player(id, nil) }
    if let request = card.request { Task { [line] in await line.hangUp(request) } }
    var rest = card
    rest.turn += 1
    (rest.player, rest.request, rest.session, rest.early) = (nil, nil, nil, [])
    cards[id] = rest
  }

  private func draw(_ id: Int, still: Data? = nil) {
    guard let card = cards[id] else { return }
    let state: WidgetCard.Camera.State
    var new = WidgetCard(card.thing.name)
    new.stay = .untilClosed
    switch card.end {
    case .live:
      state = .live
      new.summary = "a camera's live picture, which only the user can see"
    case .still:
      guard let still else { return }
      state = .still(still)
      new.source = "Still pictures, not live"
      new.summary = "still pictures from a camera, which only the user can see"
    case .coming:
      state = .words("Asking the camera for its picture…")
      new.summary = "a camera's picture, on its way"
    case .failed(let why):
      state = .words(why)
      new.buttons = [.init("Show again", .camera, isMain: true)]
      new.summary = "a camera with no picture: \(why)"
    case .gone: return
    }
    new.spoken = new.summary
    new.blocks = [.camera(.init(state, shape: card.shape))]
    if !screen.show(id, new) { closed(id) }
  }

  private static func words(_ error: any Error) -> String {
    switch error as? HomeLink.Failure {
    case .refused(let why): "Home Assistant said: \(why)"
    case .silent: "Home Assistant didn’t answer."
    case .away(let why): why.prefix(1).uppercased() + why.dropFirst() + "."
    case nil: "No picture came."
    }
  }
}
