import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Testing

@testable import SosiaApp

/// Films nothing: a picture for every tenth of a second, a little greyer each time.
private actor FakeFilm: Filming {
  private(set) var began: [(window: CGWindowID, part: CGRect, perSecond: Int)] = []
  private(set) var isOn = false
  private(set) var isClear: Bool?
  private(set) var asked: [ClosedRange<Double>] = []
  var stands = false

  func stand() { stands = true }

  func film(_ window: CGWindowID, _ part: CGRect, perSecond: Int) -> Bool {
    if !isOn || began.last?.perSecond != perSecond || began.last?.part != part {
      began.append((window, part, perSecond))
    }
    isOn = true
    return true
  }
  func stop() { (isOn, isClear) = (false, nil) }
  func looked(at time: Double, isClear: Bool) { self.isClear = isClear }
  func clip(from: Double, to: Double) -> FilmClip? {
    guard isOn, isClear == true, from < to else { return nil }
    asked.append(from...to)
    return FilmClip(start: from, end: to) { [stands] times in
      (stands ? Array(times.prefix(1)) : times).map {
        .init(image: FakeWindow.picture(($0 * 10).truncatingRemainder(dividingBy: 10) / 10), at: $0)
      }
    }
  }
}

/// What moves is filmed, and a remark has the moments round it (plan 108).
@MainActor
struct ReviewFilmTests {
  private struct Bench {
    let window = FakeWindow()
    let film = FakeFilm()
    let talk: ReviewTalk

    init(moves: Bool = true) async throws {
      talk = ReviewTalk(desk: ReviewDesk(home: window.home), sight: window.sight, film: film)
      try talk.desk.start("Offroad World", app: FakeWindow.app, window: 3)
      if moves, let folder = talk.desk.current?.folder { try talk.desk.update(folder) { $0.moves = true } }
      await talk.reel?.follow()
    }

    func films(_ isOn: Bool = true) async -> Bool {
      for _ in 0..<300 {
        if await film.isOn == isOn, await film.isClear == (isOn ? true : nil) { return true }
        try? await Task.sleep(for: .milliseconds(10))
      }
      return false
    }

    @MainActor func rig() -> HostRig { HostRig(answer: .confirmed, review: talk, frontWindow: { FakeWindow.app }) }
    func files() -> [String] {
      guard let folder = talk.desk.latest?.folder else { return [] }
      return ((try? FileManager.default.contentsOfDirectory(atPath: folder.pictures.path)) ?? []).sorted()
    }
  }

