import Brain
import Foundation
import Speaker
import Synchronization
import Testing

@testable import SosiaApp
@testable import WidgetFacts

/// Sosia's side of a widget (plan 57): what is asked before anything is fetched, and what the owner's clicks do.
@Suite struct WidgetHostTests {
  /// Counts what would have been sent. It answers after `wait`.
  private final class Web: Sendable {
    let asked = Mutex<[URL]>([])
    let wait: Duration
    init(wait: Duration = .zero) { self.wait = wait }
    var count: Int { asked.withLock { $0.count } }
    func fetch(_ url: URL) async throws -> Data {
      asked.withLock { $0.append(url) }
      try await Task.sleep(for: wait)
      return Data(#"{"amount":1.0,"base":"GBP","date":"2026-12-22","rates":{"EUR":1.2}}"#.utf8)
    }
  }

  private final class Desk {
    var choices = WidgetChoices()
    var cards: [Int: WidgetCard] = [:]
    var opens: [Bool] = []
    var closed: [Int] = []
    var pages: [URL] = []
    var settings: [WidgetKind] = []
    var told: [String] = []
    var stopped = false
    var isAwake = true
    var last = 0
    let web: Web
    /// How long each way takes to come.
    var slow: Duration = .zero
    /// While set, the drive doesn't come.
    let held = Held()
    nonisolated final class Held: Sendable {
      private let on = Mutex(false)
      func set(_ value: Bool) { on.withLock { $0 = value } }
      func ends() async throws { while on.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) } }
    }
    private var maps: Maps {
      let (slow, held) = (slow, held)
      return Maps(
        find: { words, _ in Place(words, latitude: 40, longitude: words == "A" ? 0 : 0.05) },
        way: { kind, _, _, _ in
          if kind == .drive {
            try await Task.sleep(for: slow)
            try await held.ends()
          }
          return Trip.Way(kind, minutes: 22)
        }, transit: { _, _, _ in 9 }, picture: { _ in throw URLError(.unknown) },
        here: { Place("Here", latitude: 40, longitude: 0, isHere: true) }, town: { _ in ("Town", nil) })
    }
    private(set) lazy var host: WidgetHost = WidgetHost(
      screen: WidgetHost.Screen(
        start: {
          self.last += 1
          return self.last
        },
        show: { id, card, isOpen in
          guard !self.closed.contains(id) else { return false }
          self.cards[id] = card
          self.opens.append(isOpen)
          return true
        },
        close: { id in
          self.cards[id] = nil
          self.closed.append(id)
          self.host.closed(id)
        }, open: { self.pages.append($0) }, settings: { self.settings.append($0) }),
      maker: WidgetMaker(fetch: web.fetch, maps: maps), choices: { self.choices }, save: { self.choices = $0 },
      isStopped: { self.stopped }, hasKey: { _ in false }, ring: {})

    init(web: Web = Web()) {
      self.web = web
      host.tell = { words in
        if self.isAwake { self.told.append(words) }
        return self.isAwake
      }
    }

    func ask(_ attributes: [String: String]) async -> WidgetAnswer {
      _ = await host.take(.open(attributes))
      return await host.take(.close)
    }

