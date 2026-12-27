import CoreGraphics
import Foundation
import Hands
import Safety

/// Drawing in Excalidraw (research live-diagrams.md §2, read from its source at commit 9743fa54). Each new box is
/// pasted on its own as its element skeleton JSON, which it labels itself, centred at the pointer; each arrow is
/// then dragged with its arrow tool from box to box, as a person draws one (plan 39). Changes edit a box in place,
/// so its arrows stay joined.
nonisolated struct ExcalidrawDriver: WhiteboardDriver {
  let name = "Excalidraw"
  let insets = CanvasInsets.standard
  /// A box at a time, so the diagram grows as the user watches (plan 39). A paste centres on the pointer whatever
  /// the zoom, so every box is where Sosia put it and every arrow lands inside its boxes.
  let drawsOneAtATime = true

  /// An empty Excalidraw has a menu in its middle ("Open", "Help", "Live collaboration"): a click there would press it,
  /// and a paste over it is ignored. It goes when any other tool is picked, and the paste puts the pointer tool back
  /// (plan 97).
  func opening(at spot: CGPoint) -> [Gesture] {
    [.click(spot), .keys([Whiteboards.escape]), .keys([KeyChord("h")])]
  }

  func add(_ boxes: [DiagramBox], links: [DiagramLink]) -> [Gesture] {
    guard !boxes.isEmpty else { return [] }
    let group = boxes.bounds
    let centre = CGPoint(x: group.midX, y: group.midY)
    // The click puts the focus and the pointer on the canvas, as a paste needs; Esc leaves any text editor the
    // click opened. The pasted group comes selected, and the last Esc lets it go.
    return [
      .click(centre), .keys([Whiteboards.escape]), .paste(Self.skeleton(boxes, links: links)),
      .pause(Whiteboards.openDelay), .keys([Whiteboards.escape]),
    ]
  }

  func link(_ link: DiagramLink, from: DiagramBox, to: DiagramBox) -> [Gesture] {
    // The arrow tool, dragged from inside one box to inside the other, binds to both.
    var gestures: [Gesture] = [.keys([KeyChord("a")]), .drag(from: from.centre, to: to.centre)]
    if let label = link.label {
      let middle = from.halfway(to: to)
      gestures += [.click(middle, count: 2), .pause(Whiteboards.openDelay), .type(label), .keys([Whiteboards.escape])]
    }
    return gestures + [.keys([Whiteboards.escape])]
  }

  func recolour(_ box: DiagramBox, to color: BoxColor) -> [Gesture] {
    // G opens the background picker for the selection; the picker's key picks the colour in the light shade.
    [
      .click(box.centre), .keys([KeyChord("g")]), .pause(Whiteboards.openDelay),
      .keys([KeyChord(Self.pickerKey(color))]),
      .keys([Whiteboards.escape]), .keys([Whiteboards.escape]),
    ]
  }

  func relabel(_ box: DiagramBox, to label: String) -> [Gesture] {
    [
      .click(box.centre, count: 2), .pause(Whiteboards.openDelay), .keys([Whiteboards.selectAll]), .type(label),
      .keys([Whiteboards.escape]), .keys([Whiteboards.escape]),
    ]
  }

  func remove(_ box: DiagramBox) -> [Gesture] {
    [.click(box.centre), .keys([Whiteboards.delete])]
  }

  func removeLink(at middle: CGPoint) -> [Gesture] {
    [.click(middle), .keys([Whiteboards.delete])]
  }

  // MARK: - The skeleton

  /// The paste: `excalidraw-api/clipboard` JSON, which Excalidraw reads from plain text (`clipboard.ts`). Positions
  /// are relative to the group; Excalidraw puts the group's centre at the pointer.
  static func skeleton(_ boxes: [DiagramBox], links: [DiagramLink]) -> String {
    let origin = boxes.bounds.origin
    var elements: [[String: Any]] = boxes.map { box in
      var element: [String: Any] = [
        "type": shapeType(box.shape), "id": Whiteboards.elementID(box.name),
        "x": (box.frame.minX - origin.x).rounded(), "y": (box.frame.minY - origin.y).rounded(),
        "width": box.frame.width.rounded(), "height": box.frame.height.rounded(),
        "backgroundColor": fill(box.color), "fillStyle": "solid", "label": ["text": box.label],
      ]
      if box.shape == .box { element["roundness"] = ["type": 3] }
      return element
    }
    let centres = Dictionary(uniqueKeysWithValues: boxes.map { ($0.name, $0.centre) })
    for link in links {
      guard let from = centres[link.from], let to = centres[link.to] else { continue }
      var arrow: [String: Any] = [
        "type": "arrow", "x": (from.x - origin.x).rounded(), "y": (from.y - origin.y).rounded(),
        "points": [[0, 0], [(to.x - from.x).rounded(), (to.y - from.y).rounded()]],
        "start": ["id": Whiteboards.elementID(link.from)], "end": ["id": Whiteboards.elementID(link.to)],
      ]
      if let label = link.label { arrow["label"] = ["text": label] }
      elements.append(arrow)
    }
    let scene: [String: Any] = ["type": "excalidraw-api/clipboard", "elements": elements]
    // Only strings, numbers, arrays and dictionaries go in, so this can't fail.
    guard let data = try? JSONSerialization.data(withJSONObject: scene, options: [.sortedKeys]) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  static func shapeType(_ shape: BoxShape) -> String {
    switch shape {
    case .box: "rectangle"
    case .ellipse: "ellipse"
    case .diamond: "diamond"
    }
  }

  /// Excalidraw's palette in the light shade its background picker starts on (`colors.ts`, shade 1).
  static func fill(_ color: BoxColor) -> String {
    switch color {
    case .none: "transparent"
    case .white: "#ffffff"
    case .grey: "#e9ecef"
    case .yellow: "#ffec99"
    case .orange: "#ffd8a8"
    case .red: "#ffc9c9"
    case .pink: "#fcc2d7"
    case .violet: "#d0bfff"
    case .blue: "#a5d8ff"
    case .cyan: "#99e9f2"
    case .teal: "#96f2d7"
    case .green: "#b2f2bb"
    }
  }

  /// The background picker's key for each colour: its palette in order on q w e r t / a s d f g / z x c v b
  /// (`colorPickerUtils.ts`): none, white, grey, black, bronze, cyan, blue, violet, grape, pink, green, teal,
  /// yellow, orange, red.
  static func pickerKey(_ color: BoxColor) -> String {
    switch color {
    case .none: "q"
    case .white: "w"
    case .grey: "e"
    case .cyan: "a"
    case .blue: "s"
    case .violet: "d"
    case .pink: "g"
    case .green: "z"
    case .teal: "x"
    case .yellow: "c"
    case .orange: "v"
    case .red: "b"
    }
  }
}
