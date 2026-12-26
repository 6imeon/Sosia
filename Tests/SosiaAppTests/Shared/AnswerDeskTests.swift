import Foundation
import Testing

@testable import Overlay
@testable import SosiaApp

/// The page the browser ends on after a sign-in, asked for as a browser does.
struct AnswerDeskTests {
  @Test func theBrowserGetsThePageAndSosiaTheCode() async throws {
    let desk = try AnswerDesk(for: "A <b> service")
    defer { desk.close() }
    let port = try await desk.port()
    async let code = desk.code(for: "mark", within: .seconds(20))
    // Something else comes by first: it gets nothing, and Sosia waits on. So does an answer before Sosia is ready.
    var (status, page) = (404, Data())
    for _ in 0..<50 where status == 404 {
      (status, page) = try await BrowserSignIn.get(
        try #require(URL(string: "http://127.0.0.1:\(port)/callback?code=42&state=mark")))
    }
    #expect(try await code == "42" && status == 200)
    let words = String(decoding: page, as: UTF8.self)
    #expect(words.contains("Sosia is connected to A &lt;b> service") && !words.contains("<b> service"))
  }

  /// The real orb, in the owner's colour, inside the page: nothing is fetched for it.
  @MainActor @Test func theOrbIsOnThePage() async throws {
    let overlay = Overlay()
    overlay.setOrbColour(.violet)
    let orb = try #require(await overlay.orbPicture(pixels: 380))
    #expect(orb.count < 400_000)
    AnswerDesk.orb.withLock { $0 = orb }
    defer { AnswerDesk.orb.withLock { $0 = nil } }
    let page = AnswerDesk.page("Sosia is connected to Notion", "You can close this page and go back to Sosia.")
    #expect(page.contains("src='data:image/png;base64,\(orb.base64EncodedString())'"))
    if let folder = ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] {
      try page.write(toFile: folder + "/signed-in.html", atomically: true, encoding: .utf8)
    }
  }
}
