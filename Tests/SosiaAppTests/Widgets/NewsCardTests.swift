import Brain
import Foundation
import Safety
import Synchronization
import Testing

@testable import SosiaApp
@testable import WidgetFacts

/// Sosia's side of the news (plan 114): nothing is asked of a paper that is off, and the model gets no headline.
@Suite struct NewsCardTests {
  private final class Desk {
    var news = NewsSetting()
    var cards: [Int: WidgetCard] = [:]
    var pages: [URL] = []
    var told: [String] = []
    var last = 0
    let asked = Counter()
    nonisolated final class Counter: Sendable {
      let count = Mutex(0)
      func fetch(_ url: URL) async throws -> Data {
        count.withLock { $0 += 1 }
        let site = url.host()?.contains("bbc") == true ? "www.bbc.co.uk" : "www.ft.com"
        let items = (1...5).map {
          "<item><title>Otter \($0)</title><description>A holt by the river</description><link>https://\(site)/\($0)</link></item>"
        }
        return Data(("<rss><channel><title>P</title>" + items.joined() + "</channel></rss>").utf8)
      }
    }
    private(set) lazy var host: WidgetHost = WidgetHost(
      screen: WidgetHost.Screen(
        start: {
          self.last += 1
          return self.last
        },
        show: { id, card, _ in
          self.cards[id] = card
          return true
        },
        close: { id in
          self.cards[id] = nil
          self.host.closed(id)
        }, open: { self.pages.append($0) }),
      maker: WidgetMaker(news: NewsReader(setting: { await self.news }, fetch: asked.fetch)),
      choices: { WidgetChoices() }, save: { _ in }, isStopped: { false }, news: { self.news },
      saveNews: { self.news = $0 }, ring: {})

