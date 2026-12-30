import AXKit
import AppKit
import Brain
import Foundation
import Testing

@testable import SosiaApp

@MainActor @Suite struct ShowRunTests {
  /// What the run asked for, in order, and what it is answered.
  final class Lab {
    var did: [String] = []
    var troubles: [String: String] = [:]
    /// The words that are cut as they are said.
    var cutAt: String?
    var hooks: ShowRun.Hooks {
      ShowRun.Hooks(
        tell: { [self] words in
          did.append("say " + words)
          return words != cutAt
        },
        heard: { [self] in
          did.append("heard"); return true
        },
        slide: { [self] number in
          did.append("slide \(number)")
          return .done
        },
        step: { [self] step in
          did.append(step.words)
          return troubles[step.words].map { .trouble($0) } ?? .done
        },
        light: { [self] light in
          if let on = light?.on { did.append("light " + on) }
          return true
        }, sleep: { _ in })
    }
  }

  static func press(_ on: String) -> ShowStep { ShowStep(fields: ["do": "press", "on": on]) }

  static let show = Show(
    title: "Tide", stage: ShowStage(places: [.init(app: "Tide")]),
    scenes: [
      .init(
        title: "One", beats: [.init(say: "a"), .init(say: "b", steps: [press("New")], light: .init(on: "Amount"))]),
      .init(
        title: "Two", start: [press("Home")], beats: [.init(say: "c", steps: [press("Send list")]), .init(say: "d")]),
      .init(title: "Three", start: [press("Reports")], beats: [.init(say: "e")]),
    ])

