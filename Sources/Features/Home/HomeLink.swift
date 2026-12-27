import Brain
import Foundation
import Synchronization
import os

/// The wire to Home Assistant, so that the tests can give their own.
nonisolated protocol HomeWire: Sendable {
  /// Sent in the order given.
  func send(_ text: String)
  /// The next message. Throws once the wire is cut.
  func next() async throws -> String
  func cut()
}

nonisolated final class HomeSocket: HomeWire {
  private let session: URLSession
  private let task: URLSessionWebSocketTask

  init?(_ url: URL) {
    guard var parts = URLComponents(url: url.appending(path: "api/websocket"), resolvingAgainstBaseURL: false) else {
      return nil
    }
    parts.scheme = parts.scheme == "https" ? "wss" : "ws"
    guard let address = parts.url else { return nil }
    session = URLSession(configuration: .ephemeral, delegate: NoDetours(), delegateQueue: nil)
    var request = URLRequest(url: address)
    request.timeoutInterval = 15
    task = session.webSocketTask(with: request)
    // A large home's first message is long.
    task.maximumMessageSize = 32 * 1024 * 1024
    task.resume()
  }

  func send(_ text: String) { task.send(.string(text)) { _ in } }

  func next() async throws -> String {
    switch try await task.receive() {
    case .string(let text): text
    case .data(let data): String(decoding: data, as: UTF8.self)
    @unknown default: ""
    }
  }

  func cut() {
    task.cancel(with: .goingAway, reason: nil)
    session.invalidateAndCancel()
  }
}

/// What Sosia asks Home Assistant to do. Only Sosia's own code makes one, from a short list (`HomeOrder`).
nonisolated struct HomeCall: Equatable, Sendable {
  var domain: String
  var service: String
  var ids: [String] = []
  var data: [String: JSONValue] = [:]
  var wantsAnswer = false
}