    init() {
      host.tell = { words in
        self.told.append(words)
        return true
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

  @Test func withNoneOnItAsksWhoseAndSendsNothing() async {
    let desk = Desk()
    let answer = await desk.ask(["news": "top"])
    #expect(answer.isShown && desk.cards[1]?.buttons.map(\.title) == ["BBC News", "Financial Times", "Not now"])
    #expect(desk.asked.count.withLock { $0 } == 0)
    desk.host.clicked(1, .news("bbc"))
    await desk.until("the headlines take the offer's place") { desk.cards[1]?.paper != nil }
    #expect(desk.cards[1]?.paper?.name == "BBC News" && desk.news.inUse == [.bbc])
    // A second press on what is gone turns nothing on.
    desk.host.clicked(1, .news("ft"))
    #expect(desk.news.inUse == [.bbc])
  }

  @Test func oneThatIsOffIsOfferedOnceAndThenLeft() async {
    let desk = Desk()
    desk.news.set("bbc", on: true)
    _ = await desk.ask(["news": "ft", "about": "markets"])
    #expect(desk.cards[1]?.title == "Turn on Financial Times?" && desk.asked.count.withLock { $0 } == 0)
    desk.host.clicked(1, .noNews("ft"))
    #expect(desk.cards.isEmpty)
    await desk.until("the model is told") { !desk.told.isEmpty }
    #expect(desk.told[0].contains("BBC News is on"))
    let again = await desk.ask(["news": "ft"])
    #expect(again.trouble?.contains("Connectors") == true && desk.cards.isEmpty)
    #expect(await desk.ask(["news": "guardian"]).trouble?.contains("guardian") == true)
    #expect(await desk.ask(["news": "top"]).isShown)
  }

  /// The made-up headline is on the card, and in nothing the model gets.
  @Test func theModelGetsNoHeadline() async throws {
    let desk = Desk()
    desk.news.set("ft", on: true)
    let answer = await desk.ask(["news": "ft"])
    let line = try #require(desk.host.turnLine())
    #expect(desk.cards[1]?.paper?.stories.first?.title == "Otter 1" && line.contains("Financial Times"))
    for told in [line, answer.spoken ?? "", answer.trouble ?? "", desk.told.joined()] {
      #expect(!told.contains("Otter") && !told.contains("holt") && !told.contains("ft.com/"), "\(told)")
    }
    #expect(desk.cards[1]?.stay == .untilClosed)
    desk.host.closed(1)
    #expect(desk.host.paper(from: nil) == nil, "nothing is held once the card has gone")
  }

  @Test func theToolFindsTheRightPaper() async {
    let desk = Desk()
    desk.news.set("ft", on: true)
    desk.news.set("bbc", on: true)
    _ = await desk.ask(["news": "ft"])
    _ = await desk.ask(["news": "bbc"])
    #expect(desk.host.paper(from: nil)?.name == "BBC News")
    #expect(desk.host.paper(from: "the Financial Times")?.name == "Financial Times")
    #expect(desk.host.paper(from: "NPR") == nil)
  }

  @Test func theOneRefusedIsNotOnTheNextOffer() async {
    let desk = Desk()
    desk.news.set("ft", on: false)
    _ = await desk.ask(["news": "top"])
    #expect(desk.cards[1]?.buttons.map(\.title) == ["BBC News", "NPR", "Not now"])
  }

  @Test func aStoryOpenedKeepsOnlyItsSite() async throws {
    let desk = Desk()
    desk.news.set("bbc", on: true)
    _ = await desk.ask(["news": "bbc"])
    #expect(desk.host.storySites.isEmpty)
    let page = try #require(desk.cards[1]?.paper?.stories.first?.page)
    desk.host.clicked(1, .open(page))
    #expect(desk.pages == [page] && desk.host.storySites == ["bbc.co.uk", "bbc.com"])
    // Turned off since, its card is still there.
    desk.news.set("bbc", on: false)
    #expect(desk.host.paper(from: "bbc") != nil)
  }

  // MARK: The tool

  @MainActor private static func rig(_ answer: ConfirmAnswer) -> HostRig {
    let stories = (1...3).map {
      WidgetCard.Story(title: "Otter \($0)", line: "A holt", page: URL(filePath: "/\($0)"))
    }
    return HostRig(answer: answer, paper: .init(name: "BBC News", day: .now, stories: stories))
  }

  @MainActor @Test func aStoryOpensByItsNumberAndNoAnswerHasItsWords() async {
    let rig = Self.rig(.confirmed)
    let answers = [
      await rig.call("news", ["action": "open", "number": 2, "because": "user"]),
      await rig.call("news", ["action": "read", "because": "user"]),
      await rig.call("news", ["action": "open", "number": 9, "because": "user"]),
      await rig.call("news", ["action": "open", "because": "user"]),
    ]
    #expect(
      rig.seen.all.filter { $0.contains(" ") } == ["story 2", "read 3"] && rig.asked.list.withLock { $0.isEmpty })
    #expect(answers.allSatisfy { $0.firstText?.contains("Otter") == false })
  }

  /// Words on a page can't open a link by themselves (SPEC §11).
  @MainActor @Test func oneTheScreenSuggestedWaitsForAClick() async {
    let no = Self.rig(.cancelled)
    _ = await no.call("news", ["action": "open", "number": 1, "because": "screen"])
    #expect(no.asked.list.withLock { $0.count } == 1 && !no.seen.all.contains("story 1"))
    let yes = Self.rig(.confirmed)
    let answer = await yes.call("news", ["action": "open", "number": 1, "because": "screen"])
    #expect(yes.seen.all.contains("story 1") && answer.firstText?.contains("Otter") == false)
  }

  // MARK: The window

  @Test func theWindowKeepsALinkOnlyInTheKeychain() async throws {
    var saved = NewsSetting()
    var keys: [String: String] = [:]
    let form = NewsForm(
      saved: { saved }, save: { saved = $0 },
      reader: NewsReader(setting: { NewsSetting() }, fetch: Desk.Counter().fetch), keep: { keys[$1] = $0 },
      forget: { keys[$0] = nil })
    #expect(form.setting.inUse.isEmpty)
    form.mine = "https://www.ft.com/myft/following/secret.rss"
    await form.addMine()
    #expect(saved.hasMine && saved.minesFirst && form.mine.isEmpty && keys["ft"]?.hasSuffix("secret.rss") == true)
    #expect(!String(decoding: try JSONEncoder().encode(saved), as: UTF8.self).contains("secret"))
    form.removeMine()
    #expect(!saved.hasMine && keys.isEmpty)
    form.address = "https://www.bbc.co.uk/own.xml"
    await form.add()
    let own = try #require(saved.own.first)
    #expect(own.site == "bbc.co.uk" && saved.isOn(own.id) && keys[own.id] != nil)
    form.remove(own.id)
    #expect(saved == NewsSetting() && keys.isEmpty)
    form.mine = "https://evil.example/myft/x"
    await form.addMine()
    #expect(form.mineProblem != nil && !saved.hasMine && keys.isEmpty)
  }
}
