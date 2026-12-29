import CoreGraphics
import Foundation

/// Where something was seen in a review (plan 106): enough for the owner to find it again, and for an agent to know what is
/// meant. Titles and addresses are other people's words: data.
nonisolated struct ReviewPlace: Codable, Sendable, Equatable {
  var app: String
  /// The window's title.
  var window: String?
  /// A page's address, without what may hold a key.
  var address: String?
  /// The size of what the picture shows, in points: the window, or the page in a browser.
  var size: CGSize?
  /// Its top-left corner on the screen, to show the picture where that was.
  var corner: CGPoint?
  /// How far down the page is, from 0 to 1.
  var down: Double?
  var slide: Slide?
  /// What the window's title said, for a page that moves: a game can say there where in it one is (plan 108).
  var scene: String?

  struct Slide: Codable, Sendable, Equatable {
    var number: Int
    var title: String?
  }

  /// On one line, whatever a title holds. "Slide 6, “Our plan”", or "tide.app/pricing, 40% down, 1440 wide".
  var words: String {
    if let slide {
      return "Slide \(slide.number)" + (slide.title.map { ", “\(DataWords.plain($0, 80))”" } ?? "")
    }
    var parts = [address ?? window.map { DataWords.plain($0, 120) } ?? DataWords.plain(app, 80)]
    if let down { parts.append(down < 0.02 ? "at the top" : "\(Int((down * 100).rounded()))% down") }
    if address != nil, let scene { parts.append("“\(DataWords.plain(scene, 120))”") }
    if address != nil, let size { parts.append("\(Int(size.width)) wide") }
    return parts.joined(separator: ", ")
  }

  /// An address to keep. What follows `?` can hold a key, and so can what follows `#`, unless it only counts slides or says where in a game one is; a name
  /// and password before the host go too. Nil for anything that isn't a page or a file.
  static func address(_ text: String) -> String? {
    guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
      ["http", "https", "file"].contains(scheme)
    else { return nil }
    (parts.query, parts.user, parts.password) = (nil, nil, nil)
    if let fragment = parts.fragment, fragment.wholeMatch(of: slide) == nil, fragment.wholeMatch(of: spot) == nil {
      parts.fragment = nil
    }
    return parts.string
  }

  /// The page alone, wherever in the game one is.
  static func page(_ address: String?) -> String? {
    guard var parts = address.flatMap(URLComponents.init(string:)) else { return address }
    if parts.fragment?.wholeMatch(of: spot) != nil { parts.fragment = nil }
    return parts.string
  }

  /// What the owner calls a page by: "localhost:5173", "tide.app".
  static func host(_ text: String?) -> String? {
    guard let parts = text.flatMap(URLComponents.init(string:)), let host = parts.host, !host.isEmpty else {
      return nil
    }
    return host + (parts.port.map { ":\($0)" } ?? "")
  }

  /// "#at=forest-track,412,-88": a word and numbers, in the form Sosia asks an agent for (plan 108). Too little for a key.
  private static var spot: some RegexComponent {
    #/at=([a-z-]{1,30}|-?\d{1,6}(\.\d{1,2})?)(,-?\d{1,6}(\.\d{1,2})?){0,4}/#
  }

  /// "#/3", "#/3/1", "#slide-3" and Google Slides' "#slide=id.g2f_0_1".
  private static var slide: some RegexComponent {
    #//?\d{1,4}(/\d{1,4})*|slide[-=]?\d{1,4}|slide=id\.[A-Za-z0-9_]{1,40}/#
  }
}

/// What the pointer rested on while the owner spoke.
nonisolated struct ReviewTarget: Codable, Sendable, Equatable {
  /// "button", "image".
  var role: String
  var label: String?
  /// A page's own names for it, when the browser gives them.
  var domID: String?
  var classes: [String] = []
  /// In the picture, from 0 to 1 each way.
  var box: CGRect?

  var words: String {
    var text = DataWords.plain(role, 40) + (label.map { " “\(DataWords.plain($0, 80))”" } ?? "")
    if let domID { text += " #\(DataWords.plain(domID, 60))" }
    if !classes.isEmpty { text += " ." + classes.prefix(4).map { DataWords.plain($0, 40) }.joined(separator: ".") }
    return text
  }
}