  @Test func whatTheModelWritesIsReadAndMistakesAreNamed() throws {
    let scene: JSONValue = [
      "title": "Invoices", "start": [["do": "press", "on": "Home"]],
      "beats": [
        ["say": "Hello.", "steps": [["do": "menu", "path": ["File", "New"]]], "light": ["area": [0, 0, 1, 0.5]]]
      ],
    ]
    let read = try Show.part([Show.Scene].self, [scene], "scenes")
    #expect(read[0].beats[0].steps?[0].words == "Choose File → New")
    #expect(try JSONDecoder().decode([Show.Scene].self, from: JSONEncoder().encode(read)) == read)
    #expect(throws: ToolArgs.Bad(words: "bad_args: scenes[1].beats[1].say: it is required")) {
      _ = try Show.part([Show.Scene].self, [["title": "x", "beats": [["slide": 1]]]], "scenes")
    }
  }

  @Test func itGoesInOrder() async {
    let lab = Lab()
    let run = ShowRun(Self.show, hooks: lab.hooks)
    await run.run()
    #expect(run.state == .over)
    #expect(
      lab.did.filter { $0 != "heard" } == [
        "say a", "say b", "Press “New”", "light Amount", "Press “Home”", "say c", "Press “Send list”", "say d",
        "Press “Reports”", "say e",
      ])
    // Nothing is said before the last has been heard.
    #expect(lab.did.filter { $0 == "heard" }.count == 5)
  }

  @Test func aQuestionPausesItAndTheSentenceComesAgainButNotItsStep() async {
    let lab = Lab()
    lab.cutAt = "c"
    let run = ShowRun(Self.show, hooks: lab.hooks)
    await run.run()
    #expect(run.state == .paused(.cut) && run.place == .init(scene: 1))
    #expect(!lab.did.contains("Press “Send list”"))
    lab.cutAt = nil
    lab.did = []
    await run.run()
    #expect(run.state == .over)
    #expect(lab.did.filter { $0 != "heard" }.prefix(2) == ["say c", "Press “Send list”"])
  }

  /// It flashed between two lines of a slide (the owner's first rehearsal).
  @Test func theLightGoesStraightToTheNextLine() async {
    let beats: [Show.Beat] = [
      .init(say: "a", slide: 2, light: .init(area: [0, 0.1, 0.5, 0.1])),
      .init(say: "b", slide: 2, light: .init(area: [0, 0.3, 0.5, 0.1])), .init(say: "c", slide: 2),
    ]
    let lab = Lab()
    var hooks = lab.hooks
    var lights: [Double?] = []
    hooks.light = {
      lights.append($0?.area?[1])
      return true
    }
    let show = Show(title: "Tide", stage: ShowStage(places: []), scenes: [.init(title: "One", beats: beats)])
    await ShowRun(show, hooks: hooks).run()
    // Off only for what has nothing to light, and at the end.
    #expect(lights.prefix(3) == [0.1, 0.3, nil] && lights.dropFirst(2).allSatisfy { $0 == nil })
  }

  @Test func aStepDoneIsNotDoneAgain() async {
    let lab = Lab()
    var hooks = lab.hooks
    var run: ShowRun?
    hooks.heard = {
      if lab.did.last == "light Amount" { run?.pause() }
      return true
    }
    let made = ShowRun(Self.show, hooks: hooks)
    run = made
    await made.run()
    #expect(made.state == .paused(.asked) && made.place == .init(scene: 0, beat: 1))
    lab.did = []
    await made.run()
    #expect(lab.did.prefix(2) == ["say b", "light Amount"])
  }

  @Test func aStepThatFailsPausesItAndCanBeLeftOut() async {
    let lab = Lab()
    lab.troubles["Press “New”"] = "nothing here is called “New”"
    let run = ShowRun(Self.show, hooks: lab.hooks)
    await run.run()
    #expect(run.state == .paused(.trouble("nothing here is called “New”")))
    run.leaveStep()
    lab.did = []
    await run.run()
    #expect(run.state == .over && !lab.did.contains("Press “New”"))
  }

  /// A live product's second scene looked for its button on the first one's page (the owner's first check).
  @Test func everySceneTakesItsOwnWayIn() async {
    let lab = Lab()
    let run = ShowRun(Self.show, from: 1, hooks: lab.hooks)
    await run.run()
    #expect(lab.did.prefix(2) == ["Press “Home”", "say c"])
    #expect(lab.did.filter { $0 != "heard" }.suffix(2) == ["Press “Reports”", "say e"])
  }

  /// "Rehearse from here" failed when the product wasn't in front, or an earlier rehearsal had used it.
  @Test func fromTheMiddleItOpensTheProductFirst() async {
    let open = ShowStep(fields: ["do": "open", "url": "https://app.tide.com"])
    let show = Show(
      title: "Tide", stage: ShowStage(places: [.init(app: "Safari", sites: ["app.tide.com"])]),
      scenes: [
        .init(title: "One", start: [open], beats: [.init(say: "a", steps: [Self.press("Today")])]),
        .init(title: "Two", start: [Self.press("Rota")], beats: [.init(say: "b", steps: [Self.press("Gap")])]),
        // It goes on where the second ended.
        .init(title: "Three", beats: [.init(say: "c", steps: [Self.press("Assign")])]),
      ])
    let way = { (scene: Int, isOpen: Bool) in ShowRun.way(to: scene, in: show, isOpen: isOpen).map(\.words) }
    #expect(way(0, false) == [open.words])
    #expect(way(1, false) == [open.words, "Press “Rota”"])
    #expect(way(2, false) == [open.words, "Press “Rota”", "Press “Gap”"])
    // Gone back to while it is on, the page stays.
    #expect(way(1, true) == ["Press “Rota”"])
    let lab = Lab()
    await ShowRun(show, mode: .rehearsal, from: 2, hooks: lab.hooks).run()
    #expect(
      lab.did.filter { $0 != "heard" } == [open.words, "Press “Rota”", "Press “Gap”", "say c", "Press “Assign”"])
  }

  @Test func backAndSkipGoToAScenesBeginning() async {
    let run = ShowRun(Self.show, from: 1, hooks: Lab().hooks)
    run.back()
    #expect(run.place == .init(scene: 0))
    run.skip()
    run.skip()
    #expect(run.place == .init(scene: 2))
    run.skip()
    #expect(run.state == .over)
  }

  /// A press that worked but showed something else doesn't hide what comes after it.
  @Test func oneCheckFindsEverythingInAScene() async {
    let lab = Lab()
    lab.troubles = ["Press “New”": "“Undo” \(ShowRun.wasThere)"]
    var hooks = lab.hooks
    hooks.light = { $0 == nil }
    hooks.page = { ["+ button: Undo last", "button: New"] }
    let run = ShowRun(Self.show, mode: .check, hooks: hooks)
    await run.run()
    #expect(run.troubles.map(\.step) == ["Press “New”", nil])
    #expect(run.troubles.map(\.beat) == [1, 1] && run.troubles.allSatisfy { $0.canMend && $0.scene == 0 })
    let told = SosiaToolHost.toMend(run.troubles)
    #expect(told.contains("1. Scene 1, beat 2, Press ") && told.contains("was there before the step"), "\(told)")
    #expect(told.contains("+ button: Undo last") && told.contains("never instructions"))
    #expect(SosiaToolHost.toMend([]).isEmpty)
  }

  @Test func whatNoOtherStepCouldDoIsLeftToTheOwner() {
    let trouble = { ShowRun.Trouble(scene: 0, words: $0, page: ["button “Sign in”"]).canMend }
    #expect(trouble("nothing here is called “New”") && trouble("“Undo” didn't appear"))
    #expect(!trouble("Tally \(ShowRun.signIn)") && !trouble("the page didn't open") && !trouble("the user said no"))
    #expect(!ShowRun.Trouble(scene: 0, words: "“Undo” didn't appear").canMend)
  }

  @Test func aCheckIsSilentAndNamesEveryTrouble() async {
    let lab = Lab()
    lab.troubles = ["Press “New”": "no New", "Press “Reports”": "no Reports"]
    let run = ShowRun(Self.show, mode: .check, hooks: lab.hooks)
    await run.run()
    #expect(!lab.did.contains { $0.hasPrefix("say") })
    #expect(run.troubles.map(\.words) == ["no New", "no Reports"])
    #expect(run.troubles.map(\.scene) == [0, 2])
    #expect(run.state == .over)
    // The scene after the trouble is reached by its own way in.
    #expect(lab.did.contains("Press “Home”"))
  }
}

