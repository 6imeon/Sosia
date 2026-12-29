import AXKit
import ApplicationServices
import Foundation

/// Every password field in a window, or nil when it can't be sure that it found them all (plan 106).
struct SecretSearch<Source: NodeSource> {
  struct Found: Equatable {
    var frames: [CGRect] = []
    var hasPage = false
  }

  var source: Source
  var nodes = 6_000
  var children = 1_000
  var time: Duration = .milliseconds(800)

  /// What lies wholly outside `seen` isn't gone into, so a long page costs no more than what shows of it.
  func all(in window: Source.Node, seen: CGRect) -> Found? {
    let end = ContinuousClock.now + time
    var (open, count, found) = ([window], 0, Found())
    while let node = open.popLast() {
      count += 1
      guard count <= nodes, .now < end else { return nil }
      let raw = source.read(node)
      if raw.hidden == true { continue }
      if raw.axRole == PageSearch<Source>.page { found.hasPage = true }
      if AXRead.isSecure(role: raw.axRole, subrole: raw.axSubrole) {
        // One that doesn't say where it is can't be painted over.
        guard let frame = raw.frame else { return nil }
        if frame.intersects(seen) { found.frames.append(frame) }
        continue
      }
      if let frame = raw.frame, frame.width > 0, frame.height > 0, !frame.intersects(seen) { continue }
      let inside = source.children(of: node, raw: raw, limit: children)
      // A list says which rows show; anything else with more children than these is too much to be sure of.
      if inside.total != nil, !Pruning.bigContainers.contains(raw.axRole) { return nil }
      open += inside.nodes
    }
    return found
  }
}

extension Snapshotter {
  /// The password fields on show in the window of `app` that is at `frame`. Nil when they can't be told for sure, or nothing
  /// may be read of the app: then no picture of it may be kept.
  public func secrets(of app: AppInfo, at frame: CGRect) async -> [CGRect]? {
    guard isReadable(app) else { return nil }
    return await ax.run { _ in
      let search = SecretSearch(source: AXNodeSource())
      let windows = Self.windows(of: AXRead.app(app.pid), at: frame)
      guard let windows else { return nil }
      var (secrets, hasPage) = ([CGRect](), false)
      for window in windows {
        guard let found = search.all(in: window, seen: frame) else { return nil }
        secrets += found.frames
        hasPage = hasPage || found.hasPage
      }
      // Its page isn't in the tree yet, so neither would be a field on it.
      if !hasPage, TreeEnabler.isThin(app) { return nil }
      return secrets + windows.flatMap { Self.fields(in: $0, seen: frame) }.filter { !secrets.contains($0) }
    }
  }

  /// The windows of an app at a place on the screen. All it has when none is there, as when it draws its own; nil when it
  /// doesn't answer.
  static func windows(of app: AXUIElement, at frame: CGRect) -> [AXUIElement]? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success else { return nil }
    let all = AXRead.elements(app, kAXWindowsAttribute, limit: 50)
    let here = all.filter { AXRead.frame($0).map { Self.isSame($0, frame) } ?? false }
    return here.isEmpty ? all : here
  }

  static func isSame(_ one: CGRect, _ two: CGRect) -> Bool {
    abs(one.minX - two.minX) <= 2 && abs(one.minY - two.minY) <= 2 && abs(one.width - two.width) <= 2
      && abs(one.height - two.height) <= 2
  }

  /// A page's own list of its fields: it also has one that shows although the part of the page it belongs to is scrolled away.
  private static func fields(in window: AXUIElement, seen: CGRect) -> [CGRect] {
    guard let page = PageSearch(source: AXNodeSource()).page(in: window) else { return [] }
    let ask: [String: Any] = [
      "AXSearchKey": "AXTextFieldSearchKey", "AXDirection": "AXDirectionNext", "AXResultsLimit": 200,
    ]
    var value: CFTypeRef?
    guard
      AXUIElementCopyParameterizedAttributeValue(
        page, "AXUIElementsForSearchPredicate" as CFString, ask as CFDictionary, &value) == .success,
      let found = value as? [AXUIElement]
    else { return [] }
    return found.compactMap { field in
      let raw = AXNodeSource().read(field)
      guard AXRead.isSecure(role: raw.axRole, subrole: raw.axSubrole), let frame = raw.frame, frame.intersects(seen)
      else { return nil }
      return frame
    }
  }
}
