import AXKit
import ApplicationServices
import Foundation

/// The pages in a browser's window and its own controls round them (plan 106): tabs, bookmarks and its address are the owner's
/// own, and no part of what they look at.
struct PageLook<Source: NodeSource> {
  var source: Source
  var nodes = 3_000
  var children = 500
  var time: Duration = .milliseconds(400)

  struct Found {
    var pages: [Source.Node] = []
    /// Where its controls are.
    var bars: [CGRect] = []
  }

  private static var controls: Set<String> {
    [
      "AXToolbar", "AXButton", "AXRadioButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXTextField",
      "AXComboBox", "AXOutline",
    ]
  }

  /// Not gone into: a page. Nil when there was too much to be sure where all the controls are.
  func all(in window: Source.Node) -> Found? {
    let end = ContinuousClock.now + time
    var (open, count, found) = ([window], 0, Found())
    while let node = open.popLast() {
      count += 1
      guard count <= nodes, .now < end else { return nil }
      let raw = source.read(node)
      if raw.hidden == true { continue }
      if raw.axRole == PageSearch<Source>.page {
        found.pages.append(node)
        continue
      }
      if Self.controls.contains(raw.axRole), let frame = raw.frame, frame.width > 0, frame.height > 0 {
        found.bars.append(frame)
      }
      open += source.children(of: node, raw: raw, limit: children).nodes
    }
    return found
  }
}

enum PageFrame {
  /// What is left of a page's place when the browser's own controls lie over it: some draw their pages on under them. Nil when
  /// too little is left to be it.
  static func clear(_ page: CGRect, of bars: [CGRect]) -> CGRect? {
    var (left, top, right) = (page.minX, page.minY, page.maxX)
    for bar in bars where bar.insetBy(dx: 1, dy: 1).intersects(page) && !bar.contains(page) {
      if bar.height > page.height / 2 {
        if bar.midX < page.midX { left = max(left, bar.maxX) } else { right = min(right, bar.minX) }
      } else if bar.minY < page.minY + reach {
        top = max(top, bar.maxY)
      }
    }
    // Inwards: half a point more would show an edge of the bars.
    (left, top, right) = (left.rounded(.up), top.rounded(.up), right.rounded(.down))
    let rest = CGRect(x: left, y: top, width: right - left, height: page.maxY.rounded(.down) - top)
    return rest.width >= 200 && rest.height >= 150 ? rest : nil
  }

  /// How far down from its top a browser's own bars can lie over a page.
  private static let reach: CGFloat = 160

  /// A page of the web or of the owner's own disk; not the browser's, which can be its bookmarks at the side.
  static func isOnTheWeb(_ address: String?) -> Bool {
    let scheme = address.flatMap { URLComponents(string: $0)?.scheme?.lowercased() }
    return ["http", "https", "file", "data", "blob"].contains(scheme)
  }
}

extension Snapshotter {
  /// Where the page shows in the window of a browser that is at `frame`, without its tabs, bookmarks or address. Nil when that
  /// can't be told.
  public func page(of app: AppInfo, at frame: CGRect) async -> CGRect? {
    guard isReadable(app) else { return nil }
    return await ax.run { _ in
      guard let windows = Self.windows(of: AXRead.app(app.pid), at: frame), windows.count == 1,
        let window = windows.first
      else { return nil }
      return Self.mainPage(in: window)?.frame
    }
  }

  /// The page the owner looks at, of those a browser shows: the largest from the web. One of the browser's own only when it
  /// fills most of the window.
  static func mainPage(in window: AXUIElement) -> (page: AXUIElement, frame: CGRect)? {
    guard let whole = AXRead.frame(window), let found = PageLook(source: AXNodeSource()).all(in: window) else {
      return nil
    }
    let pages = found.pages.compactMap { page -> (page: AXUIElement, frame: CGRect, isWeb: Bool)? in
      guard let seen = seen(page, in: whole), let frame = PageFrame.clear(seen, of: found.bars) else { return nil }
      return (page, frame, PageFrame.isOnTheWeb(url(AXRead.copy(page, kAXURLAttribute))))
    }
    let web = pages.filter(\.isWeb)
    let fit = web.isEmpty ? pages.filter { $0.frame.width > whole.width / 2 } : web
    return fit.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }.map { ($0.page, $0.frame) }
  }

  /// What shows of a page: one that is scrolled can say how long it is, and what holds it says how much of that shows.
  private static func seen(_ page: AXUIElement, in window: CGRect) -> CGRect? {
    guard var seen = AXRead.frame(page)?.intersection(window) else { return nil }
    var here = page
    for _ in 0..<20 {
      guard let up = AXRead.element(here, kAXParentAttribute),
        AXRead.string(AXRead.copy(up, kAXRoleAttribute)) != kAXWindowRole
      else { break }
      if let frame = AXRead.frame(up), frame.width > 0, frame.height > 0 { seen = seen.intersection(frame) }
      here = up
    }
    return seen.isNull || seen.isEmpty ? nil : seen
  }
}
