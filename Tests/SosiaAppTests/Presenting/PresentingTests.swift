import AXKit
import AppKit
import Brain
import Foundation
import Hands
import ImageIO
import Overlay
import Safety
import SwiftUI
import Synchronization
import Testing

@testable import SosiaApp

/// Saying a script, and giving way to a question (plan 111).
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ShowTalkTests {
  final class Room: Sendable {
    let cuts = Mutex(0)
    let calls = Mutex<[Bool]>([])
    var ear: ShowEar {
      ShowEar(
        isOn: { true }, cut: { self.cuts.withLock { $0 += 1 } },
        called: { isSaying in self.calls.withLock { $0.append(isSaying) } })
    }
  }

  private static func rig(_ room: Room, pause: Duration = .milliseconds(4)) async -> Rig {
    let rig = Rig(
      gate: SteeringTests.quickGate(), show: room.ear, speakerPause: pause, script: FakeBrain.replying("It does."))
    await rig.conversation.wake()
    return rig
  }

  private static func show(_ sentences: [String], _ conversation: Conversation) -> ShowRun {
    let scenes = [Show.Scene(title: "One", beats: sentences.map { .init(say: $0) })]
    return ShowRun(
      Show(title: "Tide", stage: ShowStage(places: []), scenes: scenes),
      hooks: ShowRun.Hooks(
        tell: { await conversation.sayOfShow($0) }, heard: { await conversation.toldIsHeard() },
        slide: { _ in .done }, step: { _ in .done }, light: { _ in true }, sleep: { _ in }))
  }

  @Test func theScriptIsSaidWithNoModelInIt() async {
    let room = Room()
    let rig = await Self.rig(room)
    #expect(await rig.conversation.beginShow())
    let run = Self.show(
      ["This is Tide, for people who run a shop.", "Every invoice goes out by itself."], rig.conversation)
    await run.run()
    await rig.conversation.endShow()
    #expect(run.state == .over)
    #expect(rig.brain.inputs.isEmpty && rig.brain.interrupts == 0)
    #expect(rig.voice.text.contains("shop") && rig.voice.text.contains("invoice"))
    // The last word was heard before it was over.
    #expect(!rig.playback.isPlaying)
    await rig.until("rest") { rig.phases.last == .listening }
    #expect(room.cuts.withLock { $0 } == 0)
    await rig.close()
  }

  @Test func theRoomsTalkDoesNotStopItAndTheNameDoes() async {
    let room = Room()
    let rig = await Self.rig(room, pause: .milliseconds(25))
    #expect(await rig.conversation.beginShow())
    let run = Self.show(
      ["This is Tide, and it is made for people who run a shop all day long.", "Every invoice goes out by itself."],
      rig.conversation)
    let running = Task { await run.run() }
    await rig.until("its voice") { rig.playback.isPlaying }
    rig.say("shall we order lunch now")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(run.state == .running && rig.brain.inputs.isEmpty && rig.playback.isPlaying)

    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "Sosia can it do refunds", ms: 1))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.turnEnded(atMs: 0, text: "Sosia can it do refunds", reason: .smartTurn))
    await running.value
    #expect(run.state == .paused(.cut) && run.place == .init(scene: 0, beat: 0))
    #expect(room.cuts.withLock { $0 } == 1)
    await rig.until("the question") { rig.brain.inputs.map(\.text) == ["Sosia can it do refunds"] }

    // The answer is heard to its end, then the sentence comes again, whole.
    #expect(await rig.conversation.beginShow())
    #expect(rig.voice.text.contains("It does"))
    await run.run()
    #expect(run.state == .over)
    #expect(rig.voice.text.components(separatedBy: "This is Tide").count == 3)
    // Its own script is no turn for the model to be stopped in.
    #expect(rig.brain.interrupts == 0)
    await rig.close()
  }

  /// The owner had named it Echo and said "Sosia" (the owner's try): the room can't know the other name.
  @Test(arguments: ["Echo how long did it take", "Sosia how long did it take"])
  func bothItsNamesStopIt(_ words: String) async {
    let room = Room()
    let rig = Rig(
      gate: SteeringTests.quickGate(), calling: CallSetting(Calling(name: "Echo")), show: room.ear,
      speakerPause: .milliseconds(25), script: FakeBrain.replying("A day."))
    await rig.conversation.wake()
    #expect(await rig.conversation.beginShow())
    let run = Self.show(["This is Tide, and it is made for people who run a shop all day long."], rig.conversation)
    let running = Task { await run.run() }
    await rig.until("its voice") { rig.playback.isPlaying }
    // As the listener says it over the voice: that it cut in, then the words.
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.speechStopped(atMs: 0))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: words, ms: 1))
    rig.listen.yield(.turnEnded(atMs: 0, text: words, reason: .smartTurn))
    await running.value
    #expect(run.state == .paused(.cut))
    await rig.until("the question") { rig.brain.inputs.map(\.text) == [words] }
    await rig.close()
  }

  /// "Echo." It stops and listens; the question needs no name, and only the question goes to the model.
  @Test func itsNameAloneStopsItAndFreesTheQuestion() async {
    let room = Room()
    let rig = await Self.rig(room, pause: .milliseconds(25))
    #expect(await rig.conversation.beginShow())
    let run = Self.show(["This is Tide, and it is made for people who run a shop all day long."], rig.conversation)
    let running = Task { await run.run() }
    await rig.until("its voice") { rig.playback.isPlaying }
    rig.listen.yield(.speechStarted(atMs: 0))
    rig.listen.yield(.speechStopped(atMs: 0))
    rig.listen.yield(.interrupted(atMs: 0))
    rig.listen.yield(.words(atMs: 0, text: "Sosia", ms: 1))
    rig.listen.yield(.turnEnded(atMs: 0, text: "Sosia", reason: .smartTurn))
    await running.value
    await rig.until("the call") { room.calls.withLock { $0 } == [true] }
    #expect(run.state == .paused(.cut) && rig.brain.inputs.isEmpty)
    #expect(await rig.conversation.asking() == .waiting)
    rig.say("can it do refunds")
    await rig.until("the question") { rig.brain.inputs.map(\.text) == ["can it do refunds"] }
    #expect(await rig.conversation.asking() == .asked)
    await rig.close()
  }

  /// It asked the people there something: what they say back needs no name, and only that.
  @Test func whatItAskedIsAnsweredWithoutItsName() async {
    let room = Room()
    let rig = await Self.rig(room)
    #expect(await rig.conversation.beginShow())
    #expect(await rig.conversation.sayOfShow("How do you do that today?"))
    #expect(await rig.conversation.toldIsHeard())
    #expect(await rig.conversation.giveFloor())
    #expect(await rig.conversation.asking() == .waiting)
    rig.say("in a spreadsheet mostly")
    await rig.until("their answer") { rig.brain.inputs.map(\.text) == ["in a spreadsheet mostly"] }
    await rig.until("rest") { rig.phases.last == .listening }
    #expect(await rig.conversation.isAnswered)
    rig.say("shall we order lunch now")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.count == 1)
    await rig.close()
  }

  /// It is over, or the owner stopped it: the next words in the room aren't for Sosia.
  @Test func theFloorClosesWithIt() async {
    let room = Room()
    let rig = await Self.rig(room)
    #expect(await rig.conversation.beginShow())
    #expect(await rig.conversation.sayOfShow("How do you do that today?"))
    #expect(await rig.conversation.toldIsHeard())
    #expect(await rig.conversation.giveFloor())
    await rig.conversation.showEnded()
    #expect(await rig.conversation.beginShow())
    rig.say("shall we order lunch now")
    try? await Task.sleep(for: .milliseconds(100))
    #expect(rig.brain.inputs.isEmpty)
    await rig.close()
  }

  @Test func stopEndsItAtOnce() async {
    let rig = await Self.rig(Room(), pause: .milliseconds(25))
    #expect(await rig.conversation.beginShow())
    let run = Self.show(["This is Tide, and it is made for people who run a shop all day long."], rig.conversation)
    let running = Task { await run.run() }
    await rig.until("its voice") { rig.playback.isPlaying }
    _ = await rig.conversation.sleep()
    await running.value
    #expect(run.state == .paused(.cut) && !rig.playback.isPlaying)
    #expect(await rig.conversation.beginShow() == false)
    await rig.close()
  }
}