/// The open line to the owner's Home Assistant (plan 82): the home as it is now, kept so by what Home Assistant tells, and
/// orders sent the same way. It opens again by itself after a break. What it says is never logged.
actor HomeLink {
  enum Status: Equatable, Sendable {
    case off, opening
    case on(version: String)
    /// Why, in words, and that Sosia keeps trying.
    case lost(String)
    /// Another network than the owner's: nothing is sent.
    case elsewhere
    case signedOut
  }

  nonisolated enum Failure: Error, Equatable {
    case away(String)
    /// Home Assistant's own words: data.
    case refused(String)
    /// It may have been done all the same.
    case silent
  }

  typealias Open = @Sendable (URL) -> (any HomeWire)?
  typealias Renew = @Sendable (HomeAccount) async throws -> String

  private static let log = Logger(subsystem: "app.sosia", category: "home")
  /// A home turned off for the day is asked once a quarter of an hour: macOS logs some twenty lines for each try.
  private static let waits: [Double] = [1, 3, 10, 30, 60, 300, 900]
  /// Seconds until the next try, after `tries` in a row. Elsewhere nothing is sent, so coming home is noticed in a minute.
  static func wait(after tries: Int, isElsewhere: Bool) -> Double {
    min(waits[min(tries, waits.count - 1)], isElsewhere ? 60 : .infinity)
  }
  static let pulse: Duration = .seconds(30)
  static let answerLimit: Duration = .seconds(10)

  private let open: Open
  private let renew: Renew
  private let isHere: @Sendable (HomeAccount) -> Bool
  private var account: HomeAccount?
  private var loop: Task<Void, Never>?
  private var wire: (any HomeWire)?
  private var nap: Task<Void, Never>?
  private var last = 0
  private var waiting: [Int: CheckedContinuation<JSONValue, any Error>] = [:]
  private var feed: Int?
  /// The live pictures being set up or shown, by the number of their request.
  private var pictures: [Int: AsyncStream<JSONValue>.Continuation] = [:]
  /// The first message of a feed has everything.
  private var isFirst = false
  private var lists: Task<Void, Never>?
  private var isArranging = false

  /// Read by the tools at once, without waiting for the line.
  private nonisolated let shared = Mutex((home: HomeState(), status: Status.off))
  private nonisolated let changes = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

  init(
    open: @escaping Open = { HomeSocket($0) },
    renew: @escaping Renew = { account in
      guard let key = HomeAccount.key.read() else { throw HomeSignIn.Failure.signedOut }
      return try await HomeSignIn.renew(account, with: key)
    }, isHere: @escaping @Sendable (HomeAccount) -> Bool = { $0.isHere() }
  ) { (self.open, self.renew, self.isHere) = (open, renew, isHere) }

  nonisolated var home: HomeState { shared.withLock { $0.home } }
  nonisolated var status: Status { shared.withLock { $0.status } }

  /// A tick whenever something in the home or the line changes. Several close together may come as one.
  nonisolated func ticks() -> AsyncStream<Void> {
    let id = UUID()
    let (stream, sink) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    changes.withLock { $0[id] = sink }
    sink.onTermination = { [weak self] _ in self?.changes.withLock { _ = $0.removeValue(forKey: id) } }
    return stream
  }

  private nonisolated func tick() { changes.withLock { all in all.values.forEach { $0.yield() } } }

  private func now(_ status: Status) {
    let isNew = shared.withLock { shared in
      defer { shared.status = status }
      return shared.status != status
    }
    if isNew { tick() }
  }

  // MARK: Opening it

  /// Uses this account from now on; nil closes the line.
  func use(_ new: HomeAccount?) {
    guard new != account || (new != nil && status == .signedOut) else { return }
    account = new
    loop?.cancel()
    loop = nil
    drop()
    shared.withLock { $0.home = HomeState() }
    guard let new else { return now(.off) }
    now(.opening)
    loop = Task { [weak self] in await self?.keep(new) }
  }

  /// The Mac or Sosia woke, or the owner asked about the home: no waiting.
  func nudge() {
    if case .lost = status { now(.opening) }
    nap?.cancel()
    if wire != nil { Task { await checkPulse() } }
  }

  private func keep(_ account: HomeAccount) async {
    var tries = 0
    while !Task.isCancelled {
      do {
        guard isHere(account) else { throw Away() }
        try await session(account) { tries = 0 }
      } catch is Away {
        now(.elsewhere)
      } catch HomeSignIn.Failure.signedOut {
        guard !Task.isCancelled else { return }
        drop()
        return now(.signedOut)
      } catch {
        guard !Task.isCancelled else { return }
        let why =
          switch error {
          case HomeSignIn.Failure.failed(let why), Failure.away(let why): why
          default: "it doesn't answer"
          }
        // Once for each break, and never the address or what was said.
        if case .lost = status {} else { Self.log.info("the line to the home is down") }
        now(.lost(why))
      }
      drop()
      let wait = Self.wait(after: tries, isElsewhere: status == .elsewhere)
      tries += 1
      let nap = Task { _ = try? await Task.sleep(for: .seconds(wait)) }
      self.nap = nap
      await withTaskCancellationHandler {
        await nap.value
      } onCancel: {
        nap.cancel()
      }
    }
  }

  private struct Away: Error {}

  /// One stretch of the line being open. Ends by throwing.
  private func session(_ account: HomeAccount, isOpen: () -> Void) async throws {
    let key = try await renew(account)
    guard !Task.isCancelled else { return }
    guard let wire = open(account.url) else { throw Failure.away("that address can't be used") }
    drop()
    (self.wire, last, feed) = (wire, 0, nil)
    // Nothing that hangs may hold the line for ever.
    let clock = Task {
      try await Task.sleep(for: .seconds(20))
      wire.cut()
    }
    defer { clock.cancel() }
    var version = ""
    hello: while true {
      guard let said = JSONValue.parse(try await wire.next()) else { continue }
      switch said["type"]?.string {
      case "auth_required": wire.send(["type": "auth", "access_token": .string(key)] as JSONValue)
      case "auth_ok":
        version = HomeThing.plain(said["ha_version"]?.string ?? "")
        break hello
      case "auth_invalid": throw HomeSignIn.Failure.signedOut
      default: continue
      }
    }
    let ready = Task { try await prepare(version) }
    let pulse = Task {
      while !Task.isCancelled {
        try await Task.sleep(for: Self.pulse)
        await checkPulse()
      }
    }
    defer {
      ready.cancel()
      pulse.cancel()
    }
    let steady = Task {
      do { try await ready.value } catch { return wire.cut() }
      clock.cancel()
    }
    defer { steady.cancel() }
    while !Task.isCancelled {
      let text = try await wire.next()
      heard(text)
      if case .on = status { isOpen() }
    }
  }

  /// Asks for the lists and for every change from now on.
  private func prepare(_ version: String) async throws {
    let config = try await ask(["type": "get_config"])
    let degrees = config["unit_system"]?["temperature"]?.string.map(HomeThing.plain) ?? "°C"
    shared.withLock { $0.home.degrees = degrees }
    try await arrange()
    // The number of this request marks its messages.
    let kinds = JSONValue.array(HomeThing.domains.map { .string($0) })
    _ = try await ask(["type": "subscribe_entities", "include": ["domains": kinds]], isFeed: true)
    for name in ["entity_registry_updated", "device_registry_updated", "area_registry_updated"] {
      _ = try? await ask(["type": "subscribe_events", "event_type": .string(name)])
    }
    now(.on(version: version))
  }

  private func arrange() async throws {
    async let things = ask(["type": "config/entity_registry/list_for_display"])
    async let devices = ask(["type": "config/device_registry/list"])
    async let areas = ask(["type": "config/area_registry/list"])
    // Older ones have no floors.
    async let floors = try? ask(["type": "config/floor_registry/list"])
    let all = (try await things, try await devices, try await areas, await floors ?? [])
    shared.withLock { $0.home.arrange(things: all.0, devices: all.1, areas: all.2, floors: all.3) }
    tick()
  }

  /// Something was added, renamed or moved: the lists are read again, once for many.
  private func arrangeSoon() {
    guard lists == nil else { return }
    lists = Task {
      try? await Task.sleep(for: .seconds(2))
      lists = nil
      guard !Task.isCancelled else { return }
      try? await arrange()
    }
  }

  private func drop() {
    wire?.cut()
    (wire, feed) = (nil, nil)
    lists?.cancel()
    lists = nil
    let all = waiting.values
    waiting = [:]
    for one in all { one.resume(throwing: Failure.silent) }
    pictures.values.forEach { $0.finish() }
    pictures = [:]
  }

  // MARK: Talking

  private func heard(_ text: String) {
    guard let said = JSONValue.parse(text) else { return }
    // Home Assistant may send several at once.
    for one in said.array ?? [said] {
      guard let id = one["id"]?.whole else { continue }
      switch one["type"]?.string {
      case "event" where id == feed:
        guard let event = one["event"] else { continue }
        shared.withLock { $0.home.take(event, isFirst: isFirst) }
        isFirst = false
        tick()
      case "event" where pictures[id] != nil: if let event = one["event"] { pictures[id]?.yield(event) }
      // One that was just hung up may still say something.
      case "event" where one["event"]?["event_type"] == nil: continue
      case "event": arrangeSoon()
      case "pong": waiting.removeValue(forKey: id)?.resume(returning: [:])
      case "result":
        guard let waiter = waiting.removeValue(forKey: id) else { continue }
        if one["success"]?.bool == true {
          waiter.resume(returning: one["result"] ?? [:])
        } else {
          waiter.resume(throwing: Failure.refused(HomeThing.plain(one["error"]?["message"]?.string ?? "it said no")))
        }
      default: continue
      }
    }
  }

  private func ask(
    _ message: [String: JSONValue], isFeed: Bool = false, began: (Int) -> Void = { _ in }
  ) async throws -> JSONValue {
    guard let wire else { throw Failure.away("Home Assistant isn't connected") }
    last += 1
    let id = last
    // Before it is sent: its first message may come at once.
    if isFeed { (feed, isFirst) = (id, true) }
    began(id)
    let clock = Task {
      try await Task.sleep(for: Self.answerLimit)
      waiting.removeValue(forKey: id)?.resume(throwing: Failure.silent)
    }
    defer { clock.cancel() }
    return try await withCheckedThrowingContinuation { continuation in
      waiting[id] = continuation
      wire.send(.object(message.merging(["id": .number(Double(id))]) { $1 }))
    }
  }

  private func checkPulse() async {
    guard let wire else { return }
    do { _ = try await ask(["type": "ping"]) } catch { wire.cut() }
  }

  private func isConnected() throws {
    guard case .on = status else { throw Failure.away("Home Assistant isn't connected") }
  }

  /// Does one thing, and gives what Home Assistant answered.
  func call(_ call: HomeCall) async throws -> JSONValue {
    try isConnected()
    var message: [String: JSONValue] = [
      "type": "call_service", "domain": .string(call.domain), "service": .string(call.service),
      "service_data": .object(call.data), "return_response": .bool(call.wantsAnswer),
    ]
    if !call.ids.isEmpty { message["target"] = ["entity_id": .array(call.ids.map { .string($0) })] }
    return try await ask(message)["response"] ?? [:]
  }
}

