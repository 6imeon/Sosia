import Foundation
import Synchronization
import Testing

@testable import WidgetFacts

/// Headlines from a publisher's feed (plan 114). All of these are made up.
@Suite struct NewsTests {
  nonisolated static func rss(
    _ items: [(title: String, line: String, page: String)], title: String = "Paper",
    site: String = "https://www.paper.example/"
  ) -> Data {
    let body = items.map {
      "<item><title><![CDATA[\($0.title)]]></title><description>\($0.line)</description><link>\($0.page)</link>"
        + "<pubDate>Thu, 31 Dec 2026 09:00:00 GMT</pubDate></item>"
    }.joined()
    return Data(
      ("<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>\(title)</title><link>\(site)</link>"
        + "<image><title>Logo</title><link>https://cdn.example</link></image>" + body + "</channel></rss>").utf8)
  }

  private final class Press: Sendable {
    let asked = Mutex<[String]>([])
    let pages: [String: Data]
    init(_ pages: [String: Data]) { self.pages = pages }
    func fetch(_ url: URL) async throws -> Data {
      asked.withLock { $0.append(url.absoluteString) }
      guard let page = pages[url.absoluteString] else { throw URLError(.resourceUnavailable) }
      return page
    }
  }

  private static let ftFront = "https://www.ft.com/rss/home/international"
  private static let bbcFront = "https://feeds.bbci.co.uk/news/rss.xml"

  private func reader(_ press: Press, _ edit: (inout NewsSetting) -> Void) -> NewsReader {
    var setting = NewsSetting()
    edit(&setting)
    return NewsReader(
      setting: { [setting] in setting }, address: { $0 == "ft" ? "https://www.ft.com/myft/following/x.rss" : nil },
      fetch: press.fetch)
  }

  // MARK: Reading a feed

  @Test func aFeedGivesPlainWordsAndItsOwnLinks() throws {
    let data = Self.rss([
      ("Otters &amp; <b>beavers</b>\n return", "They&amp;rsquo;re &lt;i&gt;back&lt;/i&gt;", "https://www.ft.com/a?x=1"),
      ("Elsewhere", "", "https://evil.example/a"), ("A trick", "", "https://ft.com.evil.example/a"),
      ("Not a page", "", "javascript:alert(1)"), ("A file", "", "file:///etc/passwd"),
      ("With a name", "", "https://me:pw@www.ft.com/b"), ("Old link", "", "http://www.ft.com/c"),
      ("The same", "", "https://www.ft.com/c"),
    ])
    let feed = try #require(NewsFeed.read(data, sites: ["ft.com"]))
    #expect(feed.stories.map(\.title) == ["Otters & beavers return", "Old link"])
    #expect(feed.stories[0].line == "They’re back")
    #expect(feed.stories.map(\.page.absoluteString) == ["https://www.ft.com/a?x=1", "https://www.ft.com/c"])
    #expect(feed.stories[0].at == Date(timeIntervalSince1970: 1_798_707_600))
    #expect(feed.title == "Paper" && feed.site == "www.paper.example")
  }

  @Test func atomIsReadToo() throws {
    let atom = """
      <feed xmlns="http://www.w3.org/2005/Atom"><title>Notes</title><link href="https://notes.example/"/>
      <link rel="self" href="https://notes.example/feed"/><entry><title>One</title><summary>A line</summary>
      <link rel="edit" href="https://notes.example/edit"/><link rel="alternate" href="https://notes.example/1"/>
      <updated>2026-12-31T09:00:00Z</updated></entry></feed>
      """
    let feed = try #require(NewsFeed.read(Data(atom.utf8), sites: ["notes.example"]))
    #expect(feed.stories.first?.page.path() == "/1" && feed.stories.first?.at != nil && feed.site == "notes.example")
  }