/// What it may touch, and what the model may do meanwhile (plan 111).
@Suite(.timeLimit(.minutes(1)))
struct PresentToolTests {
  static let tide = AppInfo(pid: 41, bundleID: "com.example.tide", name: "Tide")
  static let mail = AppInfo(pid: 42, bundleID: "com.apple.mail", name: "Mail")
  static let safari = AppInfo(pid: 43, bundleID: "com.apple.Safari", name: "Safari")

  static func desk(_ address: String? = "https://app.tide.com/home") -> ShowDesk {
    ShowDesk(book: ShowBook(home: ShowBookTests.home())) { _ in
      ShowDesk.Window(title: "Home", address: address, area: CGRect(x: 0, y: 100, width: 1_000, height: 700))
    }
  }

  static let show = Show(
    title: "Tide", audience: "the board",
    stage: ShowStage(places: [.init(app: "Tide"), .init(app: "Safari", sites: ["app.tide.com"])]),
    scenes: [.init(title: "Invoices", beats: [.init(say: "Hello.")])], notes: "Refunds are made in one press.")

  static func on(_ desk: ShowDesk) {
    desk.set(ShowDesk.Now(id: "tide", show: show, mode: .show, isRunning: false, spot: "https://app.tide.com/invoices"))
  }

  static func step(
    _ kind: ActionKind, in app: AppInfo?, at aim: CGPoint? = nil, opens: (String, String)? = nil
  ) -> SosiaToolHost.Step {
    SosiaToolHost.Step(
      tool: "click", kind: kind, facts: TargetFacts(), app: app, because: .user, hashParts: [], aim: aim,
      opens: opens.map { ($0.0, $0.1) }
    ) { () throws(HandsError) in throw .failed("not here") }
  }