    func until(_ what: String, _ done: () -> Bool) async {
      for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
      #expect(done(), "\(what)")
    }
  }

  /// It may first show while Sosia sleeps, whatever the owner's choices for the model's cards (plan 75).
  @Test func aStandingOrdersCardIsSosiasOwn() {
    let desk = Desk()
    desk.stopped = true
    for kind in WidgetKind.allCases { desk.choices.set(kind, on: false) }
    desk.host.told(OrderNews(say: "The export is done", file: "film.mov"), rings: true)
    #expect(desk.cards[1]?.stay == .own && desk.cards[1]?.title == "The export is done")
  }

  private static let money = ["money": "250 GBP EUR"]

  @Test func oneTheOwnerTurnedOnIsFetched() async {
    let desk = Desk()
    desk.choices.set(.money, on: true)
    let answer = await desk.ask(Self.money)
    #expect(answer.isShown && answer.spoken?.contains("€300") == true && answer.trouble == nil)
    #expect(desk.cards.count == 1 && desk.web.count == 1)
    #expect(desk.host.turnLine()?.contains("£250") == true)
  }

  @Test func oneNotChosenYetIsOfferedAndSendsNothing() async {
    let desk = Desk()
    let answer = await desk.ask(Self.money)
    #expect(answer.isShown && desk.cards[1]?.buttons.count == 2)
    #expect(desk.web.count == 0 && desk.choices == WidgetChoices())
    desk.host.clicked(1, .turnOn(.money))
    #expect(desk.cards[1]?.blocks == [.words("Getting the rate…")])
    await desk.until("the rate") { desk.cards[1]?.title == "Pounds to euros" }
    #expect(desk.choices.isOn(.money) && desk.web.count == 1)
    // A second click finds nothing to turn on.
    desk.host.clicked(1, .turnOn(.money))
    #expect(desk.web.count == 1)
  }

  @Test func notNowIsRememberedAndTheModelIsTold() async {
    let desk = Desk()
    _ = await desk.ask(Self.money)
    desk.host.clicked(1, .notNow(.money))
    await desk.until("the model is told") { desk.told.count == 1 }
    #expect(desk.cards.isEmpty && desk.web.count == 0)
    #expect(desk.choices.off == [.money])
    #expect(desk.host.turnLine()?.contains("turned off, so answer those in words: Currency") == true)
    let answer = await desk.ask(Self.money)
    #expect(!answer.isShown && answer.trouble?.contains("Settings") == true)
    #expect(desk.web.count == 0 && desk.last == 1)
  }

  /// Sleep latches the same halt as Stop, and an offer outlives it.
  @Test func anOfferStillWorksOnceSosiaSleeps() async {
    let desk = Desk()
    _ = await desk.ask(Self.money)
    (desk.stopped, desk.isAwake) = (true, false)
    desk.host.clicked(1, .turnOn(.money))
    await desk.until("the rate") { desk.cards[1]?.title == "Pounds to euros" }

    let other = Desk()
    _ = await other.ask(Self.money)
    other.isAwake = false
    other.host.clicked(1, .notNow(.money))
    // The model hears of it with the next turn, once.
    try? await Task.sleep(for: .milliseconds(30))
    #expect(other.host.turnLine()?.contains("clicked Not now") == true)
    #expect(other.host.turnLine()?.contains("clicked Not now") == false)
  }

  @Test func severalOfAKindAreOfferedOnce() async {
    let desk = Desk()
    #expect(await desk.ask(Self.money).isShown)
    #expect(await desk.ask(["money": "10 USD EUR"]) == WidgetAnswer())
    #expect(desk.cards.count == 1)
    desk.host.clicked(1, .turnOn(.money))
    await desk.until("both") { desk.cards.values.filter { $0.title.hasSuffix("to euros") }.count == 2 }
  }

  @Test func closingACardEndsItsFetch() async {
    let desk = Desk(web: Web(wait: .milliseconds(60)))
    _ = await desk.ask(Self.money)
    desk.host.clicked(1, .turnOn(.money))
    await desk.until("the fetch") { desk.web.count == 1 }
    desk.cards[1] = nil
    desk.closed.append(1)
    desk.host.closed(1)
    try? await Task.sleep(for: .milliseconds(120))
    #expect(desk.cards.isEmpty)
  }

  // MARK: A trip

  private func ways(_ card: WidgetCard?) -> [Int?] {
    if case .trip(let trip)? = card?.blocks.first { trip.ways.map(\.minutes) } else { [] }
  }

  /// The reply waits for the way asked for, not for the others.
  @Test func aTripAnswersThenFillsIn() async {
    let desk = Desk()
    desk.held.set(true)
    desk.choices.set(.trip, on: true)
    let answer = await desk.ask(["from": "A", "to": "B", "by": "walk"])
    #expect(answer.isShown && answer.spoken == "It’s about 22 minutes on foot.")
    #expect(ways(desk.cards[1]).last == .some(nil))
    desk.held.set(false)
    await desk.until("the drive") { self.ways(desk.cards[1]).allSatisfy { $0 != nil } }
    #expect(desk.opens.last == false)
  }

  @Test func closingATripEndsTheRestOfIt() async {
    let desk = Desk()
    desk.slow = .milliseconds(80)
    desk.choices.set(.trip, on: true)
    _ = await desk.ask(["from": "A", "to": "B", "by": "walk"])
    let shown = desk.opens.count
    desk.closed.append(1)
    desk.host.closed(1)
    try? await Task.sleep(for: .milliseconds(160))
    #expect(desk.opens.count == shown)
  }

  /// "From here" sends two things, so it asks twice, one after the other on the same card.
  @Test func hereAsksForMyLocationToo() async {
    let desk = Desk()
    let trip = ["from": "here", "to": "B", "by": "walk"]
    _ = await desk.ask(trip)
    #expect(desk.cards[1]?.buttons.first?.action == .turnOn(.trip))
    desk.host.clicked(1, .turnOn(.trip))
    #expect(desk.cards[1]?.buttons.first?.action == .turnOn(.location) && desk.web.count == 0)
    desk.host.clicked(1, .turnOn(.location))
    await desk.until("the trip") { desk.cards[1]?.title == "To B" }
    // With the place refused, a trip from there says so and asks nobody.
    desk.choices.set(.location, on: false)
    let sent = desk.web.count
    #expect(await desk.ask(trip).trouble?.contains("My location") == true && desk.web.count == sent)
  }

  @Test func twoTripsFromHereAskForMyLocationOnce() async {
    let desk = Desk()
    _ = await desk.ask(["from": "here", "to": "B", "by": "walk"])
    _ = await desk.ask(["from": "here", "to": "C", "by": "walk"])
    desk.host.clicked(1, .turnOn(.trip))
    #expect(desk.cards.values.filter { $0.buttons.first?.action == .turnOn(.location) }.count == 1)
    desk.host.clicked(1, .turnOn(.location))
    await desk.until("both trips") { Set(desk.cards.values.map(\.title)) == ["To B", "To C"] }
  }

  // MARK: Timers, lists and keys

  @Test func aTimerIsSetAndChangedInOnePlace() async {
    let desk = Desk()
    #expect(await desk.ask(["timer": "9 min", "name": "Pasta"]).spoken == "Pasta is set for 9 minutes.")
    #expect(await desk.ask(["timer": "+1 min"]).spoken == "Pasta is set for 10 minutes.")
    #expect(desk.cards.count == 1 && desk.web.count == 0)
    #expect(desk.host.turnLine()?.contains("a timer with") == true)
    #expect(await desk.ask(["timer": "pause", "name": "Rice"]).trouble == "I don’t see that timer. There is Pasta.")
    desk.host.clicked(1, .timer(.stop))
    #expect(desk.cards.isEmpty)
    #expect(await desk.ask(["timer": "stop"]).trouble == "There’s no timer running.")
  }

  @Test func withListsOffThingsToTickArePlain() async {
    let desk = Desk()
    desk.choices.set(.list, on: false)
    _ = await desk.host.take(.open([:]))
    _ = await desk.host.take(.words("# Packing\n- [ ] Passport\n"))
    _ = await desk.host.take(.close)
    #expect(desk.cards[1]?.blocks == [.items(["Passport"])] && desk.cards[1]?.stay == .glance)
  }

  @Test func aKindThatNeedsAKeySendsTheOwnerToSettings() async {
    let desk = Desk()
    #expect(await desk.ask(["flight": "BA117"]).isShown)
    desk.host.clicked(1, .settings(.flight))
    #expect(desk.settings == [.flight] && desk.cards.isEmpty && !desk.choices.isOn(.flight))
  }

  @Test func aWrittenOneGrowsByWholeLines() async {
    let desk = Desk()
    _ = await desk.host.take(.open([:]))
    #expect(await desk.host.take(.words("# Ti")).isShown == false)
    #expect(await desk.host.take(.words("tle\n- on")).isShown)
    #expect(desk.cards[1]?.title == "Title" && desk.cards[1]?.blocks.isEmpty == true)
    #expect(await desk.host.take(.words("e")).isShown == false)
    #expect(await desk.host.take(.close).isShown)
    #expect(desk.cards[1]?.blocks == [.items(["one"])] && desk.opens == [true, false])
  }

  @Test func anEmptyOneIsTakenAway() async {
    let desk = Desk()
    #expect(await desk.ask([:]) == WidgetAnswer())
    #expect(desk.closed == [1] && desk.cards.isEmpty)
  }

  @Test func aCutTakesAwayWhatIsUnfinishedAndEndsTheWait() async {
    let desk = Desk(web: Web(wait: .seconds(30)))
    desk.choices.set(.money, on: true)
    _ = await desk.host.take(.open(Self.money))
    let waiting = Task { await desk.host.take(.close) }
    await desk.until("the fetch") { desk.web.count == 1 }
    _ = await desk.host.take(.cut)
    #expect(await waiting.value == WidgetAnswer())
    #expect(desk.cards.isEmpty)
    // A finished one stays when a later reply is cut.
    _ = await desk.host.take(.open([:]))
    _ = await desk.host.take(.words("Kept\n"))
    _ = await desk.host.take(.close)
    _ = await desk.host.take(.cut)
    #expect(desk.cards.count == 1)
  }

  @Test func nothingShowsAfterStop() async {
    let desk = Desk()
    desk.choices.set(.money, on: true)
    desk.stopped = true
    #expect(await desk.ask(Self.money) == WidgetAnswer(trouble: nil))
    #expect(desk.web.count == 0 && desk.cards.isEmpty)
  }

  // MARK: The conversation

  private final class Pieces: Sendable {
    let list = Mutex<[TagPiece]>([])
    var all: [TagPiece] { list.withLock { $0 } }
  }

  @Test func aSpokenReplySaysTheWidgetsLineOnce() async {
    let rig = Rig(
      onCard: { $0 == .close ? WidgetAnswer(isShown: true, spoken: "It is twelve degrees.") : WidgetAnswer() },
      script: FakeBrain.replying("<card weather=\"Lon", "don\"/>"))
    await rig.conversation.wake()
    rig.say("What's the weather in London")
    await rig.until("the line") { rig.voice.text.contains("twelve") }
    await rig.until("the transcript") { rig.lineTexts.last == "It is twelve degrees." }
    #expect(!rig.voice.text.contains("card"))
    await rig.close()
  }

  @Test func onScreenTheWidgetIsEnough() async {
    let rig = Rig(
      replies: ReplyModeSetting(.onScreen),
      onCard: { $0 == .close ? WidgetAnswer(isShown: true, spoken: "It is twelve degrees.") : WidgetAnswer() },
      script: FakeBrain.replying("<card weather=\"London\"/>"))
    await rig.conversation.wake()
    rig.say("What's the weather in London")
    await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count }
    #expect(!rig.replies.contains { $0?.text.contains("twelve") == true } && rig.voice.all.isEmpty)
    await rig.close()
  }

  @Test(arguments: [ReplyMode.spoken, .onScreen]) func troubleIsToldEitherWay(mode: ReplyMode) async {
    let rig = Rig(
      replies: ReplyModeSetting(mode),
      onCard: { $0 == .close ? WidgetAnswer(trouble: "I couldn’t get the weather just now.") : WidgetAnswer() },
      script: FakeBrain.replying("<card weather=\"London\"/>"))
    await rig.conversation.wake()
    rig.say("What's the weather in London")
    await rig.until("the trouble") {
      mode == .spoken ? rig.voice.text.contains("get the weather") : rig.reply?.contains("get the weather") == true
    }
    await rig.close()
  }

  /// The owner makes a sound before anything shows, so the reply is held, its end too. The line still belongs to it.
  @Test(arguments: [ReplyMode.spoken, .onScreen]) func aHeldWidgetKeepsItsLineInTheReply(mode: ReplyMode) async {
    let go = Mutex<AsyncStream<BrainEvent>.Continuation?>(nil)
    let rig = Rig(
      replies: ReplyModeSetting(mode),
      onCard: { piece in
        guard piece == .close else { return WidgetAnswer() }
        try? await Task.sleep(for: .milliseconds(30))
        return WidgetAnswer(isShown: true, spoken: "It is twelve degrees.")
      }, script: { _, continuation in go.withLock { $0 = continuation } })
    await rig.conversation.wake()
    rig.say("What's the weather in London")
    await rig.until("the brain") { go.withLock { $0 != nil } }
    rig.listen.yield(.speechStarted(atMs: 0))
    await rig.until("hearing") { rig.phases.last == .hearing }
    go.withLock { $0 }?.yield(.words("<card weather=\"London\"/>"))
    go.withLock { $0 }?.yield(.done(.completed))
    try? await Task.sleep(for: .milliseconds(40))
    rig.listen.yield(.speechIgnored(atMs: 0))
    if mode == .spoken {
      await rig.until("the line") { rig.voice.text.contains("twelve") }
      await rig.until("the transcript") { rig.lineTexts.last == "It is twelve degrees." }
    } else {
      await rig.until("the knock") { rig.playback.queued == Cue.done.samples.count }
    }
    await rig.close()
  }

  @Test func talkingOverAFetchCutsIt() async {
    let pieces = Pieces()
    let rig = Rig(
      takesSteers: false,
      onCard: { piece in
        pieces.list.withLock { $0.append(piece) }
        if piece == .close { try? await Task.sleep(for: .seconds(3)) }
        return WidgetAnswer(isShown: piece == .close, spoken: "Too late.")
      }
    ) { input, continuation in
      if input.text.contains("weather") { continuation.yield(.words("<card weather=\"London\"/>")) }
      continuation.yield(.done(.completed))
    }
    await rig.conversation.wake()
    rig.say("What's the weather in London")
    await rig.until("the fetch") { pieces.all.last == .close }
    rig.say("Never mind that")
    await rig.until("the cut") { pieces.all.last == .cut }
    try? await Task.sleep(for: .seconds(3))
    #expect(!rig.voice.text.contains("Too late"))
    await rig.close()
  }
}
