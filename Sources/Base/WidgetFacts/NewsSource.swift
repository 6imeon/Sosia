import Foundation

/// Where headlines come from (plan 114): a publisher's own feeds. None of a story ever goes to the owner's model.
public struct NewsSource: Sendable, Equatable, Identifiable {
  public let id: String
  public let name: String
  /// Its name for the owner's model. What a site calls itself is its own words, so that is its address instead.
  public let told: String
  /// A line about it, for the owner choosing.
  public let detail: String
  /// Its stories are on these sites. A link to anywhere else isn't followed.
  let sites: [String]
  /// The front page's feed. Nil when the owner's own address for it is in the Keychain.
  let front: String?
  /// A feed for each part of the paper, by the words the owner may use for it.
  private let sections: [(words: [String], name: String, feed: String)]
  /// Looked through for a word, with the front page.
  private let wide: [String]

  public static func == (one: Self, other: Self) -> Bool { one.id == other.id && one.name == other.name }

  /// One the owner added.
  init(_ feed: NewsSetting.Feed) {
    (id, name, told, detail, sites) = (feed.id, feed.name, feed.site, feed.site, [feed.site])
    (front, sections, wide) = (nil, [], [])
  }

  private init(
    _ id: String, _ name: String, _ detail: String, sites: [String], front: String, wide: [String],
    sections: [(words: [String], name: String, feed: String)]
  ) {
    (self.id, self.name, told, self.detail, self.sites) = (id, name, name, detail, sites)
    (self.front, self.wide, self.sections) = (front, wide, sections)
  }

  /// Whose words they are, as the card says it.
  var credit: String { id == Self.ft.id ? "FT.com" : sites[0] }

  /// It goes by this name: all of it, how it begins ("Financial"), or its address. "Times" isn't the Financial Times.
  public func isCalled(_ name: String) -> Bool {
    let own = NewsAsk.bare(self.name)
    return name == id || name == own || own.hasPrefix(name + " ") || sites.contains(name)
  }

  /// The part of the paper that goes by these words.
  func section(_ words: String) -> (name: String, feed: String)? {
    sections.first { $0.words.contains(words) }.map { ($0.name, $0.feed) }
  }

  /// Every feed to look through for a word.
  var searched: [String] { [front].compactMap(\.self) + wide }

  public static let ft = NewsSource(
    "ft", "Financial Times", "Headlines are free to see. Reading a story needs your FT subscription, in your browser",
    sites: ["ft.com"], front: "https://www.ft.com/rss/home/international",
    wide: ["world", "companies", "markets"].map(ftPage),
    sections: [
      (["world"], "World", ftPage("world")), (["uk", "britain"], "UK", "https://www.ft.com/rss/home/uk"),
      (["us", "america", "united states"], "US", ftPage("us")), (["europe"], "Europe", ftPage("europe")),
      (["china"], "China", ftPage("china")), (["markets", "stocks", "shares"], "Markets", ftPage("markets")),
      (["companies", "business"], "Companies", ftPage("companies")),
      (["technology", "tech"], "Technology", ftPage("technology")),
      (["ai", "artificial intelligence"], "Artificial intelligence", ftPage("artificial-intelligence")),
      (["economy", "economics"], "Global economy", ftPage("global-economy")),
      (["climate", "environment"], "Climate Capital", ftPage("climate-capital")),
      (["energy"], "Energy", ftPage("energy")), (["opinion", "comment"], "Opinion", ftPage("opinion")),
      (["lex"], "Lex", ftPage("lex")),
      (["work", "careers", "work and careers"], "Work & Careers", ftPage("work-careers")),
      (["life and arts", "arts", "culture"], "Life & Arts", ftPage("life-arts")),
      (["house and home", "property"], "House & Home", ftPage("house-home")),
    ])

  public static let bbc = NewsSource(
    "bbc", "BBC News", "Free, no account", sites: ["bbc.co.uk", "bbc.com"], front: bbcPage(""),
    wide: ["world/", "business/"].map(bbcPage),
    sections: [
      (["world"], "World", bbcPage("world/")), (["uk", "britain"], "UK", bbcPage("uk/")),
      (["us", "america", "united states"], "US & Canada", bbcPage("world/us_and_canada/")),
      (["europe"], "Europe", bbcPage("world/europe/")), (["asia", "china"], "Asia", bbcPage("world/asia/")),
      (["africa"], "Africa", bbcPage("world/africa/")),
      (["middle east"], "Middle East", bbcPage("world/middle_east/")),
      (["business", "markets", "economy", "companies"], "Business", bbcPage("business/")),
      (["politics"], "Politics", bbcPage("politics/")), (["health"], "Health", bbcPage("health/")),
      (["education"], "Education", bbcPage("education/")),
      (["science", "environment", "climate"], "Science & Environment", bbcPage("science_and_environment/")),
      (["technology", "tech"], "Technology", bbcPage("technology/")),
      (["entertainment", "arts", "culture"], "Entertainment & Arts", bbcPage("entertainment_and_arts/")),
      (["sport", "sports"], "Sport", "https://feeds.bbci.co.uk/sport/rss.xml"),
    ])