  @Test func aStepOutOfThePlacesIsRefusedWhoeverAsksForIt() async {
    let desk = Self.desk()
    let host = HostRig(answer: .confirmed, present: desk).host
    let click = ActionKind.click(count: 1, button: "left")
    let onPage = CGPoint(x: 200, y: 300)
    #expect(await host.stageRefusal(Self.step(click, in: Self.mail, at: onPage)) == nil)
    Self.on(desk)
    #expect(await host.stageRefusal(Self.step(click, in: Self.tide, at: onPage)) == nil)
    #expect(await host.stageRefusal(Self.step(click, in: Self.safari, at: onPage)) == nil)
    #expect(await host.stageRefusal(Self.step(click, in: Self.mail, at: onPage))?.contains("Mail") == true)
    #expect(await host.stageRefusal(Self.step(click, in: nil)) != nil)
    // The browser's own tabs and address, above the page.
    #expect(await host.stageRefusal(Self.step(click, in: Self.safari, at: CGPoint(x: 200, y: 40))) != nil)
    #expect(await host.stageRefusal(Self.step(.menu(path: ["File", "New Tab"]), in: Self.safari)) != nil)
    #expect(await host.stageRefusal(Self.step(.key(KeyChord("t", [.cmd])), in: Self.safari)) != nil)
    #expect(await host.stageRefusal(Self.step(.key(KeyChord("tab", [.ctrl])), in: Self.safari)) != nil)
    #expect(await host.stageRefusal(Self.step(.key(KeyChord("a", [.cmd, .shift])), in: Self.safari)) != nil)
    #expect(await host.stageRefusal(Self.step(.key(KeyChord("a", [.cmd])), in: Self.safari)) == nil)
    #expect(await host.stageRefusal(Self.step(.key(KeyChord("tab")), in: Self.safari)) == nil)
    // What it opens.
    #expect(
      await host.stageRefusal(Self.step(.open(app: "Mail", url: nil), in: nil, opens: ("com.apple.mail", "Mail")))
        != nil)
    #expect(await host.stageRefusal(Self.step(.open(app: nil, url: "https://bank.com"), in: nil)) != nil)
    #expect(await host.stageRefusal(Self.step(.open(app: nil, url: "https://app.tide.com/x"), in: nil)) == nil)
    desk.set(nil)
    #expect(await host.stageRefusal(Self.step(click, in: Self.mail, at: onPage)) == nil)
  }

  @Test func aPageThatWentElsewhereIsNotTouched() async {
    let desk = Self.desk("https://accounts.other.com/login")
    let host = HostRig(answer: .confirmed, present: desk).host
    Self.on(desk)
    let refusal = await host.stageRefusal(Self.step(.type("x"), in: Self.safari, at: CGPoint(x: 200, y: 300)))
    #expect(refusal?.contains("accounts.other.com") == true)
  }

  @Test func nothingOfTheOwnersOwnIsUsedInTheRoom() async {
    let desk = Self.desk()
    let rig = HostRig(answer: .confirmed, present: desk)
    Self.on(desk)
    for name in ["history", "remember", "connector", "find_files", "screenshot", "tabs", "home", "reply", "hand_over"] {
      let result = await rig.call(name, [:])
      #expect(result.firstText?.contains("others are in the room") == true, "\(name)")
    }
    #expect(rig.asked.list.withLock { $0.isEmpty })
    // The turn's note has the notes once, and nothing else of the owner's.
    let first = await rig.host.newTurn("can it do refunds")
    #expect(first?.contains("Refunds are made in one press.") == true && first?.contains("invoices") == true)
    // A turn that never went to the model told it nothing.
    #expect(await rig.host.newTurn("can it do refunds")?.contains("Refunds are") == true)
    rig.host.turnSent()
    #expect(await rig.host.newTurn("and exports")?.contains("Refunds are") == false)
  }

  @Test func onlyAClickApproves() async {
    let desk = Self.desk()
    let opened = Mutex<[String]>([])
    let began = Mutex(0)
    let rig = HostRig(
      answer: .confirmed, present: desk,
      showWays: ShowWays(
        open: { id in opened.withLock { $0.append(id) } },
        begin: { _, _, _ in
          began.withLock { $0 += 1 }
          return nil
        }))
    let drafted = await rig.call(
      "present",
      [
        "action": "draft", "title": "Tide", "places": [["app": "Tide"]],
        "scenes": [["title": "One", "beats": [["say": "Hello.", "steps": [["do": "press", "on": "New"]]]]]],
      ])
    #expect(drafted.firstText?.hasPrefix("ok") == true, "\(drafted.firstText ?? "")")
    #expect(opened.withLock { $0 } == ["tide"])
    #expect(await rig.call("present", ["action": "run"]).firstText?.hasPrefix("not_approved") == true)
    #expect(began.withLock { $0 } == 0)
    desk.book.approve(desk.book.named("tide")!)
    #expect(await rig.call("present", ["action": "run"]).firstText?.hasPrefix("ok") == true)
    // Another word, and it has to be approved again.
    let change = await rig.call(
      "present", ["action": "change", "at": 1, "scenes": [["title": "One", "beats": [["say": "Hi."]]]]])
    #expect(change.firstText?.contains("approved again") == true, "\(change.firstText ?? "")")
    #expect(await rig.call("present", ["action": "run"]).firstText?.hasPrefix("not_approved") == true)
    #expect(began.withLock { $0 } == 1)
  }

  @Test func whatSosiaChangesIsMarkedAndTheOwnersLinesStay() async throws {
    let desk = Self.desk()
    let rig = HostRig(answer: .confirmed, present: desk)
    let scene = Show.Scene(
      title: "Invoices", beats: [.init(say: "Hello."), .init(say: "It pays for itself.", fixed: true)], weight: .key,
      brief: "All of it.")
    let kept = try desk.book.keep(
      Show(title: "Tide", stage: ShowStage(places: [.init(app: "Tide")]), scenes: [scene]))
    let lost = await rig.call(
      "present", ["action": "change", "at": 1, "scenes": [["title": "Invoices", "beats": [["say": "Good morning."]]]]])
    #expect(lost.isError && lost.firstText?.contains("It pays for itself.") == true)
    #expect(desk.book.read(kept.id)?.show == kept.show && desk.book.before(kept.id) == nil)
    let changed = await rig.call(
      "present",
      [
        "action": "change", "at": 1, "close": "We'd like your yes.",
        "scenes": [
          ["title": "Invoices", "beats": [["say": "Good morning."], ["say": "It pays for itself."], ["say": "Look."]]]
        ],
      ])
    #expect(changed.firstText?.hasPrefix("ok") == true, "\(changed.firstText ?? "")")
    let new = try #require(desk.book.read(kept.id)).show
    // What it didn't mention stays, and only the owner's line is theirs.
    #expect(new.scenes[0].weight == .key && new.scenes[0].brief == "All of it.")
    #expect(new.scenes[0].beats.map(\.fixed) == [nil, true, nil] && new.close == "We'd like your yes.")
    #expect(desk.book.before(kept.id) == kept.show)
  }

  @Test func theDocumentsAreReadOnlyAfterAPress() async throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try "Tide sends invoices.".write(to: root.appending(path: "README.md"), atomically: true, encoding: .utf8)
    let no = HostRig(answer: .cancelled, present: Self.desk())
    let refused = await no.call("present", ["action": "read", "file": .string(root.path)])
    #expect(refused.firstText?.contains("Tide sends") == false && no.asked.list.withLock { $0.count } == 1)
    let yes = HostRig(answer: .confirmed, present: Self.desk())
    for _ in 0..<2 {
      let read = await yes.call("present", ["action": "read", "file": .string(root.path)])
      #expect(read.firstText?.contains("Tide sends invoices.") == true)
    }
    // Asked once.
    #expect(yes.asked.list.withLock { $0.count } == 1)
  }

  /// Asked what it is built on, it could only say to ask the team (the owner's try).
  @Test func itLooksThingsUpOnlyInWhatItWasGiven() async throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try "let store = Postgres() // invoices".write(
      to: root.appending(path: "Store.swift"), atomically: true, encoding: .utf8)
    let desk = Self.desk()
    let rig = HostRig(answer: .confirmed, present: desk)
    let read = await rig.call("present", ["action": "read", "file": .string(root.path)])
    #expect(read.firstText?.contains("swift 1") == true, "\(read.firstText ?? "")")
    let scenes: JSONValue = [["title": "One", "beats": [["say": "Hello."]]]]
    _ = await rig.call("present", ["action": "draft", "title": "Tide", "places": [["app": "Tide"]], "scenes": scenes])
    #expect(desk.book.sources("tide") == [root.path])
    // The next one was made from nothing.
    _ = await rig.call("present", ["action": "draft", "title": "Reef", "places": [["app": "Tide"]], "scenes": scenes])
    #expect(desk.book.sources("reef").isEmpty)
    // Read for one there is: it goes with that one's change, and not to a new one.
    let more = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: more) }
    try FileManager.default.createDirectory(at: more, withIntermediateDirectories: true)
    try "Prices.".write(to: more.appending(path: "prices.md"), atomically: true, encoding: .utf8)
    _ = await rig.call("present", ["action": "read", "file": .string(more.path), "name": "Tide"])
    _ = await rig.call(
      "present", ["action": "draft", "title": "Pebble", "places": [["app": "Tide"]], "scenes": scenes])
    #expect(desk.book.sources("pebble").isEmpty)
    _ = await rig.call("present", ["action": "change", "name": "Tide", "scenes": scenes])
    #expect(desk.book.sources("tide") == [root.path, more.path])
    for (id, isThere) in [("tide", true), ("reef", false)] {
      let show = try #require(desk.book.read(id)).show
      desk.set(ShowDesk.Now(id: id, show: show, mode: .show, isRunning: false))
      let found = await rig.call("present", ["action": "look_up", "words": "database postgres"])
      #expect(found.firstText?.contains("Postgres()") == isThere, "\(found.firstText ?? "")")
      // How it is made comes with it, and a file can be read whole.
      #expect(found.firstText?.contains("Files of code by kind: swift 1") == isThere)
      let whole = await rig.call(
        "present", ["action": "look_up", "names": [.string("\(root.lastPathComponent)/Store.swift")]])
      #expect(whole.firstText?.contains("Postgres()") == isThere)
      _ = await desk.library(id).value
      // It has read it before anybody asks.
      let line = desk.line() ?? ""
      #expect(line.contains("let store = Postgres()") == isThere && line.contains("A question of judgement"))
      #expect(line.contains("Never say that you will look") || !isThere)
      // Told once, and each time another way to ask whether to go on.
      var ways: Set<String> = []
      for _ in 0..<ShowDesk.asking.count {
        desk.told()
        let next = desk.line() ?? ""
        #expect(!next.contains("let store = Postgres()"))
        ways.formUnion(ShowDesk.asking.filter(next.contains))
      }
      #expect(ways.count == ShowDesk.asking.count && !line.contains("Shall I go on"))
      // Asked before, and then again when it is over.
      desk.change { ($0.isTold, $0.isOver, $0.spot) = (true, true, "Rota") }
      #expect(desk.line()?.contains("stop there") == true && desk.line()?.contains("go_on") == false)
      desk.set(nil)
    }
    desk.book.delete("tide")
    #expect(desk.book.sources("tide").isEmpty)
  }
}