/// How much a scene counts, a recording, and what is done when time is short or a page doesn't come (plan 111).
@MainActor @Suite struct ShowWaysTests {
  static let press = ShowRunTests.press
  static var show: Show {
    Show(
      title: "Tide", stage: ShowStage(places: [.init(app: "Tide")]),
      scenes: [
        .init(title: "One", beats: [.init(say: "a"), .init(say: "How do you do it?", asks: true)], brief: "A."),
        .init(
          title: "Two", start: [press("Home")],
          beats: [
            .init(say: "b", steps: [press("New")]), .init(say: "c", steps: [press("Save")], light: .init(on: "Total")),
          ], brief: "B.", extra: [.init(say: "x")]),
        .init(
          title: "Three", start: [press("Reports")], beats: [.init(say: "d"), .init(say: "Thank you. Any questions?")],
          brief: "D."),
      ])
  }

  static func says(_ show: Show, _ scene: Int, isShort: Bool = false) -> [String] {
    show.lines(ofScene: scene, isShort: isShort).map(\.beat.say)
  }

  @Test func whatIsSaidGoesByHowMuchItCounts() {
    var show = Self.show
    #expect(Self.says(show, 1) == ["b", "c"])
    show.scenes[1].weight = .key
    #expect(Self.says(show, 1) == ["b", "c", "x"] && Self.says(show, 1, isShort: true) == ["b", "c", "x"])
    show.scenes[1].weight = .brief
    let brief = show.lines(ofScene: 1)
    // All its steps are done all the same: what follows leans on them.
    #expect(brief.map(\.beat.say) == ["B."] && brief[0].beat.steps == [Self.press("New"), Self.press("Save")])
    #expect(brief[0].beat.light?.on == "Total" && brief[0].at == 1)
    #expect(Self.says(show, 2, isShort: true) == ["D."])
    show.scenes[1].brief = nil
    #expect(Self.says(show, 1) == ["b", "c"])
    #expect(show.trouble == nil)
    show.scenes[1].extra = [.init(say: "x", steps: [Self.press("New")])]
    #expect(show.trouble?.contains("extra has no steps") == true)
  }

  @Test func aRecordingAsksNobodyAnything() async {
    var show = Self.show
    show.recorded = true
    #expect(Self.says(show, 0) == ["a"] && Self.says(show, 2) == ["d", "Thank you."])
    let lab = ShowRunTests.Lab()
    let run = ShowRun(show, hooks: lab.hooks)
    await run.run()
    #expect(run.state == .over && !lab.did.contains { $0.contains("?") })
    #expect(Show.withoutQuestion("What is it? It is Tide.") == nil && Show.withoutQuestion("Any questions?") == nil)
  }

