import Foundation

/// Gets the headlines the owner asks for (plan 114), straight from the publisher. They are on the card and nowhere else.
public struct NewsReader: Sendable {
  private let setting: @Sendable () async -> NewsSetting
  /// The owner's own address for a source, from the Keychain.
  private let address: @Sendable (String) -> String?
  private let fetch: Fetch
  /// On a card.
  public static let most = 5

  public init(
    setting: @escaping @Sendable () async -> NewsSetting,
    address: @escaping @Sendable (String) -> String? = { _ in nil },
    fetch: @escaping Fetch = WebFetch.feed
  ) { (self.setting, self.address, self.fetch) = (setting, address, fetch) }

  static let none = NewsReader(setting: { NewsSetting() })

  func card(_ ask: NewsAsk, now: Date = .now) async throws(WidgetTrouble) -> WidgetCard {
    let setting = await setting()
    // A source can be turned off while this waits.
    guard case .ready(let sources) = setting.pick(ask.source), let first = sources.first else {
      throw WidgetTrouble(Self.off(nil))
    }
    if ask.isMine || (ask.about == nil && first == .ft && setting.minesFirst && setting.hasMine) {
      return try await mine(setting, now)
    }
    guard let about = ask.about, !ask.isFront else {
      return try Self.card(first, stories: try await stories(of: first, at: front(first)), now: now)
    }
    for source in sources {
      if let section = source.section(about) {
        return try Self.card(
          source, part: section.name, stories: try await stories(of: source, at: section.feed), now: now)
      }
    }
    return try await search(sources, about, now)
  }

  private func mine(_ setting: NewsSetting, _ now: Date) async throws(WidgetTrouble) -> WidgetCard {
    guard setting.isOn(NewsSource.ft.id) else { throw WidgetTrouble(Self.off(.ft)) }
    guard setting.hasMine, let feed = address(NewsSource.ft.id) else {
      throw WidgetTrouble("I need your myFT link for that. You can add it in Connectors, under News.")
    }
    return try Self.card(.ft, part: "myFT", stories: try await stories(of: .ft, at: feed), now: now)
  }

  private func front(_ source: NewsSource) throws(WidgetTrouble) -> String {
    guard let feed = source.front ?? address(source.id) else {
      throw WidgetTrouble("I can’t find the address of \(source.told). You can add it again in Connectors, under News.")
    }
    return feed
  }

  /// The first source with the word in a headline, or the line under it. The word itself is sent nowhere.
  private func search(_ sources: [NewsSource], _ word: String, _ now: Date) async throws(WidgetTrouble) -> WidgetCard {
    var trouble: WidgetTrouble?
    var (looked, missed): ([NewsSource], [NewsSource]) = ([], [])
    for source in sources {
      var feeds = source.searched
      if feeds.isEmpty {
        // One that can't be found doesn't keep the others from being looked through.
        do throws(WidgetTrouble) { feeds = [try front(source)] } catch { trouble = error }
      }
      let found = await withTaskGroup(of: Result<[NewsFeed.Story], WidgetTrouble>.self) { group in
        for feed in feeds {
          group.addTask {
            do throws(WidgetTrouble) { return .success(try await stories(of: source, at: feed)) } catch {
              return .failure(error)
            }
          }
        }
        var all: [NewsFeed.Story] = []
        var got = false
        for await one in group {
          switch one {
          case .success(let stories):
            got = true
            all += stories.filter { story in !all.contains { $0.page.path() == story.page.path() } }
          case .failure(let why): trouble = why
          }
        }
        return got ? all : nil
      }
      let about = (found ?? []).filter { Self.has(word, in: $0.title + " " + $0.line) }
        .sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
      if !about.isEmpty { return try Self.card(source, part: "“\(word)”", stories: about, now: now) }
      if found == nil { missed.append(source) } else { looked.append(source) }
    }
    func names(_ sources: [NewsSource]) -> String {
      sources.map(\.told).formatted(.list(type: .or).locale(Locale(identifier: "en_GB")))
    }
    if looked.isEmpty, let trouble { throw trouble }
    throw WidgetTrouble(
      "I don’t see anything about \(word) in \(names(looked)) just now."
        + (missed.isEmpty ? "" : " I couldn’t read \(names(missed))."))
  }

  /// Each of the words begins a word of the story's: "oil" isn't in "turmoil".
  static func has(_ words: String, in story: String) -> Bool {
    let there = story.folded.split { !$0.isLetter && !$0.isNumber }
    let asked = words.folded.split { !$0.isLetter && !$0.isNumber }
    return !asked.isEmpty && asked.allSatisfy { word in there.contains { $0.hasPrefix(word) } }
  }

  private func stories(of source: NewsSource, at feed: String) async throws(WidgetTrouble) -> [NewsFeed.Story] {
    do {
      guard let url = URL(string: feed) else { throw URLError(.badURL) }
      guard let read = await Self.read(try await fetch(url), source.sites), !read.stories.isEmpty else {
        throw WidgetTrouble("\(source.told) sent nothing I can read just now.")
      }
      return read.stories
    } catch let trouble as WidgetTrouble { throw trouble } catch {
      throw WidgetTrouble(WidgetMaker.words(error, "the headlines from \(source.told)"))
    }
  }

  /// Away from whoever asks: a feed can be long, and Stop is on the main thread.
  @concurrent private static func read(_ data: Data, _ sites: [String]?) async -> NewsFeed? {
    NewsFeed.read(data, sites: sites)
  }

  // MARK: - The owner's own addresses