/// It looked something up, and went on with the script without the answer (the owner's try, plan 111).
@Suite struct ShowQuestionTests {
  @Test(arguments: [
    ("Echo, carry on", true), ("Yes please, that's great", true), ("No, that's all from me, thank you", true),
    ("Yes", true),
    ("Can you go on?", true), ("Echo what architecture is it built on", false), ("What's next for the product?", false),
    ("Tell me about the database it uses", false),
  ])
  func aQuestionIsNoWordToGoOn(words: String, isOn: Bool) { #expect(ShowDesk.saysGoOn(words) == isOn) }

  @Test func theScriptWaitsForTheAnswer() async {
    for (words, isHeld) in [("what architecture is it built on", true), ("yes, carry on", false)] {
      let desk = PresentToolTests.desk()
      let went = Mutex(0)
      let rig = HostRig(
        answer: .confirmed, latestWords: words, present: desk,
        showWays: ShowWays(goOn: { _, _ in
          went.withLock { $0 += 1 }
          return nil
        }))
      PresentToolTests.on(desk)
      let first = await rig.call("present", ["action": "go_on"])
      #expect(first.firstText?.hasPrefix("not_answered") == isHeld && went.withLock { $0 } == (isHeld ? 0 : 1))
      // Asked for again, it was meant.
      _ = await rig.call("present", ["action": "go_on"])
      #expect(went.withLock { $0 } == (isHeld ? 1 : 2))
    }
  }

  /// During the questions "back" has nowhere to go, and past the last scene of a recording nobody is asked anything.
  @Test func afterTheLastSceneItSaysSo() async {
    let desk = PresentToolTests.desk()
    let rig = HostRig(
      answer: .confirmed, present: desk,
      showWays: ShowWays(goOn: { _, _ in nil }, skip: { desk.change { $0.isOver = true } }))
    PresentToolTests.on(desk)
    #expect(await rig.call("present", ["action": "skip"]).firstText?.contains("they would like to know") == true)
    let back = await rig.call("present", ["action": "back"])
    #expect(back.firstText?.contains("it is over") == true)
    desk.change { ($0.isOver, $0.show.recorded) = (false, true) }
    #expect(await rig.call("present", ["action": "skip"]).firstText?.hasSuffix("Say nothing") == true)
  }

  @Test func aQuestionInOtherWordsFindsItsPassages() throws {
    let root = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try "The server keeps its database in one file.".write(
      to: root.appending(path: "notes.md"), atomically: true, encoding: .utf8)
    try "Lunch is at one.".write(to: root.appending(path: "other.md"), atomically: true, encoding: .utf8)
    let library = ShowLibrary([ShowPapers(root)])
    #expect(library.forQuestion("what architecture is it on", but: []).map(\.text).first?.contains("database") == true)
    let (brief, whole) = library.brief()
    #expect(brief.contains("Lunch") && whole.count == 2)
    #expect(library.forQuestion("what architecture is it on", but: whole).isEmpty)
  }
}

/// The window goes from one script to another while it is open (plan 111).
@Suite struct ShowWindowTests {
  /// The rows of the longer script are drawn once more, with the shorter one already there. It ended Sosia.
  @MainActor @Test func aShorterScriptTakesALongerOnesPlace() async throws {
    let home = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: home) }
    let book = ShowBook(home: home)
    let script = { (title: String, beats: [Int]) in
      Show(
        title: title, stage: ShowStage(places: [.init(app: "Safari", sites: ["app.tide.com"])]),
        scenes: beats.enumerated().map { scene, count in
          .init(title: "Scene \(scene)", beats: (0..<count).map { .init(say: "Line \($0)", slide: $0 + 1) })
        })
    }
    let long = try book.keep(script("Long", [1, 5, 3, 2, 3, 2]))
    let short = try book.keep(script("Short", [4, 4, 2, 2, 3]))
    let model = ShowModel(book: book)
    model.open(long.id)
    let host = NSHostingView(rootView: ShowScriptView(model: model, colour: { .blue }))
    host.frame = CGRect(origin: .zero, size: CGSize(width: 980, height: 3_000))
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    let draw = {
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(60))
    }
    try await draw()
    model.open(short.id)
    try await draw()
    model.open(long.id)
    try await draw()
    for _ in 0..<5 {
      model.remove(scene: 1)
      try await draw()
    }
    model.delete()
    try await draw()
    #expect(model.entry?.id == short.id)
    #expect(model.lines(9).isEmpty && model.key(9, 0) == nil && model.key(0, 9) == nil)
    window.close()
  }
}

