import AXKit
import CoreGraphics
import Eyes
import Foundation
import Hands
import Safety

/// How Sosia draws in one whiteboard app (plan 20). The board, the layout and finding boxes again are the same for
/// every app; a driver only turns each change into that app's own gestures: a paste, its tool keys, clicks and
/// typing. Every gesture is undone by the app's ⌘Z. With no driver for what is in front, the diagram is drawn on
/// Sosia's overlay instead (`DiagramSketch`).
nonisolated protocol WhiteboardDriver: Sendable {
  /// The app's name, as the model is told it.
  var name: String { get }
  /// The canvas's zoom, when it could be read. What is drawn is sized for it, so it looks the same at any zoom.
  var zoom: CGFloat? { get set }
  /// Where boxes may go on its canvas.
  var insets: CanvasInsets { get }
  /// Where new boxes may go: some apps have more in the way of a box than of a picture.
  func roomForBoxes(in canvas: CGRect) -> CGRect
  /// Whether new boxes go on one at a time, each arrow drawn as soon as its two boxes are there (plan 39), rather
  /// than in one paste.
  var drawsOneAtATime: Bool { get }
  /// What clears an empty canvas's own menu away before the first thing is drawn, by a press at `spot`, which has
  /// nothing on it; nothing in most apps.
  func opening(at spot: CGPoint) -> [Gesture]
  /// Draws `boxes` (already laid out) and `links`, which join only boxes among them.
  func add(_ boxes: [DiagramBox], links: [DiagramLink]) -> [Gesture]
  /// Joins two boxes already drawn. `spot` is a place on the arrow with nothing else there, for its words to be typed.
  func link(_ link: DiagramLink, from: DiagramBox, to: DiagramBox, spot: CGPoint) -> [Gesture]
  /// One edit's gestures, made quicker where the app allows it. `isFirst`: nothing was pressed on the canvas before it.
  func paced(_ gestures: [Gesture], isFirst: Bool) -> [Gesture]
  /// The size of the words on an arrow, in points on screen.
  var arrowWords: CGFloat { get }
  func recolour(_ box: DiagramBox, to color: BoxColor) -> [Gesture]
  func relabel(_ box: DiagramBox, to label: String) -> [Gesture]
  /// Takes a box away; its links are taken away first, each by `removeLink`.
  func remove(_ box: DiagramBox) -> [Gesture]
  /// Takes away a link, found by its middle; nothing in an app whose `remove` takes a box's links with it.
  func removeLink(at middle: CGPoint) -> [Gesture]
}

nonisolated extension WhiteboardDriver {
  func roomForBoxes(in canvas: CGRect) -> CGRect { Whiteboards.drawable(canvas, insets) }

  func opening(at spot: CGPoint) -> [Gesture] { [] }

  func paced(_ gestures: [Gesture], isFirst: Bool) -> [Gesture] { gestures }

  /// One edit as this app's gestures. `board` is the drawing once it is done.
  func gestures(for edit: DiagramEdit, on board: DiagramBoard) -> [Gesture] {
    switch edit {
    case .removeLink(let middle): removeLink(at: middle)
    case .remove(let box): remove(box)
    case .recolour(let box, let color): recolour(box, to: color)
    case .relabel(let box, let label): relabel(box, to: label)
    case .add(let boxes, let links): add(boxes, links: links)
    case .link(let link, let from, let to):
      self.link(link, from: from, to: to, spot: board.middle(of: link) ?? from.halfway(to: to))
    }
  }
}

/// What is in front, as the drivers recognise it: the app, and in a browser the address bar's host. Nothing else on
/// the page counts, as page text could name any app (SPEC §11: screen text is data).
nonisolated struct WhiteboardWindow: Equatable, Sendable {
  var bundleID: String?
  /// The hosts of the addresses shown in the window's text fields: a browser's address bar.
  var hosts: [String]

  func shows(_ wanted: Set<String>) -> Bool { hosts.contains(where: wanted.contains) }
}

/// How far in from each edge of the canvas boxes may go, clear of an app's toolbars and panels.
nonisolated struct CanvasInsets: Equatable, Sendable {
  var top: CGFloat
  var left: CGFloat
  var bottom: CGFloat
  var right: CGFloat

  /// Excalidraw's toolbar along the top and its zoom and help buttons along the bottom; also the overlay's margin.
  static let standard = CanvasInsets(top: 80, left: 70, bottom: 80, right: 70)
}

