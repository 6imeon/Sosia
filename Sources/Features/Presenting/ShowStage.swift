import AXKit
import Foundation
import Synchronization

/// The only places Sosia may show and touch while it presents (plan 111). Sosia's code holds it, not the model: no words,
/// on a page or anybody's, widen it.
nonisolated struct ShowStage: Codable, Sendable, Equatable {
  struct Place: Codable, Sendable, Equatable {
    /// An app's name or bundle id.
    var app: String
    /// In a browser, the only addresses: "app.example.com", or with a path, "example.com/demo".
    var sites: [String]?
    /// What the product is called, for the script and for the room.
    var name: String?
    /// The page it begins on; else the first site's own.
    var home: String?

    /// What it goes by: "Rowan", else its site, else its app.
    var label: String {
      if let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
      return sites?.first.flatMap(ShowStage.site).map { $0.host + $0.path } ?? app
    }

    /// Nil for an app that isn't a browser.
    var homePage: URL? {
      if let home, !home.isEmpty { return URL(string: home.contains("://") ? home : "https://\(home)") }
      guard let first = sites?.first, let site = ShowStage.site(first) else { return nil }
      if first.contains("://") { return URL(string: first) }
      // Something that runs on this Mac has no certificate.
      let isHere = site.host.contains(":") || site.host.hasPrefix("localhost")
      return URL(string: "\(isHere ? "http" : "https")://\(site.host)\(site.path)")
    }

    func isApp(_ other: AppInfo) -> Bool {
      other.bundleID?.lowercased() == app.lowercased() || ShowStage.plain(other.name) == ShowStage.plain(app)
    }
  }

  var places: [Place]

  static let limit = 8

  static func plain(_ name: String) -> String {
    name.lowercased().replacing(#/\.app$/#, with: "").trimmingCharacters(in: .whitespaces)
  }

  var trouble: String? {
    if places.count > Self.limit { return "at most \(Self.limit) places" }
    for place in places {
      if place.app.trimmingCharacters(in: .whitespaces).isEmpty { return "places: app is required" }
      for site in place.sites ?? [] where Self.site(site) == nil {
        return "places: “\(site)” isn't a site; give one such as app.example.com, or localhost:3000"
      }
      if let home = place.home, !home.isEmpty {
        guard let page = place.homePage, ShowStage(places: [place]).allows(page, in: nil) else {
          return "places: home, “\(home)”, isn't on one of its sites"
        }
      }
    }
    let labels = places.map { $0.label.lowercased() }
    if Set(labels).count < labels.count { return "places: give each its own name, such as what the product is called" }
    return nil
  }

  /// The host, with its port, and the path everything must begin with.
  static func site(_ words: String) -> (host: String, path: String)? {
    let words = words.trimmingCharacters(in: .whitespaces)
    guard !words.isEmpty, !words.contains("*"), !words.contains(where: \.isWhitespace),
      let url = URL(string: words.contains("://") ? words : "https://\(words)"), let host = host(url),
      host.contains(".") || host.hasPrefix("localhost") || host.contains(":")
    else { return nil }
    return (host, path(url))
  }

  private static func host(_ url: URL) -> String? {
    guard var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return nil }
    if host.hasPrefix("www.") { host.removeFirst(4) }
    return url.port.map { "\(host):\($0)" } ?? host
  }

  /// Without the last stroke, and with no way up out of it.
  private static func path(_ url: URL) -> String {
    var path = url.standardized.path(percentEncoded: false)
    while path.hasSuffix("/") { path.removeLast() }
    return path
  }

  static func short(_ url: URL) -> String {
    url.isFileURL ? url.lastPathComponent : (host(url) ?? "") + path(url)
  }

  func allows(_ app: AppInfo) -> Bool { places.contains { $0.isApp(app) } }

  func allows(_ url: URL, in app: AppInfo?) -> Bool { index(of: url, in: app) != nil }

  /// Which place a page is in: with two on one host, the one whose path says more of it.
  func index(of url: URL, in app: AppInfo?) -> Int? {
    guard url.scheme == "https" || url.scheme == "http", let host = Self.host(url) else { return nil }
    let path = Self.path(url)
    var best: (index: Int, length: Int)?
    for (index, place) in places.enumerated() where app.map(place.isApp) ?? true {
      for site in (place.sites ?? []).compactMap(Self.site) where site.host == host {
        guard site.path.isEmpty || path == site.path || path.hasPrefix(site.path + "/") else { continue }
        if site.path.count > best?.length ?? -1 { best = (index, site.path.count) }
      }
    }
    return best?.index
  }

  /// Which place this window shows. `address`: a browser's page.
  func index(of app: AppInfo, isBrowser: Bool, address: String?) -> Int? {
    isBrowser
      ? address.flatMap(URL.init(string:)).flatMap { index(of: $0, in: app) } : places.firstIndex { $0.isApp(app) }
  }

  func index(named name: String) -> Int? {
    let name = Self.plain(name)
    return places.firstIndex { Self.plain($0.label) == name }
      ?? places.firstIndex { Self.plain($0.app) == name || ($0.sites ?? []).contains { Self.plain($0) == name } }
  }

  /// Why a step in this window isn't done; nil when it may be. `address`: a browser's page, read just now.
  func refusal(in app: AppInfo, isBrowser: Bool, address: String?) -> String? {
    guard allows(app) else { return "\(app.name) isn't in this presentation" }
    guard isBrowser else { return nil }
    guard let address, let url = URL(string: address) else { return "it can't be told which page is open" }
    return allows(url, in: app) ? nil : "\(Self.short(url)) isn't in this presentation"
  }

  /// What a script asks to open that it may not, before it is ever run.
  func trouble(opening step: ShowStep) -> String? {
    if step.goes {
      let name = step.fields["to"] ?? ""
      guard index(named: name) == nil else { return nil }
      return "go: “\(name)” isn't one of the places: \(places.map(\.label).joined(separator: ", "))"
    }
    guard step.fields["do"] == "open" else { return nil }
    if let url = step.url { return allows(url, in: nil) ? nil : "\(Self.short(url)) isn't one of the places" }
    guard let app = step.fields["app"] else { return nil }
    return places.contains { Self.plain($0.app) == Self.plain(app) } ? nil : "\(app) isn't one of the places"
  }

  /// For the owner: "Safari: app.example.com", or "Rowan (Safari: app.example.com)".
  var words: [String] {
    places.map { place in
      let sites = (place.sites ?? []).compactMap { Self.site($0).map { $0.host + $0.path } }
      let there = sites.isEmpty ? place.app : "\(place.app): \(sites.joined(separator: ", "))"
      return place.name == nil || place.name == there ? there : "\(place.label) (\(there))"
    }
  }
}

/// The places held now, while a presentation is on; nil otherwise. Read before every step.
nonisolated final class StageSetting: Sendable {
  private let stage = Mutex<ShowStage?>(nil)
  var current: ShowStage? { stage.withLock { $0 } }
  func set(_ new: ShowStage?) { stage.withLock { $0 = new } }
}