/// The owner looks at what Sosia changed (plan 111).
@Suite struct ShowModelTests {
  static func model(_ show: Show, before: Show? = nil) throws -> (ShowModel, String, URL) {
    let home = ShowBookTests.home()
    let book = ShowBook(home: home)
    let id = try book.keep(show).id
    book.setBefore(id, before)
    let model = ShowModel(book: book)
    model.open(id)
    return (model, id, home)
  }

  static func show(_ scenes: [[String]]) -> Show {
    Show(
      title: "Tide", stage: ShowStage(places: [.init(app: "Tide")]),
      scenes: scenes.enumerated().map { index, says in
        .init(title: "Scene \(index)", beats: says.map { .init(say: $0) })
      })
  }

  /// The check's troubles are put right and checked again by themselves, twice at most, and the owner keeps or undoes it.
  @MainActor @Test func whatACheckFindsIsPutRight() async throws {
    let show = Self.show([["One.", "Two."]])
    let (model, id, home) = try Self.model(show, before: show)
    defer { try? FileManager.default.removeItem(at: home) }
    model.name = { "Echo" }
    var (asked, begun) = ([String](), 0)
    var changes = true
    model.begin = { _, mode, _ in if mode == .check { begun += 1 } }
    model.ask = { words in
      asked.append(words)
      if changes {
        var new = show
        new.scenes[0].beats[0].steps = [ShowStep(fields: ["do": "press", "on": "New \(asked.count)"])]
        _ = try? model.book.keep(new, as: id)
        model.book.setBefore(id, show)
        model.open(id)
      }
      return .done
    }
    let found = [
      ShowRun.Trouble(scene: 0, beat: 0, step: "Press “New”", words: "“Secret” didn't appear", page: ["text “x”"])
    ]
    let settled = { for _ in 0..<100 where model.isWriting { try await Task.sleep(for: .milliseconds(10)) } }

    model.start(.check)
    // Stopped by Esc: nothing is done about it.
    model.checked(found, isWhole: false)
    #expect(asked.isEmpty && model.message == "One step didn't work.")

    model.start(.check)
    model.checked(found, isWhole: true)
    #expect(model.mending == 1 && model.isWriting)
    try await settled()
    // What the page said is never passed on as the owner's words.
    #expect(asked.count == 1 && begun == 3 && !asked[0].contains("Secret"))
    model.checked([], isWhole: true)
    #expect(model.message == "Echo put one step right. Every step works now." && model.changes != nil)

    model.start(.check)
    for _ in 0..<2 {
      model.checked(found, isWhole: true)
      try await settled()
    }
    #expect(asked.count == 3 && begun == 6)
    model.checked(found, isWhole: true)
    #expect(asked.count == 3 && model.mending == nil && model.message == "One step didn't work.")

    // It couldn't: not again and again.
    changes = false
    model.start(.check)
    model.checked(found, isWhole: true)
    try await settled()
    #expect(asked.count == 4 && begun == 7 && model.mending == nil)
    #expect(model.message?.hasPrefix("Echo couldn't put it right") == true)
  }