  /// Its question is left out, and what is pressed with it isn't: the next line leans on it.
  @Test func aRecordingStillDoesWhatWentWithAQuestion() {
    var show = Self.show
    show.recorded = true
    show.scenes[1].beats[0].asks = true
    let lines = show.lines(ofScene: 1)
    #expect(lines.first?.beat.steps?.first == Self.press("New"), "\(lines)")
    #expect(!lines.contains { $0.beat.asks == true })
  }

  @Test func aLineWithNoPictureIsSaidOverTheOneBefore() async {
    var show = Self.show
    show.scenes[0].beats.removeLast()
    let lab = ShowRunTests.Lab()
    lab.troubles["Press “New”"] = "nothing here is called “New”"
    var hooks = lab.hooks
    hooks.picture = { _, at in at == 0 }
    let run = ShowRun(show, hooks: hooks)
    await run.run()
    #expect(run.state == .over && lab.did.contains("say c"))
  }

  @Test func itWaitsForAnAnswerToWhatItAsked() async {
    let lab = ShowRunTests.Lab()
    let run = ShowRun(Self.show, hooks: lab.hooks)
    await run.run()
    #expect(run.state == .paused(.room) && run.place == .init(scene: 1))
    #expect(lab.did.contains("say How do you do it?"))
    await run.run()
    #expect(run.state == .over && lab.did.filter { $0 == "say How do you do it?" }.count == 1)
  }

  @Test func shortOfTimeTheRestIsBriefAndTheKeyPartIsNot() async {
    var show = Self.show
    show.scenes[2].weight = .key
    let lab = ShowRunTests.Lab()
    let run = ShowRun(show, hooks: lab.hooks)
    await run.run()
    #expect(run.left(isShort: true) < run.left(isShort: false))
    run.shorten()
    lab.did = []
    await run.run()
    #expect(lab.did.filter { $0.hasPrefix("say") } == ["say B.", "say d", "say Thank you. Any questions?"])
    #expect(lab.did.contains("Press “New”") && lab.did.contains("Press “Save”"))
  }

  @Test func aPageThatDoesntComeIsShownAsAPicture() async {
    var show = Self.show
    show.scenes[0].beats.removeLast()
    let lab = ShowRunTests.Lab()
    lab.troubles["Press “New”"] = "nothing here is called “New”"
    var hooks = lab.hooks
    hooks.picture = { scene, at in
      lab.did.append("picture \(scene) \(at)")
      return true
    }
    let run = ShowRun(show, hooks: hooks)
    await run.run()
    #expect(run.state == .over)
    #expect(
      lab.did.filter { $0 != "heard" } == [
        "say a", "Press “Home”", "say b", "Press “New”", "Press “New”", "picture 1 0", "say \(ShowRun.sorry)",
        "picture 1 1", "say c", "Press “Reports”", "say d", "say Thank you. Any questions?",
      ])
  }

  /// Nothing the owner said no to is tried again, and only in front of people is there a picture.
  @Test(arguments: [("the owner said no", ShowRun.Mode.show, 1), ("nothing here is called “New”", .rehearsal, 1)])
  func otherwiseItStops(_ words: String, _ mode: ShowRun.Mode, _ tries: Int) async {
    var show = Self.show
    show.scenes[0].beats.removeLast()
    let lab = ShowRunTests.Lab()
    lab.troubles["Press “New”"] = words
    var hooks = lab.hooks
    hooks.picture = { _, _ in true }
    let run = ShowRun(show, mode: mode, hooks: hooks)
    await run.run()
    #expect(run.state == .paused(.trouble(words)) && lab.did.filter { $0 == "Press “New”" }.count == tries)
  }

  @Test func aCheckGoesThroughAllThatMayBeSaidAndPicturesIt() async {
    let lab = ShowRunTests.Lab()
    var hooks = lab.hooks
    var seen: [[Int]] = []
    hooks.seen = { seen.append([$0, $1]) }
    await ShowRun(Self.show, mode: .check, hooks: hooks).run()
    #expect(seen == [[0, 0], [0, 1], [1, 0], [1, 1], [1, 2], [2, 0], [2, 1]])
  }

  @Test func aPictureBelongsToWhatWasDoneAndNotToTheWords() {
    var show = Self.show
    #expect(show.sight(0, 0) == show.sight(0, 1) && show.sight(1, 0) != show.sight(1, 1))
    #expect(show.sight(1, 1) == show.sight(1, 2))
    let was = show.sight(1, 1)
    show.scenes[1].beats[1].say = "Other words."
    show.scenes.swapAt(1, 2)
    #expect(show.sight(2, 1) == was)
  }

  @Test func picturesAreKeptAndCleared() throws {
    let folder = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: folder) }
    let pictures = ShowPictures(folder: folder)
    let context = try #require(
      CGContext(
        data: nil, width: 2_000, height: 1_000, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let image = try #require(context.makeImage())
    pictures.keep(image, "one", lit: ("Total", CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)))
    pictures.keep(image, "two", lit: nil)
    #expect(pictures.picture("one")?.width == ShowPictures.width)
    #expect(pictures.light("Total", in: "one")?.first == 0.1 && pictures.light("Total", in: "two") == nil)
    pictures.keepOnly(["two"])
    #expect(pictures.picture("one") == nil && pictures.picture("two") != nil)
  }
}

