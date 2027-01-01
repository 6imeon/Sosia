import Foundation

extension WidgetCard {
  /// A video the owner watches with Sosia (plan 119): what was said in it, and how each thing said held up. It holds the
  /// video's words: never log it.
  public struct Watch: Sendable, Equatable {
    /// What is being talked about, or what the note says before anything was.
    public var topic: String
    /// Oldest first.
    public var claims: [Claim]
    /// The one in large print, by its number; nil for the newest.
    public var front: Int?
    /// One quiet line at the end: whose sound it is, or that it is paused.
    public var status: String
    /// The video is over: the note is its summary.
    public var isOver: Bool

    public init(
      topic: String, claims: [Claim] = [], front: Int? = nil, status: String = "", isOver: Bool = false
    ) {
      (self.topic, self.claims, self.front, self.status, self.isOver) = (topic, claims, front, status, isOver)
    }

    /// How it all came out, such as "3 right, 1 not right".
    public var tally: String {
      let parts = Verdict.allCases.compactMap { verdict -> String? in
        let count = claims.count { $0.verdict == verdict }
        return count == 0 ? nil : "\(count) \(verdict.words.lowercased())"
      }
      return parts.joined(separator: ", ")
    }
  }

  /// How a claim held up.
  public enum Verdict: String, Sendable, CaseIterable {
    case right, nearly, wrong, open

    public var words: String {
      switch self {
      case .right: "Right"
      case .nearly: "Nearly"
      case .wrong: "Not right"
      case .open: "Can’t tell"
      }
    }

    /// As small as a letter, for a line of its own.
    public var mark: String {
      switch self {
      case .right: "✓"
      case .nearly: "≈"
      case .wrong: "✕"
      case .open: "?"
      }
    }
  }

  /// One thing said in the video.
  public struct Claim: Sendable, Equatable, Identifiable {
    public let id: Int
    public var words: String
    /// Nil while it is looked up.
    public var verdict: Verdict?
    public var reason: String
    public var source: ClaimSource?

    public init(
      id: Int, words: String, verdict: Verdict? = nil, reason: String = "", source: ClaimSource? = nil
    ) {
      (self.id, self.words, self.verdict, self.reason, self.source) = (id, words, verdict, reason, source)
    }
  }

  /// The page a verdict rests on. The model gave it, so the site's own address always shows beside the name.
  public struct ClaimSource: Sendable, Equatable {
    public let name: String
    public let page: URL
    public let site: String

    /// Nil unless it is a page on the web that a browser opens, with nothing hidden in its address.
    public init?(name: String, page address: String) {
      let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
      guard address.count <= 600, let parts = URLComponents(string: address), let page = parts.url,
        ["https", "http"].contains(parts.scheme?.lowercased()), parts.user == nil, parts.password == nil,
        parts.port == nil, let host = parts.host?.lowercased(), host.contains("."), !host.hasSuffix("."),
        host.contains(where: \.isLetter), host.allSatisfy({ $0.isASCII })
      else { return nil }
      self.page = page
      site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
      self.name = plain(name)
    }

    /// Its name, then where it is, unless they are the same.
    public var words: String {
      name.isEmpty || name.lowercased() == site || name.lowercased() == "www." + site ? site : "\(name), \(site)"
    }
  }
}