  /// The press for a check was for the pages that were in it, and Stop is for all that would have followed.
  @MainActor @Test(arguments: [true, false])
  func itIsNotCheckedAgainByItself(_ isStopped: Bool) async throws {
    let show = Self.show([["One.", "Two."]])
    let (model, id, home) = try Self.model(show, before: show)
    defer { try? FileManager.default.removeItem(at: home) }
    var begun = 0
    model.begin = { _, _, _ in begun += 1 }
    model.ask = { _ in
      var new = show
      if isStopped {
        new.scenes[0].beats[0].steps = [ShowStep(fields: ["do": "press", "on": "New"])]
      } else {
        new.stage.places.append(.init(app: "Safari", sites: ["elsewhere.example.com"]))
      }
      _ = try? model.book.keep(new, as: id)
      model.open(id)
      return isStopped ? .stopped : .done
    }
    model.start(.check)
    model.checked(
      [ShowRun.Trouble(scene: 0, beat: 0, step: "Press “New”", words: "“Secret” didn't appear", page: ["x"])],
      isWhole: true)
    for _ in 0..<100 where model.isWriting { try await Task.sleep(for: .milliseconds(10)) }
    #expect(begun == 1 && model.mending == nil)
    #expect((model.message?.contains("a page that wasn't there before") == true) == !isStopped)
  }

