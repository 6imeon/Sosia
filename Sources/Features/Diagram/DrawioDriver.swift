import CoreGraphics
import Foundation
import Hands
import Safety

/// Drawing in draw.io, on the web or in its desktop app (research live-diagrams.md §3.1, read from jgraph/drawio's
/// source). New boxes are pasted as `mxGraphModel` XML, which it reads from plain text; the top-left of what is
/// pasted lands at the last place the pointer moved to over the canvas, snapped to its grid. A link to a box
/// drawn before is dragged from the box's blue connection arrow. Changes edit a box in place, so links stay
/// joined.
nonisolated struct DrawioDriver: WhiteboardDriver {
  let name = "draw.io"
  var zoom: CGFloat?
  /// Clear of the menus and toolbar along the top, the shapes sidebar on the left, the format panel on the right and
  /// the page tabs along the bottom.
  let insets = CanvasInsets(top: 110, left: 230, bottom: 60, right: 260)
  /// One paste: links inside it are joined by draw.io itself, which is quicker and surer than its hover arrows.
  let drawsOneAtATime = false

  func add(_ boxes: [DiagramBox], links: [DiagramLink]) -> [Gesture] {
    guard !boxes.isEmpty else { return [] }
    let group = boxes.bounds
    // The click moves the pointer onto the canvas, where the paste goes; Esc lets go of anything it selected.
    return [
      .click(group.origin), .keys([Whiteboards.escape]), .paste(Self.model(boxes, links: links, zoom: zoom ?? 1)),
      .pause(Whiteboards.openDelay), .keys([Whiteboards.escape]),
    ]
  }

  /// draw.io's own size for them.
  let arrowWords: CGFloat = 12

  func link(_ link: DiagramLink, from: DiagramBox, to: DiagramBox, spot: CGPoint) -> [Gesture] {
    // Over a box, draw.io shows a blue arrow on each side after a moment; dragging one onto another box joins them.
    var gestures: [Gesture] = [
      .click(from.centre), .pause(Self.arrowsShow), .drag(from: Self.handle(of: from, towards: to), to: to.centre),
    ]
    // The new link comes selected, so F2 edits its label.
    if let label = link.label {
      gestures += [.keys([KeyChord("f2")]), .pause(Whiteboards.openDelay), .type(label), .keys([Whiteboards.escape])]
    }
    return gestures + [.keys([Whiteboards.escape])]
  }

  func recolour(_ box: DiagramBox, to color: BoxColor) -> [Gesture] {
    // ⌘E opens Edit Style on the selection, its text box focused; the box's whole style is typed over what is
    // there, and ⌃Return applies it (`TextareaDialog`).
    [
      .click(box.centre), .keys([KeyChord("e", [.cmd])]), .pause(Whiteboards.openDelay),
      .keys([Whiteboards.selectAll]), .type(Self.style(box.shape, color, zoom: zoom ?? 1)),
      .keys([KeyChord("return", [.ctrl])]),
      .keys([Whiteboards.escape]),
    ]
  }

  func relabel(_ box: DiagramBox, to label: String) -> [Gesture] {
    // F2 edits the selected box's label; Esc keeps the new words, as draw.io sets escapeCancelsEditing false.
    [
      .click(box.centre), .keys([KeyChord("f2")]), .pause(Whiteboards.openDelay), .keys([Whiteboards.selectAll]),
      .type(label), .keys([Whiteboards.escape]), .keys([Whiteboards.escape]),
    ]
  }

  func remove(_ box: DiagramBox) -> [Gesture] {
    // ⌘⌫ is draw.io's "delete with connections", so the box's links go with it.
    [.click(box.centre), .keys([KeyChord("delete", [.cmd])])]
  }

  /// Nothing: a box's links go with it (`remove`).
  func removeLink(at middle: CGPoint) -> [Gesture] { [] }

  // MARK: - Connection arrows

  /// How long draw.io waits before it shows a box's connection arrows (`HoverIcons` updateDelay is 500 ms).
  static let arrowsShow: Duration = .milliseconds(650)
  /// How far out from a box's side its connection arrow's middle is: the graph's tolerance, a 2 point gap, and
  /// half the arrow (`HoverIcons.repaint`).
  static let arrowReach: CGFloat = 16

  /// The middle of the connection arrow on the side of `box` that faces `target`.
  static func handle(of box: DiagramBox, towards target: DiagramBox) -> CGPoint {
    let dx = target.centre.x - box.centre.x
    let dy = target.centre.y - box.centre.y
    let frame = box.frame
    if abs(dx) * frame.height >= abs(dy) * frame.width {
      return CGPoint(x: dx >= 0 ? frame.maxX + arrowReach : frame.minX - arrowReach, y: frame.midY)
    }
    return CGPoint(x: frame.midX, y: dy >= 0 ? frame.maxY + arrowReach : frame.minY - arrowReach)
  }

  // MARK: - The model

  /// The paste: draw.io's `mxGraphModel` XML, positions relative to the group's top-left. draw.io gives pasted cells
  /// new ids, so links in the paste join only boxes in it.
  static func model(_ boxes: [DiagramBox], links: [DiagramLink], zoom: CGFloat = 1) -> String {
    let size = { (points: CGFloat) in Int((points / zoom).rounded()) }
    let origin = boxes.bounds.origin
    var cells = [#"<mxCell id="0"/>"#, #"<mxCell id="1" parent="0"/>"#]
    for box in boxes {
      let x = size(box.frame.minX - origin.x)
      let y = size(box.frame.minY - origin.y)
      let width = size(box.frame.width)
      let height = size(box.frame.height)
      let id = Whiteboards.elementID(box.name)
      cells.append(
        #"<mxCell id="\#(id)" value="\#(value(box.label))" style="\#(style(box.shape, box.color, zoom: zoom))" "#
          + #"vertex="1" parent="1"><mxGeometry x="\#(x)" y="\#(y)" width="\#(width)" height="\#(height)" "#
          + #"as="geometry"/></mxCell>"#)
    }
    for link in links {
      let from = Whiteboards.elementID(link.from)
      let to = Whiteboards.elementID(link.to)
      cells.append(
        #"<mxCell id="\#(from)-to-\#(link.to)" value="\#(value(link.label ?? ""))" style="\#(edgeStyle + sized(for: zoom))" "#
          + #"edge="1" parent="1" source="\#(from)" target="\#(to)"><mxGeometry relative="1" as="geometry"/>"#
          + "</mxCell>")
    }
    return "<mxGraphModel><root>" + cells.joined() + "</root></mxGraphModel>"
  }

  static let edgeStyle = "endArrow=classic;html=1;rounded=0;"

  /// Its words and lines sized for the canvas's zoom; nothing at 100%, which is draw.io's own sizes.
  private static func sized(for zoom: CGFloat) -> String {
    guard zoom != 1 else { return "" }
    return "fontSize=\(max(1, Int((12 / zoom).rounded())));strokeWidth=\(max(0.1, (10 / zoom).rounded() / 10));"
  }

  /// A box's whole style: its shape and fill.
  static func style(_ shape: BoxShape, _ color: BoxColor, zoom: CGFloat = 1) -> String {
    let base =
      switch shape {
      case .box: "rounded=1;"
      case .ellipse: "ellipse;"
      case .diamond: "rhombus;"
      }
    return base + "whiteSpace=wrap;html=1;fillColor=\(fill(color));" + sized(for: zoom)
  }

  /// draw.io's own light swatches where it has one.
  static func fill(_ color: BoxColor) -> String {
    switch color {
    case .none: "none"
    case .white: "#ffffff"
    case .grey: "#f5f5f5"
    case .yellow: "#fff2cc"
    case .orange: "#ffe6cc"
    case .red: "#f8cecc"
    case .pink: "#fad9e6"
    case .violet: "#e1d5e7"
    case .blue: "#dae8fc"
    case .cyan: "#b1ddf0"
    case .teal: "#d5f5ec"
    case .green: "#d5e8d4"
    }
  }

  /// A label as an attribute: escaped once as HTML, since labels are HTML (`html=1`), then as XML.
  static func value(_ label: String) -> String {
    escape(escape(label))
  }

  private static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }
}