  public static let npr = NewsSource(
    "npr", "NPR", "Free, no account. News from the United States", sites: ["npr.org"], front: nprPage(1001),
    wide: [1003, 1004, 1006].map(nprPage),
    sections: [
      (["us", "america", "united states", "national"], "National", nprPage(1003)), (["world"], "World", nprPage(1004)),
      (["business", "markets", "economy", "companies"], "Business", nprPage(1006)),
      (["politics"], "Politics", nprPage(1014)), (["science", "environment", "climate"], "Science", nprPage(1007)),
      (["technology", "tech"], "Technology", nprPage(1019)), (["health"], "Health", nprPage(1128)),
      (["culture", "arts", "entertainment"], "Culture", nprPage(1008)),
    ])

  /// Those that come ready, in the order asked when the owner names none.
  public static let ready = [ft, bbc, npr]

  private static func ftPage(_ page: String) -> String { "https://www.ft.com/\(page)?format=rss" }
  private static func bbcPage(_ page: String) -> String { "https://feeds.bbci.co.uk/news/\(page)rss.xml" }
  private static func nprPage(_ page: Int) -> String { "https://feeds.npr.org/\(page)/rss.xml" }
}

/// Which news the owner turned on (plan 114). It holds no headline. Of a site they added it has the name and the domain; the
/// feed's address and the myFT link can hold a private code, so they are in the Keychain.
public struct NewsSetting: Codable, Equatable, Sendable {
  /// A site the owner added. Its address is kept elsewhere.
  public struct Feed: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Where its stories are.
    public var site: String
    public init(id: String = UUID().uuidString, name: String, site: String) {
      (self.id, self.name, self.site) = (id, name, site)
    }
  }

  /// Turned on, or refused, by the source's id. One never chosen can be offered.
  private var answers: [String: Bool] = [:]
  public private(set) var own: [Feed] = []
  /// The owner's myFT link is in the Keychain.
  public var hasMine = false
  /// The FT opens at the topics they follow, not at its front page.
  public var minesFirst = false

  public init() {}

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    answers = (try? container.decodeIfPresent([String: Bool].self, forKey: .answers)) ?? [:]
    own = (try? container.decodeIfPresent([Feed].self, forKey: .own)) ?? []
    hasMine = (try? container.decodeIfPresent(Bool.self, forKey: .hasMine)) ?? false
    minesFirst = (try? container.decodeIfPresent(Bool.self, forKey: .minesFirst)) ?? false
  }

  public var sources: [NewsSource] { NewsSource.ready + own.map { NewsSource($0) } }
  public var inUse: [NewsSource] { sources.filter { isOn($0.id) } }

  /// Those never chosen or refused, the free ones first.
  public var open: [NewsSource] { [NewsSource.bbc, .ft, .npr].filter { answers[$0.id] == nil } }

  public func isOn(_ id: String) -> Bool { answers[id] == true }
  public mutating func set(_ id: String, on: Bool) { answers[id] = on }

  public mutating func add(_ feed: Feed) {
    own.append(feed)
    answers[feed.id] = true
  }

  public mutating func remove(_ id: String) {
    own.removeAll { $0.id == id }
    answers[id] = nil
  }

  /// "Not now", to news and not to one source: none is offered again.
  public mutating func refuseAll() {
    for source in NewsSource.ready where answers[source.id] == nil { set(source.id, on: false) }
  }

  /// What there is for what the owner asked.
  public enum Pick: Equatable, Sendable {
    /// In this order.
    case ready([NewsSource])
    /// Off, and never refused. Nil: they named none, and none is on.
    case offer(NewsSource?)
    case off(NewsSource?)
    case unknown(String)
  }

  public func pick(_ name: String?) -> Pick {
    let name = NewsAsk.bare(name ?? "")
    if name.isEmpty {
      if !inUse.isEmpty { return .ready(inUse) }
      return open.isEmpty ? .off(nil) : .offer(nil)
    }
    let named = sources.first { NewsAsk.bare($0.name) == name }
    guard let source = named ?? sources.first(where: { $0.isCalled(name) }) else { return .unknown(name) }
    return switch answers[source.id] {
    case true?: .ready([source])
    case false?: .off(source)
    case nil: .offer(source)
    }
  }
}

/// What the owner asked for: whose news, and what about. Nil for the front page of whichever is on.
public struct NewsAsk: Sendable, Equatable {
  public var source: String?
  public var about: String?

  public init(source: String? = nil, about: String? = nil) {
    let (source, about) = (source.map(Self.bare), about.map(Self.bare))
    self.source = source.flatMap { $0.isEmpty ? nil : $0 }
    self.about = about.flatMap { $0.isEmpty ? nil : $0 }
    // "My FT" is a part of the FT, not another paper.
    if self.source == "myft" || self.source == "my ft" { (self.source, self.about) = ("ft", self.about ?? "mine") }
  }

  /// The topics they follow at the FT.
  var isMine: Bool { ["mine", "my topics", "myft", "my ft"].contains(about) }

  var isFront: Bool { ["front page", "front", "home", "home page"].contains(about) }

  /// In small letters, without the words that say only that it is news.
  public static func bare(_ words: String) -> String {
    let empty: Set<String> = ["news", "the", "headlines", "latest", "top", "any", "all", "stories", "today"]
    return plain(words, limit: 60).lowercased().replacing("&", with: "and")
      .split(separator: " ").filter { !empty.contains(String($0)) }.joined(separator: " ")
  }
}
