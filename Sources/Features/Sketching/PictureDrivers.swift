import CoreGraphics
import Foundation
import Hands
import Overlay
import Safety

/// A picture as an app's own gestures, a run of them for each part, so a picture stopped part-way can say what is there
/// (plan 97). The parts are already in screen points.
nonisolated enum PictureDrivers {
  typealias Item = PictureRequest.Item

  /// The runs for a whiteboard, or nil if Sosia only knows how to draw boxes there. `opening` is where to press first,
  /// when the canvas has its own menu up. `things` are the items that go in one paste, as a group. `zoom` is the
  /// canvas's, nil when it couldn't be read: then all go in one paste, as parts pasted one by one would drift apart.
  /// `whole` is the box of the whole picture when this is one piece of it.
  static func runs(
    _ items: [Item], things: [Range<Int>]? = nil, in driver: any WhiteboardDriver, opening: CGPoint?, zoom: CGFloat?,
    together: Bool, whole: CGRect? = nil
  ) -> [[Gesture]]? {
    guard !items.isEmpty else { return [] }
    let frame = items.frame
    let middle = CGPoint(x: frame.midX, y: frame.midY)
    switch driver {
    case is ExcalidrawDriver:
      // Each paste is centred on the pointer, so the pointer goes to the middle of the part first.
      let start = driver.opening(at: opening ?? middle)
      func paste(_ items: [Item], at point: CGPoint) -> [Gesture] {
        [.move(point), .paste(excalidraw(items, zoom: zoom ?? 1)), .keys([Whiteboards.escape])]
      }
      if together || zoom == nil { return [start + paste(items, at: middle)] }
      return (things ?? items.indices.map { $0..<$0 + 1 }).enumerated().map { index, thing in
        let part = Array(items[thing])
        let frame = part.frame
        return (index == 0 ? start : []) + paste(part, at: CGPoint(x: frame.midX, y: frame.midY))
      }
    case is DrawioDriver:
      // Its paste goes with its top left at the pointer, moved to the nearest line of its 10 point grid. So every piece of
      // a picture is a group as big as the whole: they all move by the same, and stay together (plan 122).
      let whole = whole ?? frame
      return [
        [
          .click(whole.origin), .keys([Whiteboards.escape]), .paste(drawio(items, in: whole, zoom: zoom ?? 1)),
          .pause(Whiteboards.openDelay), .keys([Whiteboards.escape]),
        ]
      ]
    default: return nil
    }
  }

  /// The strokes for the app in front's own pencil: outlines only, in whatever colour is chosen there. A part with no
  /// outline is drawn round its fill.
  static func pencil(_ items: [Item]) -> [[Gesture]] {
    items.compactMap { item in
      guard case .shape(let shape) = item else { return nil }
      return shape.lines.map { .stroke(StrokePath.walked(StrokePath.thinned(closed($0)))) }
    }
  }

  /// How far a pencil goes on past where it began, to close a line: drawing apps smooth a stroke, and its end trails behind
  /// the pointer, which left a gap (research §3).
  private static let overlap: CGFloat = 12

  private static func closed(_ line: SVGPath.Line) -> [CGPoint] {
    guard line.meets else { return line.points }
    var points = line.points
    var gone: CGFloat = 0
    for (from, to) in zip(line.points, line.points.dropFirst()) {
      let step = hypot(to.x - from.x, to.y - from.y)
      guard step > 0 else { continue }
      let share = min(1, (overlap - gone) / step)
      points.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
      gone += step
      if gone >= overlap { break }
    }
    return points
  }

  /// The canvas's zoom as its own button says it: "Zoom: 90%" in Excalidraw, "100%" in draw.io. It only scales the
  /// drawing, so page text can do no harm by saying another.
  static func zoom(in labels: [String]) -> CGFloat? {
    let named = labels.lazy.compactMap { $0.wholeMatch(of: /Zoom:? ?(\d{1,4}) ?%/)?.1 }.first
    let bare = labels.lazy.compactMap { $0.wholeMatch(of: /(\d{1,4}) ?%/)?.1 }.first
    guard let percent = (named ?? bare).flatMap({ Double($0) }), (1...3000).contains(percent) else { return nil }
    return percent / 100
  }

  /// Where Excalidraw shows its zoom: along the bottom, on the left.
  static func zoomCorner(of canvas: CGRect) -> CGRect {
    CGRect(x: canvas.minX, y: canvas.maxY - 72, width: min(360, canvas.width / 2), height: 72)
  }

  /// The same, from words read off the picture: only when just one of them is a percentage.
  static func zoom(seen lines: [String]) -> CGFloat? {
    let found = lines.flatMap { $0.matches(of: /(?:^|[^\d.,])(\d{2,4}) ?%/).map { "\($0.1)%" } }
    return found.count == 1 ? zoom(in: found) : nil
  }

  /// To a tenth of a point.
  private static func tenth(_ value: CGFloat) -> Double { (Double(value) * 10).rounded() / 10 }

  // MARK: - Excalidraw

  /// Excalidraw's paste (`ExcalidrawDriver.skeleton`). Each line is a `line` through every point, with none of
  /// Excalidraw's own rounding, which leaves a gap where the ends meet. It fills only a closed line, so an open one
  /// with a fill gets a closed one with no outline under it.
  static func excalidraw(_ items: [Item], zoom: CGFloat) -> String {
    let origin = items.frame.origin
    // Grouped, so they are picked up and moved as one.
    let group = ["groupIds": ["sosia-picture"]]
    var elements: [[String: Any]] = []
    for item in items {
      switch item {
      case .words(let words):
        elements.append([
          "type": "text", "text": words.text, "fontSize": tenth(words.size / zoom), "strokeColor": words.ink.hex,
          // By their middle: Excalidraw measures them itself.
          "textAlign": "center", "verticalAlign": "middle", "x": tenth((words.at.x - origin.x) / zoom),
          "y": tenth((words.at.y - origin.y) / zoom),
        ])
      case .shape(let shape):
        for line in shape.lines {
          var points = line.points
          func element(ink: Ink?, fill: Ink?) -> [String: Any] {
            let first = points[0]
            let local = points.map { [tenth(($0.x - first.x) / zoom), tenth(($0.y - first.y) / zoom)] }
            let (xs, ys) = (local.map { $0[0] }, local.map { $0[1] })
            // Its hand-drawn wobble suits an outline; a fill with none would only have a ragged edge.
            let wobble = ink == nil ? 0 : 1
            return [
              "type": "line", "x": tenth((first.x - origin.x) / zoom), "y": tenth((first.y - origin.y) / zoom),
              "points": local, "width": tenth((xs.max() ?? 0) - (xs.min() ?? 0)),
              "height": tenth((ys.max() ?? 0) - (ys.min() ?? 0)), "strokeColor": ink?.hex ?? "transparent",
              "backgroundColor": fill?.hex ?? "transparent", "fillStyle": "solid",
              "strokeWidth": tenth(shape.width / zoom), "roughness": wobble, "roundness": NSNull(),
            ]
          }
          if let fill = shape.fill, !line.meets {
            points.append(points[0])
            elements.append(element(ink: nil, fill: fill))
            points.removeLast()
            if let ink = shape.ink { elements.append(element(ink: ink, fill: nil)) }
          } else {
            elements.append(element(ink: shape.ink, fill: shape.fill))
          }
        }
      }
    }
    if elements.count > 1 { elements = elements.map { $0.merging(group) { old, _ in old } } }
    let scene: [String: Any] = ["type": "excalidraw-api/clipboard", "elements": elements]
    // Only strings, numbers, arrays, dictionaries and null go in, so this can't fail.
    guard let data = try? JSONSerialization.data(withJSONObject: scene, options: [.sortedKeys]) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  // MARK: - draw.io

  /// draw.io's paste: its "polygon" shape, whose points go from 0 to 1 across its box, all in one group, which has `frame`.
  static func drawio(_ items: [Item], in frame: CGRect, zoom: CGFloat) -> String {
    var cells = [#"<mxCell id="0"/>"#, #"<mxCell id="1" parent="0"/>"#]
    func geometry(_ rect: CGRect) -> String {
      let numbers = [rect.minX, rect.minY, max(1, rect.width), max(1, rect.height)].map { tenth($0 / zoom) }
      return #"<mxGeometry x="\#(numbers[0])" y="\#(numbers[1])" width="\#(numbers[2])" height="\#(numbers[3])" "#
        + #"as="geometry"/></mxCell>"#
    }
    cells.append(
      #"<mxCell id="sosia-picture" value="" style="group" vertex="1" connectable="0" parent="1">"#
        + geometry(CGRect(origin: .zero, size: frame.size)))
    func add(_ style: String, _ value: String, _ rect: CGRect) {
      cells.append(
        #"<mxCell id="sosia-part-\#(cells.count)" value="\#(value)" style="\#(style)" vertex="1" "#
          + #"parent="sosia-picture">"# + geometry(rect.offsetBy(dx: -frame.minX, dy: -frame.minY)))
    }
    for item in items {
      switch item {
      case .words(let words):
        let width = words.size * CGFloat(words.text.count) * 0.7
        add(
          "text;html=1;align=center;verticalAlign=middle;whiteSpace=nowrap;fontSize=\(Int((words.size / zoom).rounded()));"
            + "fontColor=\(words.ink.hex);", DrawioDriver.value(words.text),
          CGRect(
            x: words.at.x - width / 2, y: words.at.y - words.size * 0.75, width: width, height: words.size * 1.5))
      case .shape(let shape):
        for line in shape.lines {
          let box = Item.shape(PictureRequest.Shape(lines: [line], ink: nil, fill: nil, width: 0)).frame
          let points = line.points.map { point in
            let x = box.width > 0 ? (point.x - box.minX) / box.width : 0
            let y = box.height > 0 ? (point.y - box.minY) / box.height : 0
            return "[\((x * 10_000).rounded() / 10_000),\((y * 10_000).rounded() / 10_000)]"
          }
          let isOpen = !line.meets
          func style(ink: Ink?, fill: Ink?, isOpen: Bool) -> String {
            "shape=mxgraph.basic.polygon;polyCoords=[\(points.joined(separator: ","))];"
              + (isOpen ? "polyline=1;" : "") + "fillColor=\(fill?.hex ?? "none");strokeColor=\(ink?.hex ?? "none");"
              + "strokeWidth=\(tenth(shape.width / zoom));html=1;"
          }
          if isOpen, shape.fill != nil { add(style(ink: nil, fill: shape.fill, isOpen: false), "", box) }
          if !isOpen || shape.ink != nil {
            add(style(ink: shape.ink, fill: isOpen ? nil : shape.fill, isOpen: isOpen), "", box)
          }
        }
      }
    }
    return "<mxGraphModel><root>" + cells.joined() + "</root></mxGraphModel>"
  }
}