  @Test func whatIsTakenOutLeavesNoGap() {
    for (raw, clean) in [
      ("Politics &gt; Elections", "Politics Elections"), ("A \u{200E} B", "A B"), ("1 < 2 and 3 > 2", "1 2 and 3 2"),
      ("<p>One</p>\n<p>Two<br/>three</p>", "One Two three"), ("Cut <b", "Cut b"),
    ] { #expect(NewsFeed.words(raw, limit: 160) == clean) }
  }

  /// A pattern took minutes over this, on the main thread.
  @Test func aFeedMadeToBeSlowIsReadAtOnce() throws {
    let long = String(repeating: "<", count: 19_000)
    let feed = Self.rss((0..<80).map { ("Story \($0)\(long)", "", "https://www.ft.com/\($0)") })
    let start = ContinuousClock.now
    #expect(try #require(NewsFeed.read(feed, sites: ["ft.com"])).stories.count == 80)
    #expect(ContinuousClock.now - start < .seconds(8))
  }

  @Test func whatIsNoFeedGivesNothing() {
    #expect(NewsFeed.read(Data("<html><title>Sign in</title></html>".utf8), sites: nil) == nil)
    #expect(NewsFeed.read(Data("nonsense".utf8), sites: nil) == nil)
    let bomb = "<!DOCTYPE rss [<!ENTITY a \"aaaa\">]><rss><channel><item><title>&a;</title></item></channel></rss>"
    #expect(NewsFeed.read(Data(bomb.utf8), sites: nil) == nil)
  }

  @Test func aLongFeedStopsAndALongLineIsCut() throws {
    let many = (0..<200).map { ("Story \($0)", String(repeating: "word ", count: 90), "https://www.ft.com/\($0)") }
    let feed = try #require(NewsFeed.read(Self.rss(many), sites: ["ft.com"]))
    #expect(feed.stories.count == 80)
    #expect(feed.stories[0].line.count <= 221 && feed.stories[0].line.hasSuffix("word…"))
  }

  @Test(arguments: [
    "Thu, 31 Dec 2026 04:00:00 -0500", "Thu, 31 Dec 2026 09:00:00 GMT", "2026-12-31T09:00:00Z",
    "2026-12-31T09:00:00.000Z",
  ]) func timesAreRead(_ words: String) {
    #expect(NewsFeed.date(words) == Date(timeIntervalSince1970: 1_798_707_600))
  }

  @Test func howLongAgo() {
    let now = Date(timeIntervalSince1970: 1_798_707_600)
    let gone: [Double] = [-60, 20, 60, 720, 3_900, 18_000, 108_000, 259_200]
    let said = gone.map {
      NewsReader.ago(now.addingTimeInterval(-$0), now: now)
    }
    #expect(
      said == [
        "Just now", "Just now", "1 minute ago", "12 minutes ago", "1 hour ago", "5 hours ago", "Yesterday",
        "28 December",
      ])
  }

  // MARK: What was asked for