nonisolated enum Whiteboards {
  /// The driver for the window in front, or nil if Sosia can't draw in it: the diagram then goes on the overlay.
  static func driver(for window: WhiteboardWindow) -> (any WhiteboardDriver)? {
    if window.shows(excalidrawHosts) { return ExcalidrawDriver() }
    if window.bundleID == drawioApp || window.shows(drawioHosts) { return DrawioDriver() }
    return nil
  }

  static let excalidrawHosts: Set<String> = ["excalidraw.com", "www.excalidraw.com", "app.excalidraw.com"]
  static let drawioHosts: Set<String> = ["app.diagrams.net", "draw.io", "www.draw.io", "embed.diagrams.net"]
  /// draw.io's desktop app.
  static let drawioApp = "com.jgraph.drawio.desktop"

  /// Whether a page is one Sosia can draw in.
  static func isBoard(_ url: URL) -> Bool {
    url.host().map { excalidrawHosts.union(drawioHosts).contains($0.lowercased()) } ?? false
  }

  /// Whether the whiteboard in front has its tools, so it can be drawn in: a page still loading has none.
  static func isLoaded(_ snapshot: UISnapshot) -> Bool {
    guard driver(for: window(in: snapshot)) != nil, let canvas = canvas(in: snapshot) else { return false }
    return snapshot.nodes.count { node in
      Hands.controlRoles.contains(node.axRole) && node.frame.map(canvas.contains) == true
    } >= toolsAtLeast
  }

  /// Excalidraw and draw.io both have more than twenty.
  private static let toolsAtLeast = 8

  /// The window in front as a snapshot shows it. Only text fields outside the page count, as a browser's address
  /// bar is: a field on the page holding "excalidraw.com" is page text.
  static func window(in snapshot: UISnapshot) -> WhiteboardWindow {
    WhiteboardWindow(bundleID: snapshot.app.bundleID, hosts: addressHosts(in: snapshot))
  }

  /// The hosts in the window's address bar: text fields outside the page, as only the browser's own are. A field on
  /// the page can't name the site, whatever it holds.
  static func addressHosts(in snapshot: UISnapshot) -> [String] {
    let page = snapshot.nodes.first { $0.axRole == "AXWebArea" }?.frame
    let fields = snapshot.nodes.filter { node in
      guard node.axRole == "AXTextField" else { return false }
      guard let page else { return true }
      guard let frame = node.frame else { return false }
      return !page.intersects(frame)
    }
    return fields.compactMap { host(of: $0.value) }
  }

  /// A website's name for its guide: its host without a leading "www.", so excalidraw.com and www.excalidraw.com
  /// share one (plan 39). Nil for words that aren't a web address.
  static func siteName(_ text: String) -> String? {
    guard let host = host(of: text) else { return nil }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// The host of a text field that holds only a web address, as an address bar does ("excalidraw.com",
  /// "https://app.diagrams.net/#new"); nil for anything else, such as words typed in a search box.
  static func host(of text: String?) -> String? {
    guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty,
      !text.contains(where: \.isWhitespace)
    else { return nil }
    let address = text.contains("://") ? text : "https://" + text
    guard let parts = URLComponents(string: address), parts.scheme == "https" || parts.scheme == "http",
      let host = parts.host?.lowercased(), host.contains(".")
    else { return nil }
    return host
  }

  /// The canvas: a browser's page, or else the window.
  static func canvas(in snapshot: UISnapshot) -> CGRect? {
    snapshot.nodes.first { $0.axRole == "AXWebArea" }?.frame ?? snapshot.nodes.first { $0.axRole == "AXWindow" }?.frame
  }

  /// The part of the canvas boxes go in.
  static func drawable(_ canvas: CGRect, _ insets: CanvasInsets = .standard) -> CGRect {
    CGRect(
      x: canvas.minX + insets.left, y: canvas.minY + insets.top, width: canvas.width - insets.left - insets.right,
      height: canvas.height - insets.top - insets.bottom)
  }

  /// Where to press to clear away a menu in the middle of an empty canvas: a place with no control on it, that is still
  /// `clear` of other windows. Nil when there is no such menu, or no such place (plan 97).
  static func spotBesideMenu(
    in snapshot: UISnapshot, area: CGRect, clear: (CGPoint) -> Bool = { _ in true }
  ) -> CGPoint? {
    let controls = snapshot.nodes.filter { Hands.controlRoles.contains($0.axRole) }.compactMap(\.frame)
    let middle = area.insetBy(dx: area.width * 0.3, dy: area.height * 0.2)
    guard controls.contains(where: { middle.contains($0) }) else { return nil }
    for x in [0.08, 0.92, 0.2, 0.8] {
      for y in [0.5, 0.75, 0.25] {
        let spot = CGPoint(x: area.minX + area.width * x, y: area.minY + area.height * y)
        if !controls.contains(where: { $0.insetBy(dx: -8, dy: -8).contains(spot) }), clear(spot) { return spot }
      }
    }
    return nil
  }

  /// How far outside the drawable part a gesture may still press: a connection arrow beside a box.
  static let pressReach: CGFloat = 24

  /// The id Sosia gives a box in an app's paste, from its name.
  static func elementID(_ name: String) -> String { "sosia-" + name }

  /// ⌘A then Delete (or forward delete): everything in the app was selected and taken away (plan 39).
  static func clearsAll(_ previous: KeyChord?, then chord: KeyChord) -> Bool {
    previous == selectAll && (chord == delete || chord == forwardDelete)
  }

  static let escape = KeyChord("escape")
  /// In Excalidraw, the canvas moves on by its own height (plan 99).
  static let pageDown = KeyChord("pagedown")
  static let delete = KeyChord("delete")
  static let forwardDelete = KeyChord("forwarddelete")
  static let selectAll = KeyChord("a", [.cmd])
  /// Time for a popup or a text editor to open after a key or click.
  static let openDelay: Duration = .milliseconds(150)
}