  /// Said aloud, "this one" is the one that is open (the owner's question: why type it?).
  @MainActor @Test func whatIsOpenGoesWithTheOwnersWords() async throws {
    let (model, _, home) = try Self.model(Self.show([["One."], ["Two.", "Three."]]))
    defer { try? FileManager.default.removeItem(at: home) }
    model.choose(1, 1)
    #expect(model.looked?.contains("“Tide”, at scene 2, “Scene 1”, line “Three.”") == true, "\(model.looked ?? "")")
    let open = HostRig(answer: .confirmed, showWays: ShowWays(looking: { model.looked }))
    #expect(await open.host.newTurn("make this shorter")?.contains("at scene 2") == true)
    let closed = HostRig(answer: .confirmed)
    #expect(await closed.host.newTurn("make this shorter")?.contains("Presentations window") != true)
  }

  @MainActor @Test func whatElseChangedIsNamed() throws {
    var new = Self.show([["One."]])
    new.notes = "Prices aren't decided."
    let (model, _, home) = try Self.model(new, before: Self.show([["One."]]))
    defer { try? FileManager.default.removeItem(at: home) }
    #expect(model.changes?.contains("changed: its notes") == true, "\(model.changes ?? "")")
  }

  @MainActor @Test func eachChangeIsKeptOrUndoneByItself() throws {
    let (model, id, home) = try Self.model(
      Self.show([["One.", "Two, shorter.", "New."], ["Four."]]),
      before: Self.show([["One.", "Two.", "Three."], ["Four."]]))
    defer { try? FileManager.default.removeItem(at: home) }
    #expect(model.changes?.hasPrefix("2 lines changed") == true, "\(model.changes ?? "")")
    let lines = model.lines(0)
    #expect(lines.map(\.row.isChange) == [false, true, true] && !model.lines(1).contains { $0.row.isChange })
    // The owner's own word is not one of Sosia's changes.
    model.setSay("One!", lines[0], 0)
    #expect(model.changes?.hasPrefix("2 lines changed") == true)
    model.undo(model.lines(0)[2], 0)
    model.keep(model.lines(0)[1], 0)
    #expect(model.changes == nil && model.show?.scenes[0].beats.map(\.say) == ["One!", "Two, shorter.", "Three."])
    model.keepNow()
    #expect(model.book.before(id) == nil && model.book.read(id)?.show == model.show)
  }

  @MainActor @Test func allIsUndoneAtOnce() throws {
    let before = Self.show([["One."], ["Two."], ["Three."]])
    let (model, _, home) = try Self.model(Self.show([["One, longer than it was."]]), before: before)
    defer { try? FileManager.default.removeItem(at: home) }
    #expect(model.changes?.contains("2 scenes taken out") == true, "\(model.changes ?? "")")
    model.undoAll()
    #expect(model.show == before && model.changes == nil)
  }

  @MainActor @Test func aSceneThatMattersMoreIsWrittenForOnce() async throws {
    let (model, _, home) = try Self.model(Self.show([["One."], ["Two."]]))
    defer { try? FileManager.default.removeItem(at: home) }
    var asked: [String] = []
    model.ask = {
      asked.append($0)
      return .done
    }
    model.setWeight(.key, 1)
    #expect(model.isWriting && model.show?.scenes[1].weight == .key)
    while model.isWriting { await Task.yield() }
    #expect(asked.count == 1 && asked[0].contains("Scene 2") && asked[0].contains("“Tide”"))
    model.change { $0.scenes[1].extra = [.init(say: "For example.")] }
    model.setWeight(.normal, 1)
    #expect(model.lines(1).count == 1)
    model.setWeight(.key, 1)
    // It was written before: nothing is asked, and it is there at once.
    #expect(asked.count == 1 && model.lines(1).map(\.beat.say) == ["Two.", "For example."])
  }

  @MainActor @Test func aSceneIsMoved() throws {
    let (model, _, home) = try Self.model(Self.show([["One."], ["Two."], ["Three."]]))
    defer { try? FileManager.default.removeItem(at: home) }
    model.move(scene: 2, to: 0)
    #expect(model.show?.scenes.map(\.title) == ["Scene 2", "Scene 0", "Scene 1"] && model.scene == 0)
    model.move(scene: 0, to: 9)
    #expect(model.show?.scenes.first?.title == "Scene 2")
  }