/// What a camera's card needs of the home (plan 84), so that the tests can give their own.
nonisolated protocol CameraLine: Sendable {
  /// Whether its picture can be live.
  func isLive(_ camera: String) async throws -> Bool
  /// How the player finds the camera: for the player alone.
  func setup(for camera: String) async throws -> JSONValue
  /// Asks for the live picture. What comes back is for the player; it ends when the line or the picture does.
  func offer(_ offer: String, to camera: String) async throws -> (number: Int, answers: AsyncStream<JSONValue>)
  func candidate(_ candidate: JSONValue, to camera: String, session: String) async throws
  func hangUp(_ number: Int) async
  func still(of camera: String) async throws -> Data
}

extension HomeLink: CameraLine {
  private static let stillLimit = 20 * 1024 * 1024

  private func camera(_ what: String, _ camera: String, _ more: [String: JSONValue] = [:]) async throws -> JSONValue {
    try isConnected()
    return try await ask(["type": .string("camera/" + what), "entity_id": .string(camera)].merging(more) { $1 })
  }

  func isLive(_ camera: String) async throws -> Bool {
    try await self.camera("capabilities", camera)["frontend_stream_types"]?.array?.contains("web_rtc") == true
  }

  func setup(for camera: String) async throws -> JSONValue {
    try await self.camera("webrtc/get_client_config", camera)
  }