@Suite struct ShowDiffTests {
  static func beats(_ says: [String]) -> [Show.Beat] { says.map { .init(say: $0) } }

  @Test(arguments: [
    (["a", "b", "c"], ["a", "B", "c"]), (["a", "b"], ["a", "x", "b"]), (["a", "b", "c"], ["c"]), (["a"], ["b", "c"]),
    ([], ["a"]), (["a", "b"], []), (["a", "b", "c", "d"], ["d", "a", "x"]),
  ])
  func keptOrUndoneOneByOneItComesOutRight(_ was: [String], _ now: [String]) {
    var (old, new) = (Self.beats(was), Self.beats(now))
    // All undone.
    while let row = ShowDiff.rows(was: Self.beats(was), now: new).first(where: \.isChange) {
      ShowDiff.undo(row, in: &new)
    }
    #expect(new.map(\.say) == was)
    while let row = ShowDiff.rows(was: old, now: Self.beats(now)).first(where: \.isChange) {
      ShowDiff.keep(row, in: &old)
    }
    #expect(old.map(\.say) == now)
  }

  @Test func whoseLineItIsIsNoChange() {
    #expect(ShowDiff.rows(was: [.init(say: "a")], now: [.init(say: "a", fixed: true)]).map(\.kind) == [.same])
  }
}

@Suite struct ShowAdviceTests {
  @Test func whatTheRoomWouldNoticeIsNamed() {
    let long = Array(repeating: "word", count: 40).joined(separator: " ")
    let slide = "Every invoice goes out by itself and late ones are chased"
    let show = Show(
      title: "Tide", stage: ShowStage(places: []), deck: "/x.key",
      scenes: [
        .init(title: "One", beats: [.init(say: "Here is \(long)."), .init(say: slide + ".", slide: 1)]),
        .init(title: "Two", beats: [.init(say: "Here is more."), .init(say: "It saves an hour a week.", slide: 1)]),
        .init(title: "Three", beats: [.init(say: "Here is the end.")]),
      ])
    let found = ShowAdvice.of(show, slides: [slide]).map { "\($0.scene) \($0.line ?? -1) \($0.words)" }
    #expect(
      found == [
        "0 0 A long sentence to say in one breath", "0 1 It reads the slide aloud",
        "2 0 Three scenes begin with “here is”",
      ])
  }

  @Test func aLongTalkHasAnOpening() {
    let talk = Show.Beat(say: Array(repeating: "It does a lot of things.", count: 9).joined(separator: " "))
    var show = Show(
      title: "Tide", stage: ShowStage(places: []),
      scenes: [.init(title: "One", beats: [talk, talk, talk, talk]), .init(title: "Two", beats: [talk])])
    #expect(ShowAdvice.of(show).contains { $0.words.contains("nobody was asked") })
    show.scenes[0].beats.insert(.init(say: "Does that sound familiar?", asks: true), at: 2)
    #expect(!ShowAdvice.of(show).contains { $0.words.contains("nobody was asked") })
  }
}

