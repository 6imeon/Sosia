import AXKit
import Foundation

/// Looks for one thing in a web page, without reading the rest of the window (plan 100).
struct PageSearch<Source: NodeSource> {
  static var page: String { "AXWebArea" }

  var source: Source
  var nodes = 2_000
  var children = 500
  var time: Duration = .milliseconds(300)

  /// The page in a window, nearest the top: level by level, as a browser's own controls are many but not deep.
  func page(in window: Source.Node) -> Source.Node? {
    let end = ContinuousClock.now + time
    var (level, seen) = ([window], 0)
    while !level.isEmpty {
      var next: [Source.Node] = []
      for node in level {
        seen += 1
        guard seen <= nodes, .now < end else { return nil }
        let raw = source.read(node)
        if raw.axRole == Self.page { return node }
        next += source.children(of: node, raw: raw, limit: children).nodes
      }
      level = next
    }
    return nil
  }

  /// The last words that `matches` takes, from the end of the page.
  func last(in page: Source.Node, where matches: (String) -> Bool) -> String? {
    let end = ContinuousClock.now + time
    var (open, seen) = ([page], 0)
    while let node = open.popLast() {
      seen += 1
      guard seen <= nodes, .now < end else { return nil }
      let raw = source.read(node)
      if raw.hidden == true || AXRead.isSecure(role: raw.axRole, subrole: raw.axSubrole) { continue }
      if let found = [raw.title, raw.description, raw.value, raw.help].lazy.compactMap({ $0 }).first(where: matches) {
        return found
      }
      // The last child is taken first.
      open += source.children(of: node, raw: raw, limit: children).nodes
    }
    return nil
  }
}