  @Test func eachIsOffUntilTurnedOnAndOneRefusedIsNotOffered() throws {
    var setting = NewsSetting()
    #expect(setting.inUse.isEmpty && setting.pick(nil) == .offer(nil) && setting.pick("ft") == .offer(.ft))
    setting.set("ft", on: false)
    #expect(setting.pick("the Financial Times") == .off(.ft) && setting.pick("top") == .offer(nil))
    setting.refuseAll()
    #expect(setting.pick("news") == .off(nil))
    setting.set("bbc", on: true)
    #expect(setting.pick("latest headlines") == .ready([.bbc]) && setting.pick("BBC") == .ready([.bbc]))
    #expect(setting.pick("The Guardian") == .unknown("guardian"))
    // Another paper, not a part of this one's name.
    #expect(setting.pick("The Times") == .unknown("times") && setting.pick("financial") == .off(.ft))
    setting.add(.init(id: "x", name: "The Otter Times", site: "otter.example"))
    #expect(
      setting.pick("otter times")
        == .ready([NewsSource(.init(id: "x", name: "The Otter Times", site: "otter.example"))]))
    let kept = try JSONDecoder().decode(NewsSetting.self, from: JSONEncoder().encode(setting))
    #expect(kept == setting)
    #expect(try JSONDecoder().decode(NewsSetting.self, from: Data(#"{"answers":3}"#.utf8)) == NewsSetting())
  }

  @Test func aTagSaysWhoseAndWhat() throws {
    #expect(try WidgetRequest(["news": "top"]) == .news(NewsAsk()))
    #expect(
      try WidgetRequest(["news": "FT", "about": "Life & Arts"]) == .news(NewsAsk(source: "ft", about: "life and arts")))
    #expect(NewsAsk(source: "myFT").source == "ft" && NewsAsk(source: "myFT").isMine)
    #expect(try WidgetRequest(["news": ""]).needs == [.news] && WidgetRequest.isLive(["news": "top"]))
  }

  @Test func theFrontPageHasFiveAndTellsTheModelNothing() async throws {
    let press = Press([
      Self.ftFront: Self.rss((1...9).map { ("Otter headline \($0)", "Otter line \($0)", "https://www.ft.com/\($0)") })
    ])
    let card = try await reader(press) { $0.set("ft", on: true) }.card(NewsAsk())
    #expect(card.paper?.stories.count == 5 && card.paper?.name == "Financial Times" && card.paper?.part == nil)
    for told in [card.title, card.toldTitle ?? "", card.summary, card.spoken ?? "", card.source ?? ""] {
      #expect(!told.contains("Otter"), "\(told)")
    }
    #expect(press.asked.withLock { $0 } == [Self.ftFront])
  }

  @Test func aSectionHasItsOwnFeed() async throws {
    let markets = "https://www.ft.com/markets?format=rss"
    let press = Press([markets: Self.rss([("Copper", "", "https://www.ft.com/1")])])
    let card = try await reader(press) { $0.set("ft", on: true) }.card(NewsAsk(source: "ft", about: "markets"))
    #expect(card.paper?.part == "Markets" && press.asked.withLock { $0 } == [markets])
    // Nobody asked for the FT, and only the BBC has sport.
    let sport = "https://feeds.bbci.co.uk/sport/rss.xml"
    let field = Press([sport: Self.rss([("Goal", "", "https://www.bbc.co.uk/sport/1")])])
    let both = reader(field) {
      $0.set("ft", on: true)
      $0.set("bbc", on: true)
    }
    #expect(try await both.card(NewsAsk(about: "sport")).paper?.name == "BBC News")
  }

  @Test func aWordIsLookedForHereAndSentNowhere() async throws {
    let press = Press([
      Self.bbcFront: Self.rss([
        ("Turmoil at the zoo", "", "https://www.bbc.co.uk/1"), ("Rain", "Oil prices fall", "https://www.bbc.co.uk/2"),
      ]),
      "https://feeds.bbci.co.uk/news/world/rss.xml": Self.rss([
        ("Rain", "Oil prices fall", "https://www.bbc.co.uk/2?again"), ("Oilfield opens", "", "https://www.bbc.com/3"),
      ]),
    ])
    let bbc = reader(press) { $0.set("bbc", on: true) }
    let card = try await bbc.card(NewsAsk(about: "oil"))
    #expect(Set(card.paper?.stories.map(\.title) ?? []) == ["Rain", "Oilfield opens"])
    #expect(press.asked.withLock { $0.allSatisfy { !$0.contains("oil") } })
    await #expect(throws: WidgetTrouble("I don’t see anything about giraffes in BBC News just now.")) {
      try await bbc.card(NewsAsk(about: "giraffes"))
    }
  }

  @Test func aPaperThatDidNotAnswerIsNotSaidToHaveNothing() async throws {
    let press = Press([Self.bbcFront: Self.rss([("Rain", "", "https://www.bbc.co.uk/1")])])
    let both = reader(press) {
      $0.set("ft", on: true)
      $0.set("bbc", on: true)
    }
    let said = "I don’t see anything about oil in BBC News just now. I couldn’t read Financial Times."
    await #expect(throws: WidgetTrouble(said)) { try await both.card(NewsAsk(about: "oil")) }
    // Nor does one whose address is gone keep the next from being looked through.
    let own = reader(press) {
      $0.add(.init(id: "x", name: "Gone", site: "gone.example"))
      $0.set("bbc", on: true)
    }
    #expect(try await own.card(NewsAsk(about: "rain")).paper?.stories.count == 1)
  }

  /// What a site calls itself is its own words: the model hears its address.
  @Test func anAddedSitesTitleIsNotToldToTheModel() async throws {
    let press = Press(["https://otter.example/x": Self.rss([("A", "", "https://otter.example/1")])])
    var setting = NewsSetting()
    setting.add(.init(id: "x", name: "Otter found in a lift", site: "otter.example"))
    let reader = NewsReader(
      setting: { [setting] in setting }, address: { _ in "https://otter.example/x" }, fetch: press.fetch)
    let card = try await reader.card(NewsAsk(source: "otter.example"))
    #expect(card.title == "Otter found in a lift" && card.toldTitle == "otter.example")
    #expect(card.spoken?.contains("lift") == false && !card.summary.contains("lift"))
  }

  @Test func theirOwnTopicsAreAnOption() async throws {
    let mine = "https://www.ft.com/myft/following/x.rss"
    let press = Press([
      mine: Self.rss([("Mine", "", "https://www.ft.com/1")]),
      Self.ftFront: Self.rss([("Front", "", "https://www.ft.com/2")]),
    ])
    let with = reader(press) {
      $0.set("ft", on: true)
      ($0.hasMine, $0.minesFirst) = (true, true)
    }
    #expect(try await with.card(NewsAsk(source: "ft")).paper?.part == "myFT")
    #expect(try await with.card(NewsAsk(source: "ft", about: "front page")).paper?.stories.first?.title == "Front")
    let without = reader(press) { $0.set("ft", on: true) }
    #expect(try await without.card(NewsAsk(source: "ft")).paper?.stories.first?.title == "Front")
    await #expect(throws: WidgetTrouble.self) { try await without.card(NewsAsk(about: "mine")) }
    // Off means off, with a link or without.
    let off = reader(press) { ($0.hasMine, $0.minesFirst) = (true, true) }
    await #expect(throws: WidgetTrouble.self) { try await off.card(NewsAsk(source: "ft", about: "mine")) }
  }

  @Test func onlyTheFTsOwnLinkIsTaken() async throws {
    let press = Press(["https://www.ft.com/myft/following/x.rss": Self.rss([("A", "", "https://www.ft.com/1")])])
    let reader = reader(press) { _ in }
    #expect(try await reader.checkMine(" https://www.ft.com/myft/following/x.rss ").hasSuffix("x.rss"))
    for wrong in ["https://evil.example/myft/x.rss", "https://www.ft.com/markets", "nonsense"] {
      await #expect(throws: WidgetTrouble.self) { try await reader.checkMine(wrong) }
    }
    #expect(press.asked.withLock { $0.count } == 1)
  }

  @Test func anotherSiteIsLookedAtBeforeItIsKept() async throws {
    let press = Press([
      "https://www.paper.example/rss": Self.rss([("A", "", "https://news.paper.example/1")], title: "The Paper"),
      "https://feeds.example/p": Self.rss([("A", "", "https://www.shop.example/1")], title: ""),
      "https://page.example/": Data("<html></html>".utf8),
      "https://blog.example.org/x": Self.rss([("A", "", "https://a.evil.com/1")], site: "https://com/"),
      "https://evil.co.uk/x": Self.rss([("A", "", "https://evil.co.uk/1")], site: "https://co.uk/"),
      "https://links.example/x": Self.rss([
        ("A", "", "https://a.example/1"), ("B", "", "https://b.example/1"), ("C", "", "https://c.example/1"),
      ]),
      "https://plain.example/x": Self.rss([("A", "", "https://plain.example/1")], title: "Top Stories"),
    ])
    let reader = reader(press) { _ in }
    let (feed, address) = try await reader.check("www.paper.example/rss")
    #expect(feed.name == "The Paper" && feed.site == "paper.example" && address == "https://www.paper.example/rss")
    #expect(try await reader.check("https://feeds.example/p").feed.site == "shop.example")
    // It can't name a whole ending as its site, nor hold stories from everywhere.
    #expect(try await reader.check("https://blog.example.org/x").feed.site == "a.evil.com")
    #expect(try await reader.check("https://evil.co.uk/x").feed.site == "evil.co.uk")
    await #expect(throws: WidgetTrouble.self) { try await reader.check("https://links.example/x") }
    // A title nobody could ask for.
    #expect(try await reader.check("https://plain.example/x").feed.name == "plain.example")
    for wrong in ["https://page.example/", "words", "ftp://x.example", "https://gone.example/rss"] {
      await #expect(throws: WidgetTrouble.self) { try await reader.check(wrong) }
    }
  }

  @Test func theVoiceReadsThemByNumber() async throws {
    let press = Press([
      Self.ftFront: Self.rss([
        ("Is it over?", "", "https://www.ft.com/1"), ("Rain", "More on Friday", "https://www.ft.com/2"),
      ])
    ])
    let paper = try #require(try await reader(press) { $0.set("ft", on: true) }.card(NewsAsk()).paper)
    #expect(paper.aloud(nil) == ["One. Is it over?", "Two. Rain."])
    #expect(paper.aloud(paper.stories[1]) == ["Rain.", "More on Friday."])
    // Read as a table's first row, it held everything after it back.
    let barred = WidgetCard.Story(title: "Oil falls | Sky", line: "", page: paper.stories[0].page)
    #expect(paper.aloud(barred) == ["Oil falls, Sky."])
    #expect(paper.stories[1].has("friday") && !paper.stories[1].has("day"))
  }

  /// Every feed the owner can turn on, for real. It prints how many stories, and never a headline.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_LIVE_NEWS"] == "1")) func theRealFeedsAnswer()
    async throws
  {
    for source in NewsSource.ready {
      var setting = NewsSetting()
      setting.set(source.id, on: true)
      let live = NewsReader(setting: { [setting] in setting })
      for about in [nil, "world", "us", "business", "technology", "culture", "the"] as [String?] {
        let card = try? await live.card(NewsAsk(about: about))
        let paper = card?.paper
        print(
          source.name, about ?? "front", paper?.part ?? "-", paper?.stories.count ?? 0,
          paper?.stories.filter { $0.at == nil }.count ?? 0)
        #expect(paper?.stories.count == 5, "\(source.name) \(about ?? "front")")
      }
    }
  }
}