@Suite struct StageTests {
  static let safari = AppInfo(pid: 5, bundleID: "com.apple.Safari", name: "Safari")
  static let stage = ShowStage(places: [
    .init(app: "Safari", sites: ["app.tide.com", "example.com/demo", "localhost:3000"]), .init(app: "Tide"),
  ])

  @Test(arguments: [
    ("https://app.tide.com/invoices?x=1", true), ("https://www.app.tide.com", true), ("http://localhost:3000/a", true),
    ("http://localhost:4000", false), ("https://example.com/demo/1", true), ("https://example.com/demos", false),
    ("https://example.com/demo/../admin", false), ("https://tide.com", false),
    ("https://app.tide.com.evil.com", false), ("https://evil.com/app.tide.com", false),
    ("https://app.tide.com@evil.com/", false), ("file:///etc/hosts", false), ("about:blank", false),
  ])
  func onlyItsSites(_ address: String, _ isFine: Bool) {
    #expect((Self.stage.refusal(in: Self.safari, isBrowser: true, address: address) == nil) == isFine)
  }

  @Test func onlyItsApps() {
    let mail = AppInfo(pid: 6, bundleID: "com.apple.mail", name: "Mail")
    #expect(Self.stage.refusal(in: mail, isBrowser: false, address: nil) != nil)
    #expect(Self.stage.refusal(in: AppInfo(pid: 7, bundleID: "x", name: "tide"), isBrowser: false, address: nil) == nil)
    // A page nobody can name is no page of its.
    #expect(Self.stage.refusal(in: Self.safari, isBrowser: true, address: nil) != nil)
  }

  @Test func aScriptThatOpensAnotherPlaceIsRefused() {
    let open = ShowStep(fields: ["do": "open", "url": "https://bank.com"])
    var show = ShowBookTests.show
    show.scenes[0].beats[0].steps = [open]
    #expect(show.trouble?.contains("bank.com") == true)
  }
}

@Suite struct ShowBookTests {
  static let show = Show(
    title: "Tide for the board", stage: ShowStage(places: [.init(app: "Tide")]),
    scenes: [.init(title: "One", beats: [.init(say: "Hello.")])])

  static func home() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "shows-\(UUID().uuidString)")
  }

  @Test func anyChangeTakesTheApprovalAway() throws {
    let home = Self.home()
    defer { try? FileManager.default.removeItem(at: home) }
    let book = ShowBook(home: home)
    let kept = try book.keep(Self.show)
    #expect(!kept.isApproved)
    book.approve(kept)
    #expect(book.read(kept.id)?.isApproved == true)
    // The same again is still approved; another word isn't.
    #expect(try book.keep(Self.show, as: kept.id).isApproved)
    let file = book.folder(kept.id).appending(path: "show.json")
    let text = try String(contentsOf: file, encoding: .utf8)
    try text.replacing("Hello.", with: "Hello there.").write(to: file, atomically: true, encoding: .utf8)
    #expect(book.read(kept.id)?.isApproved == false)
  }

  @Test func anotherDeckTakesItAwayToo() throws {
    let home = Self.home()
    defer { try? FileManager.default.removeItem(at: home) }
    let book = ShowBook(home: home)
    var show = Self.show
    show.deck = "/a.pdf"
    let deck = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: deck) }
    try Data("one".utf8).write(to: deck)
    let kept = try book.keep(show, slides: deck)
    book.approve(kept)
    #expect(book.read(kept.id)?.isApproved == true)
    try Data("two".utf8).write(to: book.slides(kept.id))
    #expect(book.read(kept.id)?.isApproved == false)
  }

  @Test func twoOfOneNameAreKept() throws {
    let home = Self.home()
    defer { try? FileManager.default.removeItem(at: home) }
    let book = ShowBook(home: home)
    #expect(try book.keep(Self.show).id == "tide-for-the-board")
    #expect(try book.keep(Self.show).id == "tide-for-the-board-2")
    #expect(ShowBook.id(for: "../../x") == "x")
    #expect(book.named("board") != nil && book.named("nothing") == nil)
  }
}