  @Test func aRemarkHasTheMomentsRoundIt() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    #expect(await bench.talk.keep("Its feet slid just then") == .kept)
    let item = try #require(bench.talk.desk.current?.review[1])
    #expect(item.film == "01-strip-1.jpg" && bench.files().contains("01-strip-1.jpg"))
    #expect(item.place.words.contains("“Tide”"), "where in the game, from the title")
    let asked = try #require(await bench.film.asked.first)
    #expect(asked.upperBound - asked.lowerBound >= ReviewReel.back - 0.01)
    let ask = try #require(bench.talk.next())
    #expect(ask.pictures.count == 2)
    #expect(ask.note.contains("picture 1, and its movement in picture 2") && ask.note.contains("moves true"))
  }

  /// Named as a movement its strip stays; as anything else it goes, and is still there to be asked for.
  @Test func onlyAMovementKeepsItsStrip() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    for words in ["Its feet slid", "The shadow under this tree"] { #expect(await bench.talk.keep(words) == .kept) }
    let rig = bench.rig()
    _ = await rig.call("review", ["action": "note", "id": 1, "title": "Feet slide", "moves": true])
    _ = await rig.call("review", ["action": "note", "id": 2, "title": "Shadow too hard"])
    let review = try #require(bench.talk.desk.current?.review)
    #expect(review[1]?.film != nil && review[2]?.film == nil)
    #expect(bench.files().filter { $0.contains("strip") } == ["01-strip-1.jpg"])
    // Named again, it is still about a movement.
    _ = await rig.call("review", ["action": "note", "id": 1, "title": "Feet slide in turns"])
    #expect(bench.talk.desk.current?.review[1]?.film != nil)
    #expect(review.markdown.contains("Movement: ![](pictures/01-strip-1.jpg)"))

    // "No, a bit before that", closer round its feet.
    let earlier = await rig.call(
      "review", ["action": "moment", "id": 1, "from": -6, "to": -4, "x": 0.5, "y": 0.8])
    #expect(!earlier.isError && earlier.content.count == 2)
    #expect(bench.files().filter { $0.contains("strip") } == ["01-strip-2.jpg"])
    let late = await rig.call("review", ["action": "moment", "id": 2, "from": -2, "to": 0])
    #expect(!late.isError && bench.talk.desk.current?.review[2]?.film == "02-strip-1.jpg")
    for bad: JSONValue in [
      ["action": "moment", "id": 1, "from": -40, "to": -30], ["action": "moment", "id": 1, "from": -1, "to": -2],
      ["action": "moment", "id": 1, "from": -2, "to": -1, "x": 0.5],
      ["action": "moment", "id": 9, "from": -2, "to": -1],
    ] { #expect(await rig.call("review", bad).isError) }
  }

  /// Paused, finished or closed: the film and every packed moment go. The strips on the list stay.
  @Test(arguments: ["pause", "finish", "stop"]) func afterItNothingIsHeld(_ how: String) async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    #expect(await bench.talk.keep("Its feet slid") == .kept)
    let sign = { () async in
      // What `ReviewSign` does at each change.
      await bench.talk.reel?.follow()
      if bench.talk.desk.current == nil { bench.talk.ended() } else { bench.talk.paused() }
    }
    switch how {
    case "pause": try bench.talk.desk.pause(true)
    case "finish": bench.talk.desk.finish()
    default: bench.talk.desk.close()
    }
    await sign()
    #expect(await bench.films(false))
    #expect(try await bench.talk.moment(1, from: -2, to: -1, round: nil) == nil)
    #expect(bench.talk.desk.latest?.review[1]?.movement == nil)
    bench.talk.desk.close()
    // Nobody said it is about a movement: its strip goes, and the clear picture stays.
    #expect(bench.files().contains("01.jpg") && !bench.files().contains { $0.contains("strip") })
  }

  /// "That tree too" adds words to a still thing, never a movement. What was said to be one comes along.
  @Test func onlyAMovementIsJoined() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    for words in ["The shadow", "That tree too", "It slides"] { #expect(await bench.talk.keep(words) == .kept) }
    let rig = bench.rig()
    _ = await rig.call("review", ["action": "note", "id": 1, "title": "Shadow too hard"])
    _ = await rig.call("review", ["action": "join", "id": 2, "with": 1])
    #expect(bench.talk.desk.current?.review[1]?.movement == nil)
    #expect(bench.files().filter { $0.contains("strip") } == ["03-strip-1.jpg"])
    _ = await rig.call("review", ["action": "note", "id": 3, "title": "Feet slide", "moves": true])
    _ = await rig.call("review", ["action": "join", "id": 3, "with": 1])
    #expect(bench.talk.desk.current?.review[1]?.movement == "03-strip-1.jpg")
  }

  /// Two things in one remark share a strip. Another moment for one leaves the other's alone, and each can have one.
  @Test func aSplitKeepsItsOwnMoment() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    #expect(await bench.talk.keep("The feet slide and the shadow is hard") == .kept)
    let rig = bench.rig()
    _ = await rig.call("review", ["action": "split", "id": 1, "title": "Feet slide", "moves": true])
    _ = await rig.call("review", ["action": "note", "id": 1, "title": "Shadow"])
    let moment = { (id: Double) -> JSONValue in ["action": "moment", "id": .number(id), "from": -3, "to": -1] }
    let shared = try #require(bench.talk.desk.current?.review[2]?.movement)
    #expect(await !rig.call("review", moment(1)).isError)
    let review = try #require(bench.talk.desk.current?.review)
    #expect(review[2]?.movement == shared && review[1]?.movement != shared && bench.files().contains(shared))
    #expect(await !rig.call("review", moment(2)).isError)
    #expect(bench.talk.desk.current?.review[2]?.movement != shared)
  }

  /// The strip alone, when no clear picture could be taken, is still called what it is.
  @Test func theNoteSaysWhichPictureIsWhich() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    for words in ["One", "Two"] { #expect(await bench.talk.keep(words) == .kept) }
    let review = try #require(bench.talk.desk.current?.review)
    let note = ReviewWords.note(
      review, review.waiting, shown: [1: .init(strip: Data()), 2: .init(still: Data(), strip: Data())])
    #expect(
      note.contains("; its movement in picture 1\n") && note.contains("; picture 2, and its movement in picture 3"))
  }

  /// With a password field on show, or when nobody can tell, there is no film to take from.
  @Test func besideAPasswordThereIsNoFilm() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    bench.window.set { $0.secrets = [CGRect(x: 200, y: 200, width: 100, height: 20)] }
    #expect(await bench.talk.keep("This looks odd") == .kept)
    #expect(bench.talk.desk.current?.review[1]?.film == nil && bench.talk.next()?.pictures.count == 1)
  }

  /// In a browser the page alone is filmed. Bookmarks that come on show over what is filmed make that unusable, and the film
  /// begins again without them.
  @Test func onlyThePageIsFilmed() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    bench.window.set { $0.area = .page(ReviewWatchTests.page) }
    #expect(await bench.talk.reel?.clip(began: FilmClock.now - 1, ended: FilmClock.now) == nil)
    for _ in 0..<300 where await bench.film.began.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(await bench.film.began.last?.part == CGRect(x: 0, y: 120, width: 1_000, height: 580))
    #expect(await bench.films())
    // Not found for a moment: nothing of it is used.
    bench.window.set { $0.area = .unsure }
    #expect(await bench.talk.reel?.clip(began: FilmClock.now - 1, ended: FilmClock.now) == nil)
  }

  @Test func aStillWindowHasNoStrip() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    await bench.film.stand()
    #expect(await bench.films())
    #expect(await bench.talk.keep("This looks odd") == .kept)
    #expect(bench.talk.desk.current?.review[1]?.film == nil)
  }

  /// A site or a deck isn't filmed, until they ask for it.
  @Test func onlyWhatMovesIsFilmed() async throws {
    let bench = try await Bench(moves: false)
    defer { bench.window.clean() }
    try await Task.sleep(for: .milliseconds(50))
    #expect(await !bench.film.isOn)
    #expect(await bench.talk.keep("Its feet slid") == .kept)
    #expect(bench.talk.desk.current?.review[1]?.film == nil)
    #expect(await !bench.rig().call("review", ["action": "go_on", "moves": true]).isError)
    await bench.talk.reel?.follow()
    #expect(await bench.films())
  }

  @Test func aHotMacKeepsFewerFrames() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    bench.window.set { $0.isSpared = true }
    for _ in 0..<300 where await bench.film.began.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(await bench.film.began.map(\.perSecond) == [15, 4])
    let now = try #require(bench.talk.desk.current)
    #expect(ReviewSign.line(now, isSpared: bench.talk.isSpared) == "Reviewing · fewer frames")
  }

  /// Every place the same: once, Sosia offers to have the game say where it is.
  @Test func thePlaceIsOfferedOnce() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    for words in ["One", "Two"] { #expect(await bench.talk.keep(words) == .kept) }
    let rig = bench.rig()
    #expect(await rig.call("review", ["action": "finish"]).firstText?.contains("doesn't say where") == true)
    bench.talk.desk.close()
    try bench.talk.desk.start("Offroad World", app: FakeWindow.app, window: 3, at: .now + 60)
    if let folder = bench.talk.desk.current?.folder { try bench.talk.desk.update(folder) { $0.moves = true } }
    for words in ["Three", "Four"] { #expect(await bench.talk.keep(words) == .kept) }
    #expect(await rig.call("review", ["action": "finish"]).firstText?.contains("doesn't say where") == false)
  }

  /// The agent gets the strip too, told how to read it. Looked at again, the movement is filmed anew, beside the old one.
  @Test func aMovementIsSentAndLookedAtAgain() async throws {
    let bench = try await Bench()
    defer { bench.window.clean() }
    #expect(await bench.films())
    #expect(await bench.talk.keep("Its feet slid") == .kept)
    let rig = bench.rig()
    _ = await rig.call("review", ["action": "note", "id": 1, "title": "Feet slide", "moves": true])
    let folder = try #require(bench.talk.desk.current?.folder)
    bench.talk.desk.finish()
    await bench.talk.reel?.follow()
    let review = try #require(bench.talk.desk.current?.review)
    let sending = SosiaToolHost.sending(review.items, of: review, in: folder)
    #expect(sending.message.contains("The movement: ") && sending.message.contains("/pictures/01-strip-1.jpg, a strip"))
    #expect(
      sending.facts.contains { $0.label == "Pictures" && $0.text.hasPrefix("\(review.items[0].pictures.count + 1) ") })
    let sheet = try #require(bench.talk.desk.current.flatMap { ReviewSign.sheet($0) })
    #expect(sheet.items[0].picture?.lastPathComponent == "01-strip-1.jpg" && sheet.items[0].box == nil)

    // They are somewhere else in the same game by now.
    #expect(await rig.call("review", ["action": "check"]).firstText?.contains("(a movement)") == true)
    // Sosia took them there, and now they play: that ends nothing. Only Stop, or going away, does.
    rig.stop.end(rig.stop.begin())
    async let playing: Void = {
      try? await Task.sleep(for: .seconds(1))
      rig.stop.userInput()
      // A change to the list meanwhile leaves the film alone.
      await bench.talk.reel?.follow()
    }()
    let look = await rig.call("review", ["action": "look", "id": 1])
    await playing
    #expect(!look.isError && look.content.count == 2, "\(look.firstText ?? "")")
    let after = try #require(bench.talk.desk.current.flatMap { ReviewSign.sheet($0) }?.compared)
    #expect(after.after.lastPathComponent == "01-now-1.jpg")
    #expect(await !bench.film.isOn)
  }

  /// Looking again stops when they leave that window, and has nothing when a password came on show in between.
  @Test func lookingAgainEndsWhereItMust() async throws {
    let bench = try await Bench(moves: false)
    defer { bench.window.clean() }
    let next = { @Sendable () async in
      await bench.talk.reel?.next(3, of: FakeWindow.app, 3, FakeWindow.frame) { false }
    }
    let start = ContinuousClock.now
    async let left = next()
    try await Task.sleep(for: .milliseconds(300))
    bench.window.set { $0.front = 9 }
    #expect(await left == nil && ContinuousClock.now - start < .seconds(2))
    #expect(await !bench.film.isOn)
    bench.window.set { $0.front = 7 }
    async let hidden = next()
    try await Task.sleep(for: .milliseconds(300))
    bench.window.set { $0.secrets = nil }
    #expect(await hidden == nil)
  }

  @Test func aGamesPlaceInItsAddressIsKept() {
    #expect(
      ReviewPlace.address("http://localhost:5173/?k=1#at=forest-track,412,-88.5")?.hasSuffix(
        "/#at=forest-track,412,-88.5") == true)
    for bad in ["#at=eyJhbGciOiJIUzI1NiJ9", "#at=1,2&token=abc", "#access_token=abc", "#at=ABC"] {
      #expect(ReviewPlace.address("http://localhost:5173/" + bad) == "http://localhost:5173/")
    }
    #expect(ReviewPlace.page("http://localhost:5173/#at=forest,1") == "http://localhost:5173/")
    #expect(ReviewPlace.page("http://localhost:5173/#/3") == "http://localhost:5173/#/3")
  }
}