  @Test func theStripFitsAndIsAsWideAsItIsLong() {
    let widths = ShowStrip.widths([30, 60, 5], in: 1_000)
    #expect(widths[1] > widths[0] && widths[0] > widths[2] && abs(widths.reduce(0, +) - 976) < 1)
    #expect(ShowStrip.widths(Array(repeating: 10, count: 30), in: 1_000).allSatisfy { $0 >= 90 })
  }
}

/// Writes the windows to a folder, to look at: SOSIA_WIDGET_PICTURES=<folder>. With SOSIA_SHOW=<folder of a presentation>, of
/// that one.
@Suite struct ShowPictureTests {
  @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_WIDGET_PICTURES"] != nil))
  func pictures() async throws {
    let environment = ProcessInfo.processInfo.environment
    let folder = URL(filePath: try #require(environment["SOSIA_WIDGET_PICTURES"]))
    let home = ShowBookTests.home()
    defer { try? FileManager.default.removeItem(at: home) }
    let book = ShowBook(home: home)
    var id = try book.keep(ShowModelTests.show([["One."], ["Two."]])).id
    if let real = environment["SOSIA_SHOW"].map({ URL(filePath: $0) }) {
      id = real.lastPathComponent
      try FileManager.default.copyItem(at: real, to: book.folder(id))
    }
    let whole = try #require(book.read(id)).show
    // Pictures by scene and line, "2-1.jpg", as a check would have taken them, and where each is lit.
    if let shots = environment["SOSIA_SHOTS"].map({ URL(filePath: $0) }) {
      let boxes = try JSONDecoder().decode(
        [String: [Double]?].self, from: Data(contentsOf: shots.appending(path: "boxes.json")))
      for (scene, beats) in whole.scenes.map(\.beats).enumerated() {
        for at in beats.indices {
          let name = "\(scene + 1)-\(at + 1)"
          let source = CGImageSourceCreateWithURL(shots.appending(path: "\(name).jpg") as CFURL, nil)
          guard let image = source.flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else { continue }
          let size = CGSize(width: image.width, height: image.height)
          let lit = (boxes[name] ?? nil).map {
            CGRect(
              x: $0[0] / size.width, y: $0[1] / size.height, width: $0[2] / size.width, height: $0[3] / size.height)
          }
          book.pictures(id).keep(
            image, whole.sight(scene, at), lit: beats[at].light?.on.flatMap { on in lit.map { (on, $0) } })
        }
      }
    }
    for (name, isDark) in [
      ("script", false), ("script-night", true), ("changed", true), ("recorded", true), ("questions", true),
      ("small", true),
    ] {
      var show = whole
      if name == "changed", show.scenes.count > 1 {
        show.scenes[1].beats[0].say = "This is Harbour Street, and nobody opens the bar on Saturday."
        show.scenes[1].weight = .key
        show.scenes[1].extra = [.init(say: "Ben and Leo could come over from Market Row, for £98 or £99.")]
      }
      if name == "recorded" { show.recorded = true }
      if name == "questions" {
        show.questions = [
          .init(
            ask: "What is it built on?", answer: "A web page in plain JavaScript, with a small Python server.",
            from: "how-it-works.md"),
          .init(ask: "What will happen to our staff's personal data?"),
          .init(
            ask: "Should we launch in ten shops, or start with five?",
            answer: "I'd start with five. It's your decision.", from: "Its view"),
        ]
      }
      try book.keep(show, as: id)
      book.setBefore(id, name == "changed" ? whole : nil)
      let model = ShowModel(book: book)
      model.name = { "Echo" }
      model.open(id)
      model.choose(1, 1)
      if name == "recorded" { model.choose(show.scenes.count - 1, 9) }
      if name == "questions" { model.page = .questions }
      let host = NSHostingView(rootView: ShowScriptView(model: model, colour: { .coral }))
      host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
      host.frame = CGRect(origin: .zero, size: name == "small" ? ShowScriptView.least : ShowScriptView.ideal)
      let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = host.appearance
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(1_200))
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
      window.close()
    }
  }
}

/// A real deck, through the owner's own Keynote: SOSIA_DECK=<file> and SOSIA_WIDGET_PICTURES=<folder>.
@Suite struct RealDeckTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_DECK"] != nil))
  func aDeckBecomesPages() async throws {
    let environment = ProcessInfo.processInfo.environment
    let deck = URL(filePath: try #require(environment["SOSIA_DECK"]))
    let folder = URL(filePath: try #require(environment["SOSIA_WIDGET_PICTURES"]))
    let slides = try await Slides.make(deck, in: folder.appending(path: "deck"))
    print("pages", slides.pages.count, "with words", slides.pages.count { !$0.text.isEmpty })
    try #require(slides.sheet(from: 1)).write(to: folder.appending(path: "sheet.jpg"))
    let picture = try #require(Slides.picture(1, of: slides.file, fitting: CGSize(width: 2_294, height: 1_432)))
    #expect(picture.width == 2_294 || picture.height == 1_432)
  }
}