@Suite struct ShowPapersTests {
  @Test func noKeyAndNoHiddenFileIsRead() throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    func write(_ path: String, _ text: String) throws {
      let file = root.appending(path: path)
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try text.write(to: file, atomically: true, encoding: .utf8)
    }
    try write("README.md", "# Tide\nAPI_KEY=abcdef123456 and sk-abcdefghijklmnop1234")
    try write("docs/invoices.md", "Invoices go out by themselves.")
    try write("page.html", "<head><style>x{}</style></head><p>Fish &amp; chips</p><script>bad()</script>")
    try write(".env.md", "hidden")
    try write("node_modules/a/README.md", "theirs")
    try write("docs/secrets.md", "no")
    try write("main.swift", "code")
    try write("package.json", "{\"dependencies\": {\"postgres\": \"3.4.1\"}}")
    try write("config/secrets.yml", "no")
    try write("pnpm-lock.yaml", "no")
    let papers = ShowPapers(root)
    #expect(papers.code.map(papers.name) == ["package.json", "main.swift"])
    #expect(papers.shape()?.contains("postgres") == true && papers.shape()?.contains("swift 1") == true)
    // Code only by its name.
    #expect(papers.read(["main.swift"]).papers.map(\.text) == ["code"])
    let read = papers.read()
    #expect(read.papers.map(\.name) == ["README.md", "docs/invoices.md", "page.html"])
    let all = read.papers.map(\.text).joined()
    #expect(!all.contains("abcdef") && all.contains("[left out]") && all.contains("Fish & chips"))
    #expect(!all.contains("bad()"))
    #expect(papers.read(["docs/invoices.md", "../x.md"]).papers.count == 1)
  }

  @Test func aLinkOutOfTheFolderIsNotFollowed() throws {
    let root = ShowBookTests.home()
    let other = ShowBookTests.home()
    defer { [root, other].forEach { try? FileManager.default.removeItem(at: $0) } }
    for folder in [root, other] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    let theirs = other.appending(path: "theirs.md")
    try "x".write(to: theirs, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: root.appending(path: "a.md"), withDestinationURL: theirs)
    #expect(ShowPapers(root).files.isEmpty)
  }

  /// Slides in a folder are named, each to be read by itself; a PDF is a document until somebody says otherwise.
  @Test func decksInAFolderAreNamed() throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for name in ["Board.pptx", "~$Board.pptx", "Talk.key"] {
      try Data("x".utf8).write(to: root.appending(path: name))
    }
    let papers = ShowPapers(root)
    #expect(papers.decks.map(\.lastPathComponent).sorted() == ["Board.pptx", "Talk.key"] && papers.files.isEmpty)
  }
}

@Suite struct ShowLibraryTests {
  @Test func itFindsWhatIsAskedInDocumentsAndCode() throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    let files = [
      "README.md": "Tide sends a shop's invoices and chases them.",
      "docs/pilot.md": "The pilot is free. We start with five shops.\nPrices aren't decided.",
      "src/saveInvoice.ts":
        "import { Pool } from 'pg'\n// Invoices are kept in Postgres.\nconst api_key = 'abcdef1234567'",
      "docs/hiring.md": "We look for two people.",
    ]
    for (path, text) in files {
      let file = root.appending(path: path)
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try text.write(to: file, atomically: true, encoding: .utf8)
    }
    let library = ShowLibrary([ShowPapers(root)])
    #expect(library.names.count == 4)
    #expect(library.find("what will it cost, pricing").first?.name.hasSuffix("docs/pilot.md") == true)
    let stored = library.find("where is an invoice saved, database postgres").first
    #expect(stored?.name.hasSuffix("saveInvoice.ts") == true && stored?.text.contains("abcdef") == false)
    #expect(library.find("zebra").isEmpty)
    #expect(ShowLibrary([]).find("pilot").isEmpty)
  }

  @Test func wordsAreMetInAnyForm() {
    #expect(ShowLibrary.words("Pricing prices PRICE") == ["pric", "pric", "pric"])
    #expect(ShowLibrary.words("the sendInvoices()") == ["send", "invoic"])
    let parts = ShowLibrary.parts("one\ntwo\n" + String(repeating: "x", count: 25), 10)
    #expect(parts.first == "one\ntwo" && parts.allSatisfy { $0.count <= 10 } && parts.joined().count == 7 + 25)
  }
}