  func offer(_ offer: String, to camera: String) async throws -> (number: Int, answers: AsyncStream<JSONValue>) {
    try isConnected()
    let (answers, sink) = AsyncStream<JSONValue>.makeStream()
    var number = 0
    do {
      _ = try await ask(
        ["type": "camera/webrtc/offer", "entity_id": .string(camera), "offer": .string(offer)],
        began: {
          number = $0
          pictures[$0] = sink
        })
    } catch {
      hangUp(number)
      throw error
    }
    return (number, answers)
  }

  func candidate(_ candidate: JSONValue, to camera: String, session: String) async throws {
    _ = try await self.camera(
      "webrtc/candidate", camera, ["session_id": .string(session), "candidate": candidate])
  }

  /// Home Assistant then ends the camera's side too.
  func hangUp(_ number: Int) {
    guard let sink = pictures.removeValue(forKey: number) else { return }
    sink.finish()
    Task { try? await ask(["type": "unsubscribe_events", "subscription": .number(Double(number))]) }
  }

  func still(of camera: String) async throws -> Data {
    guard case .on = status, let account, isHere(account), let mark = home.things[camera]?.facts["access_token"]?.string
    else { throw Failure.away("Home Assistant isn't connected") }
    let url = account.url.appending(path: "api/camera_proxy/\(camera)").appending(
      queryItems: [URLQueryItem(name: "token", value: mark)])
    let session = URLSession(configuration: .ephemeral, delegate: NoDetours(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
    guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty, data.count <= Self.stillLimit else {
      throw Failure.away("the camera gave no picture")
    }
    return data
  }
}

nonisolated extension HomeWire {
  func send(_ message: JSONValue) { send(message.line) }
}
