import Brain
import Foundation
import Synchronization
import Testing

@testable import SosiaApp

/// The real sign-in, line and tools against the test home, with pretend devices. Run by `scripts/home-demo.sh test`.
@MainActor
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["SOSIA_HOME_TESTS"] != nil), .serialized, .timeLimit(.minutes(2)))
struct LiveHomeTests {
  private nonisolated static let url = URL(string: "http://127.0.0.1:8124") ?? URL(filePath: "/")

  /// Does what the owner does in the browser.
  private nonisolated static func browse(_ page: URL) async throws {
    let query = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> JSONValue { .string(query.first { $0.name == name }?.value ?? "") }
    func post(_ path: String, _ body: JSONValue) async throws -> JSONValue {
      var request = URLRequest(url: url.appending(path: path))
      request.httpMethod = "POST"
      request.httpBody = Data(body.line.utf8)
      return JSONValue.parse(String(decoding: try await URLSession.shared.data(for: request).0, as: UTF8.self)) ?? nil
    }
    let flow = try await post(
      "auth/login_flow",
      [
        "client_id": value("client_id"), "redirect_uri": value("redirect_uri"), "handler": ["homeassistant", nil],
        "code_challenge": value("code_challenge"), "code_challenge_method": value("code_challenge_method"),
      ])
    let id = try #require(flow["flow_id"]?.string)
    let end = try await post(
      "auth/login_flow/\(id)", ["client_id": value("client_id"), "username": "demo", "password": "demo"])
    let code = try #require(end["result"]?.string)
    var back = URLComponents(string: value("redirect_uri").string ?? "")
    // Another program on this Mac that guesses is not listened to.
    back?.queryItems = [URLQueryItem(name: "code", value: "guess"), URLQueryItem(name: "state", value: "guess")]
    let guess = try await URLSession.shared.data(from: try #require(back?.url))
    #expect((guess.1 as? HTTPURLResponse)?.statusCode == 404)
    back?.queryItems = [
      URLQueryItem(name: "code", value: code), URLQueryItem(name: "state", value: value("state").string),
    ]
    let page = try await URLSession.shared.data(from: try #require(back?.url))
    #expect(String(decoding: page.0, as: UTF8.self).contains("Sosia is signed in"))
  }

  private static func until(_ limit: Duration = .seconds(10), _ isSo: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + limit
    while !isSo(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
    return isSo()
  }

  @Test func theWholeWay() async throws {
    let (account, key) = try await HomeSignIn.signIn(to: Self.url) { page in
      Task { do { try await Self.browse(page) } catch { Issue.record("the browser's part failed: \(error)") } }
    }
    let link = HomeLink(renew: { try await HomeSignIn.renew($0, with: key) })
    await link.use(account)
    #expect(await Self.until { link.status == .on(version: "2026.12.2") && link.home.things.count > 60 })

    var doors = Doors()
    (doors.home.isOn, doors.home.account) = (true, account)
    let file = FileManager.default.temporaryDirectory.appending(path: "orders-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let book = OrderBook(file: file)
    let desk = HomeDesk(link)
    let rig = HostRig(answer: .confirmed, approvals: .standard, doors: doors, orders: book, home: desk)
    var times: [Int] = []
    func set(_ call: [String: JSONValue]) async -> String {
      let start = ContinuousClock.now
      let said =
        await rig.call(
          "home", .object(call.merging(["action": "set", "because": "user"]) { $1 })
        ).firstText ?? ""
      times.append((ContinuousClock.now - start).wholeMilliseconds)
      return said
    }
    let asked = { rig.asked.list.withLock { $0.count } }

    // Lamps: brightness, colour, warmth, by a little, off.
    #expect(await set(["names": ["Kitchen Lights"], "to": "on", "warmth": 2700, "percent": 80]).hasPrefix("done"))
    #expect(await set(["names": ["Kitchen Lights"], "percent": 30]).contains("Kitchen Lights: on, 30%"))
    #expect(await set(["names": ["Kitchen Lights"], "by": 20]).contains("Kitchen Lights: on, 50%"))
    #expect(await set(["names": ["Kitchen Lights"], "colour": "blue"]).contains("hue 240°"))
    #expect(await set(["names": ["Kitchen Lights"], "warmth": 4000]).contains("K"))
    #expect(await set(["room": "all", "kinds": ["light"], "to": "off"]).hasPrefix("done"))
    #expect(asked() == 0)
    // One job: each lamp goes back to how it was before all of it.
    let back = await rig.call("undo", ["because": "user"]).firstText ?? ""
    #expect(back.contains("put back") && !back.contains("Not put back"), "\(back)")
    #expect(link.home.things["light.kitchen_lights"]?.state == "on")
    // Muted and let speak again, and a colour alone.
    #expect(await set(["names": ["Kitchen Lights"], "colour": "red"]).hasPrefix("done"))
    #expect(await set(["names": ["Walkman"], "to": "mute"]).contains("muted"))
    let quiet = await rig.call("undo", ["because": "user"]).firstText ?? ""
    #expect(
      quiet.contains("Walkman") && quiet.contains("Kitchen Lights") && !quiet.contains("Not put back"), "\(quiet)")
    #expect(link.home.things["media_player.walkman"]?.facts["is_volume_muted"]?.bool == false)

    // The rest goes, or asks.
    let before = asked()
    #expect(await set(["names": ["Bedroom Curtains"], "percent": 40]).hasPrefix("done"))
    #expect(await set(["names": ["HeatPump"], "temperature": 21]).contains("set to 21 °C"))
    #expect(await set(["names": ["Ceiling Fan"], "to": "on"]).hasPrefix("done"))
    #expect(await set(["names": ["Walkman"], "percent": 20]).contains("volume 20%"))
    #expect(await set(["names": ["Walkman"], "to": "pause"]).contains("paused"))
    #expect(await set(["names": ["Walkman"], "to": "play"]).contains("playing"))
    #expect(await set(["names": ["Demo vacuum 0 ground floor"], "to": "on"]).contains("cleaning"))
    #expect(asked() == before)
    #expect(await set(["names": ["Front Door"], "to": "unlock"]).contains("Front Door: unlocked"))
    #expect(await set(["names": ["Garage Door"], "to": "open"]).contains("Garage Door: open"))
    #expect(await set(["names": ["Decorative Lights"], "to": "off"]).contains("off"))
    #expect(asked() == before + 3)
    #expect(await set(["names": ["Security"], "to": "off"]).hasPrefix("refused"))
    #expect(await set(["names": ["Search"], "music": "anything"]).hasPrefix("unavailable"))
    print("home: an order took \(times.sorted()[times.count / 2]) ms in the middle, \(times.max() ?? 0) ms at most")

    // Tell me when: somebody else locks it, and Sosia hears.
    let told = Mutex<[String]>([])
    let watch = HomeWatch(desk, book)
    watch.start { news in told.withLock { $0.append(news.order.say) } }
    let kept = await rig.call(
      "when",
      ["action": "add", "say": "It is locked", "device": "Kitchen Door", "becomes": "locked", "because": "user"])
    #expect(kept.firstText?.hasPrefix("kept") == true)
    let start = ContinuousClock.now
    _ = try await link.call(HomeCall(domain: "lock", service: "lock", ids: ["lock.kitchen_door"]))
    #expect(await Self.until(.seconds(5)) { told.withLock { $0 } == ["It is locked"] })
    print("home: told \((ContinuousClock.now - start).wholeMilliseconds) ms after it was asked to lock")
    #expect(book.written.isEmpty)
    watch.stop()

    // As it was found, for the next run.
    for (service, id) in [("unlock", "lock.kitchen_door"), ("lock", "lock.front_door")] {
      _ = try? await link.call(HomeCall(domain: "lock", service: service, ids: [id]))
    }
    _ = await set(["names": ["Garage Door"], "to": "close"])

    // Signed out, the key opens nothing.
    await link.use(nil)
    await HomeSignIn.signOut(account, with: key)
    await #expect(throws: HomeSignIn.Failure.signedOut) { try await HomeSignIn.renew(account, with: key) }
  }
}
