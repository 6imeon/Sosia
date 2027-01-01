import Foundation

/// Reads a publisher's feed, RSS or Atom (plan 114). It is somebody else's text: only plain words are taken from it, and only
/// links to the site they came from.
struct NewsFeed: Equatable {
  typealias Story = WidgetCard.Story

  var title: String
  /// Where the feed says it belongs.
  var site: String?
  var stories: [Story]

  /// `sites`: a story elsewhere is left out. Nil takes any, only to learn where a new feed's stories are.
  static func read(_ data: Data, sites: [String]?) -> NewsFeed? {
    // A feed needs no entities of its own, and they can be made to fill the memory.
    guard data.count < WebFetch.sizeLimit, data.range(of: Data("<!ENTITY".utf8)) == nil else { return nil }
    let reader = Reader(sites: sites)
    let parser = XMLParser(data: data)
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    // It is also false when the reader has enough and stops it.
    guard parser.parse() || reader.isFull, reader.isFeed else { return nil }
    return NewsFeed(title: reader.title, site: reader.site, stories: reader.stories)
  }

  /// An address on one of these sites, over https.
  static func link(_ text: String, on sites: [String]?) -> URL? {
    guard var parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil, parts.port == nil,
      ["https", "http"].contains(parts.scheme?.lowercased())
    else { return nil }
    parts.scheme = "https"
    if let sites, !sites.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return nil }
    return parts.url
  }

  /// Words without marks, on one line.
  static func words(_ text: String, limit: Int) -> String {
    var text = withoutTags(text)
    for (mark, letter) in marks { text = text.replacing(mark, with: letter) }
    text = oneLine(text).replacing("<", with: " ").replacing(">", with: " ")
    // Again, as what isn't shown can stand between two spaces.
    let whole = oneLine(plain(text, limit: 2_000))
    guard whole.count > limit else { return whole }
    let cut = whole.prefix(limit)
    return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
  }

  private static func oneLine(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// Once through, whatever is in it: a pattern for this can be made to take minutes. A "<" that opens nothing is a space.
  private static func withoutTags(_ text: String) -> String {
    let all = Array(text.unicodeScalars)
    guard let last = all.lastIndex(of: ">") else { return text }
    var kept = String.UnicodeScalarView()
    var index = 0
    while index < all.count {
      guard all[index] == "<" else {
        kept.append(all[index])
        index += 1
        continue
      }
      kept.append(" ")
      index += 1
      guard index < last, all[index].properties.isAlphabetic || "/!?".unicodeScalars.contains(all[index]) else {
        continue
      }
      while all[index] != ">" { index += 1 }
      index += 1
    }
    return String(kept)
  }

  /// Some publishers write these twice over.
  private static let marks = [
    ("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "’"), ("&apos;", "’"), ("&rsquo;", "’"), ("&lsquo;", "‘"),
    ("&ldquo;", "“"), ("&rdquo;", "”"), ("&ndash;", "–"), ("&mdash;", "—"), ("&pound;", "£"), ("&euro;", "€"),
    ("&hellip;", "…"), ("&lt;", " "), ("&gt;", " "), ("&amp;", "&"),
  ]

  static func date(_ text: String) -> Date? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let date = try? Date(text, strategy: .iso8601) { return date }
    let reader = DateFormatter()
    reader.locale = Locale(identifier: "en_US_POSIX")
    for shape in ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd'T'HH:mm:ss.SSSZ"] {
      reader.dateFormat = shape
      if let date = reader.date(from: text) { return date }
    }
    return nil
  }

  private final class Reader: NSObject, XMLParserDelegate {
    private let sites: [String]?
    private(set) var isFeed = false
    private(set) var isFull = false
    private(set) var title = ""
    private(set) var site: String?
    private(set) var stories: [Story] = []
    /// The story being read, by its parts' names.
    private var story: [String: String]?
    private var text = ""
    /// The picture's own title and link are not the feed's.
    private var inPicture = false
    private static let most = 80
    private static let longest = 20_000

    init(sites: [String]?) { self.sites = sites }

    func parser(
      _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
      attributes: [String: String]
    ) {
      text = ""
      switch name {
      case "rss", "feed", "rdf:RDF": isFeed = true
      case "item", "entry": story = [:]
      case "image": inPicture = true
      case "link":
        // Atom's is in the tag.
        guard let page = attributes["href"], ["alternate", nil].contains(attributes["rel"]) else { return }
        if story != nil { story?["link"] = page } else { site = site ?? NewsFeed.link(page, on: nil)?.host() }
      default: break
      }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      if text.utf8.count < Self.longest { text += string.prefix(Self.longest) }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
      if text.utf8.count < Self.longest { text += String(decoding: block.prefix(Self.longest), as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
      defer { text = "" }
      switch name {
      case "item", "entry":
        if let story { keep(story) }
        story = nil
        if stories.count >= Self.most {
          isFull = true
          parser.abortParsing()
        }
      case "image": inPicture = false
      case "title", "description", "summary", "pubDate", "dc:date", "published", "updated", "link":
        if story != nil {
          if !text.isEmpty, story?[name] == nil { story?[name] = text }
        } else if !inPicture {
          if name == "title", title.isEmpty { title = NewsFeed.words(text, limit: 60) }
          if name == "link" { site = site ?? NewsFeed.link(text, on: nil)?.host() }
        }
      default: break
      }
    }

    private func keep(_ parts: [String: String]) {
      let title = NewsFeed.words(parts["title"] ?? "", limit: 160)
      guard !title.isEmpty, let page = parts["link"].flatMap({ NewsFeed.link($0, on: sites) }),
        !stories.contains(where: { $0.page == page })
      else { return }
      let line = NewsFeed.words(parts["description"] ?? parts["summary"] ?? "", limit: 220)
      let at = ["pubDate", "dc:date", "published", "updated"].lazy.compactMap { parts[$0].flatMap(NewsFeed.date) }.first
      stories.append(Story(title: title, line: line == title ? "" : line, at: at, page: page))
    }
  }
}