  /// The myFT link, if it is one and the FT answers it.
  public func checkMine(_ text: String) async throws(WidgetTrouble) -> String {
    guard let url = NewsFeed.link(text, on: NewsSource.ft.sites), url.path().lowercased().contains("myft") else {
      throw WidgetTrouble("That isn’t a myFT link. It begins with https://www.ft.com/myft/")
    }
    do {
      guard await Self.read(try await fetch(url), NewsSource.ft.sites) != nil else {
        throw WidgetTrouble("The FT didn’t send your topics for that link.")
      }
      return url.absoluteString
    } catch let trouble as WidgetTrouble { throw trouble } catch {
      throw WidgetTrouble(WidgetMaker.words(error, "your topics from that link"))
    }
  }

  /// A site's feed, looked at once to learn its name and where its stories are.
  public func check(_ text: String) async throws(WidgetTrouble) -> (feed: NewsSetting.Feed, address: String) {
    guard let url = NewsFeed.link(text.contains("://") ? text : "https://" + text, on: nil),
      url.host()?.contains(".") == true
    else { throw WidgetTrouble("That isn’t an address on the web.") }
    let data: Data
    do { data = try await fetch(url) } catch { throw WidgetTrouble(WidgetMaker.words(error, "that feed")) }
    guard let read = await Self.read(data, nil), !read.stories.isEmpty else {
      throw WidgetTrouble("That address gives a page, not a news feed. Look on the site for “RSS”.")
    }
    let hosts = read.stories.compactMap { $0.page.host().map(Self.site) }
    func count(on site: String) -> Int { hosts.count { $0 == site || $0.hasSuffix("." + site) } }
    // Its own word for where it belongs only when that is where the feed is too: links there will be opened. Else where most
    // of its stories are.
    let claimed = read.site.map(Self.site).flatMap { site in
      let home = Self.site(url.host() ?? "")
      return (home == site || home.hasSuffix("." + site)) && !Self.isShared(site) ? site : nil
    }
    let site =
      [claimed].compactMap(\.self).first { count(on: $0) * 2 >= hosts.count }
      ?? Set(hosts).max { (count(on: $0), $1) < (count(on: $1), $0) } ?? ""
    guard !Self.isShared(site), count(on: site) * 2 >= hosts.count else {
      throw WidgetTrouble("That feed’s stories are on many other sites, so I can’t open them safely.")
    }
    // A name with nothing but words like "top stories" couldn't be asked for.
    let name = NewsAsk.bare(read.title).isEmpty ? site : read.title
    return (NewsSetting.Feed(name: name, site: site), url.absoluteString)
  }

  private static func site(_ host: String) -> String {
    let host = host.lowercased()
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// Not one site but the end of many: "com", "co.uk".
  private static func isShared(_ site: String) -> Bool {
    let parts = site.split(separator: ".")
    let shared: Set<Substring> = [
      "co", "com", "org", "net", "gov", "ac", "edu", "ne", "or", "go", "gob", "ltd", "plc", "me",
    ]
    return parts.count < 2 || (parts.count == 2 && parts[1].count == 2 && shared.contains(parts[0]))
  }

  // MARK: - The card

  /// Why there is none, when it is off.
  public static func off(_ source: NewsSource?) -> String {
    "\(source.map { "The news from \($0.told)" } ?? "News") is off. You can turn it on in Connectors, under News."
  }

  static func card(_ source: NewsSource, part: String? = nil, stories: [NewsFeed.Story], now: Date)
    throws(WidgetTrouble)
    -> WidgetCard
  {
    let shown = Array(stories.prefix(most))
    guard !shown.isEmpty else { throw WidgetTrouble("\(source.told) sent nothing I can read just now.") }
    var card = WidgetCard(
      source.name,
      blocks: [.paper(.init(name: source.name, part: part, day: now, stories: shown, sites: source.sites))],
      source:
        "Headlines from \(source.credit). Stories open in your browser",
      spoken: part == nil
        ? "Here are the headlines from \(source.told)." : "Here’s what \(source.told) has.",
      // No headline: publishers don't let their words be used for AI, and the owner's model gets none.
      summary:
        "\(shown.count) headlines, which only the card has: you don't have them. The news tool opens or reads them")
    card.toldTitle = source.told
    card.stay = .untilClosed
    return card
  }

  /// "12 minutes ago", for a story.
  public static func ago(_ date: Date, now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    switch minutes {
    case ..<1: return "Just now"
    case 1: return "1 minute ago"
    case ..<60: return "\(minutes) minutes ago"
    case ..<120: return "1 hour ago"
    case ..<(24 * 60): return "\(minutes / 60) hours ago"
    case ..<(48 * 60): return "Yesterday"
    default: return date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB")))
    }
  }
}

extension WidgetCard.Story {
  public func has(_ words: String) -> Bool { NewsReader.has(words, in: title + " " + line) }
}

extension WidgetCard.Paper {
  /// What Sosia's own voice reads out, on this Mac, a sentence at a time: every headline by its number, or one with the line
  /// under it.
  public func aloud(_ story: WidgetCard.Story?) -> [String] {
    // "Title | Author" is said with a pause.
    func sentence(_ words: String) -> String {
      let words = words.replacing(/\s*\|\s*/, with: ", ")
      return words.last?.isPunctuation == true ? words : words + "."
    }
    if let story { return [story.title, story.line].filter { !$0.isEmpty }.map(sentence) }
    let number = NumberFormatter()
    (number.numberStyle, number.locale) = (.spellOut, Locale(identifier: "en_GB"))
    return stories.enumerated().map { index, story in
      "\((number.string(from: (index + 1) as NSNumber) ?? "\(index + 1)").capitalized). \(sentence(story.title))"
    }
  }
}

extension String {
  fileprivate var folded: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}
